"""FastAPI Cloud Hosting & Activity Distribution Server for DNF Helper."""

from __future__ import annotations

import asyncio
import hmac
import logging
import os
import secrets
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any, Optional
from zoneinfo import ZoneInfo

from apscheduler.schedulers.asyncio import AsyncIOScheduler
from apscheduler.triggers.cron import CronTrigger
from fastapi import Body, Depends, FastAPI, Header, HTTPException, status
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel, Field

from engine import normalize_uin, now_shanghai_iso, probe_account_auth, run_activities_batch
from iyuu import (
    format_batch_report,
    group_reports_by_iyuu_token,
    parse_iyuu_tokens,
    send_iyuu_message,
)
from storage import (
    CloudStorage,
    filter_expired_activities,
    mask_token,
    validate_activities_payload,
)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
)
logger = logging.getLogger("dnf-helper-cloud")

TZ_SHANGHAI = ZoneInfo("Asia/Shanghai")
STATIC_DIR = Path(__file__).resolve().parent / "static"


class HostingSyncBody(BaseModel):
    account: dict[str, Any]
    cookies: list[dict[str, Any]] = Field(default_factory=list)
    enabled: bool = True
    label: Optional[str] = None
    iyuuToken: Optional[str] = None


class AccountPatchBody(BaseModel):
    enabled: Optional[bool] = None
    label: Optional[str] = None
    iyuuToken: Optional[str] = None
    exchangePriorities: Optional[dict[str, list[dict[str, Any]]]] = None


class SettingsUpdateBody(BaseModel):
    newApiKey: Optional[str] = None
    scheduleEnabled: Optional[bool] = None
    scheduleTimes: Optional[list[str]] = None
    iyuuToken: Optional[str] = None
    iyuuNotifyMode: Optional[str] = None
    minDelayMs: Optional[int] = None
    maxDelayMs: Optional[int] = None


class RunBody(BaseModel):
    uin: Optional[str] = None


class IyuuTestBody(BaseModel):
    uin: Optional[str] = None
    token: Optional[str] = None


class CloudRuntime:
    def __init__(self) -> None:
        self.storage = CloudStorage()
        self.scheduler = AsyncIOScheduler(timezone=TZ_SHANGHAI)
        self.run_lock = asyncio.Lock()
        self.is_running = False
        self.current_target: Optional[str] = None
        self.progress: Optional[dict[str, Any]] = None
        self.background_tasks: set[asyncio.Task[Any]] = set()

    def sync_scheduler(self) -> None:
        self.scheduler.remove_all_jobs()
        self.scheduler.add_job(
            self._purge_expired_job,
            trigger=CronTrigger(hour=0, minute=1, timezone=TZ_SHANGHAI),
            id="purge_expired_activities",
            replace_existing=True,
            misfire_grace_time=3600,
        )
        cfg = self.storage.get_config()
        if not cfg.get("scheduleEnabled", True):
            logger.info("Scheduled hosting disabled.")
            return
        times = cfg.get("scheduleTimes") or []
        for idx, time_str in enumerate(times):
            try:
                hh_s, mm_s = str(time_str).split(":", 1)
                trigger = CronTrigger(hour=int(hh_s), minute=int(mm_s), timezone=TZ_SHANGHAI)
                self.scheduler.add_job(
                    self._scheduled_job,
                    trigger=trigger,
                    id=f"daily_claim_{idx}_{time_str}",
                    replace_existing=True,
                    misfire_grace_time=300,
                )
            except Exception as exc:
                logger.warning("Failed to add cron job for %s: %s", time_str, exc)
        logger.info("Scheduler synced with times (Asia/Shanghai): %s", times)

    def get_next_run_times(self) -> list[str]:
        out: list[str] = []
        for job in self.scheduler.get_jobs():
            if not str(getattr(job, "id", "")).startswith("daily_claim_"):
                continue
            nxt = getattr(job, "next_run_time", None)
            if nxt is not None:
                out.append(nxt.astimezone(TZ_SHANGHAI).strftime("%Y-%m-%d %H:%M:%S"))
        return sorted(out)

    async def _purge_expired_job(self) -> None:
        removed = await self.storage.purge_expired_activities()
        if removed:
            logger.info(
                "Auto-purged %d expired activities: %s",
                len(removed),
                ", ".join(str(a.get("name") or a.get("id") or "") for a in removed),
            )

    async def _scheduled_job(self) -> None:
        await self.run_hosted_accounts(trigger="schedule")

    async def run_hosted_accounts(
        self,
        *,
        trigger: str = "manual",
        target_uin: Optional[str] = None,
    ) -> dict[str, Any]:
        if self.run_lock.locked():
            return {"ok": False, "message": "已有任务正在执行中"}

        async with self.run_lock:
            self.is_running = True
            self.current_target = target_uin or "all"
            started_at = now_shanghai_iso()
            batch_id = str(uuid.uuid4())
            account_reports: list[dict[str, Any]] = []
            entries_with_reports: list[tuple[dict[str, Any], dict[str, Any]]] = []
            try:
                await self.storage.purge_expired_activities()
                cfg = self.storage.get_config()
                activities_doc = self.storage.get_activities_doc()
                activities = activities_doc.get("activities") or []

                raw_accounts = self.storage.list_accounts_raw()
                if target_uin:
                    targets = [a for a in raw_accounts if a.get("uin") == target_uin]
                else:
                    targets = [a for a in raw_accounts if a.get("enabled", True)]

                for acc_idx, entry in enumerate(targets, start=1):
                    uin = entry.get("uin") or ""
                    account = entry.get("account") or {}
                    label = entry.get("label") or account.get("nickname") or uin
                    cookies = entry.get("cookies") or []
                    recent_logs: list[dict[str, str]] = []
                    live_rewards: list[str] = []
                    self.progress = {
                        "trigger": trigger,
                        "startedAt": started_at,
                        "accountIndex": acc_idx,
                        "accountTotal": len(targets),
                        "currentUin": uin,
                        "currentLabel": label,
                        "currentActivity": "",
                        "currentStep": "初始化中...",
                        "completedSteps": 0,
                        "totalSteps": 0,
                        "successCount": 0,
                        "alreadyClaimedCount": 0,
                        "notQualifiedCount": 0,
                        "errorCount": 0,
                        "rewards": live_rewards,
                        "recentLogs": recent_logs,
                    }

                    def _on_progress(done: int, total: int, act_name: str, step_name: str) -> None:
                        if self.progress is None:
                            return
                        self.progress["completedSteps"] = done
                        self.progress["totalSteps"] = total
                        self.progress["currentActivity"] = act_name
                        self.progress["currentStep"] = step_name

                    def _on_log(log_entry: dict[str, str]) -> None:
                        recent_logs.append(log_entry)
                        if len(recent_logs) > 40:
                            del recent_logs[: len(recent_logs) - 40]

                    def _on_step_result(step_res: dict[str, Any]) -> None:
                        if self.progress is None:
                            return
                        outcome = step_res.get("outcome")
                        if outcome == "success":
                            self.progress["successCount"] = int(self.progress.get("successCount") or 0) + 1
                        elif outcome == "already_claimed":
                            self.progress["alreadyClaimedCount"] = int(self.progress.get("alreadyClaimedCount") or 0) + 1
                        elif outcome == "not_qualified":
                            self.progress["notQualifiedCount"] = int(self.progress.get("notQualifiedCount") or 0) + 1
                        elif outcome in ("error", "rate_limited", "auth_expired"):
                            self.progress["errorCount"] = int(self.progress.get("errorCount") or 0) + 1
                        step_rewards = step_res.get("rewards") or []
                        if step_rewards:
                            live_rewards.extend(str(item) for item in step_rewards if item)

                    refreshed_account: Optional[dict[str, Any]] = None

                    def _on_account_updated(next_acc: dict[str, Any]) -> None:
                        nonlocal refreshed_account
                        refreshed_account = next_acc

                    summary, updated_cookies, logs = await run_activities_batch(
                        account=account,
                        cookies=cookies,
                        activities=activities,
                        settings=cfg,
                        on_progress=_on_progress,
                        on_log=_on_log,
                        on_step_result=_on_step_result,
                        on_account_updated=_on_account_updated,
                    )
                    prev_auth = entry.get("authStatus") if isinstance(entry.get("authStatus"), dict) else {}
                    web_state = (
                        "expired"
                        if summary.get("webAuthExpired")
                        else ("valid" if summary.get("webRan") else str(prev_auth.get("webState") or "unknown"))
                    )
                    helper_state = (
                        "expired"
                        if summary.get("helperAuthExpired")
                        else ("valid" if summary.get("helperRan") else str(prev_auth.get("helperState") or "none"))
                    )
                    run_auth_status = {
                        "webState": web_state,
                        "webValid": web_state == "valid",
                        "webMessage": "官网与心悦登录态已过期，请重新扫码" if web_state == "expired" else ("官网与心悦登录态有效" if web_state == "valid" else str(prev_auth.get("webMessage") or "")),
                        "helperState": helper_state,
                        "helperValid": helper_state == "valid",
                        "helperMessage": "DNF 助手登录态已过期，请重新扫码" if helper_state == "expired" else ("DNF 助手已无感续期并有效" if (helper_state == "valid" and refreshed_account is not None) else ("DNF 助手登录态有效" if helper_state == "valid" else str(prev_auth.get("helperMessage") or ""))),
                        "checkedAt": summary.get("finishedAt") or now_shanghai_iso(),
                        "allValid": web_state == "valid" and helper_state == "valid",
                        "hasExpired": web_state == "expired" or helper_state == "expired",
                    }
                    await self.storage.save_account_run_result(
                        uin,
                        cookies=updated_cookies,
                        summary=summary,
                        auth_status=run_auth_status,
                        account=refreshed_account,
                    )
                    report = {
                        "uin": uin,
                        "label": entry.get("label") or account.get("nickname") or uin,
                        "areaName": account.get("areaName") or "",
                        "roleName": account.get("roleName") or "",
                        **summary,
                        "logs": logs[-120:],
                    }
                    account_reports.append(report)
                    entries_with_reports.append((entry, report))

                finished_at = now_shanghai_iso()
                batch_record: dict[str, Any] = {
                    "batchId": batch_id,
                    "trigger": trigger,
                    "targetUin": target_uin,
                    "startedAt": started_at,
                    "finishedAt": finished_at,
                    "accounts": account_reports,
                    "iyuuResult": None,
                    "iyuuResults": [],
                }

                # Group and push IYUU notifications strictly for accounts with IYUU token configured
                notify_mode = cfg.get("iyuuNotifyMode") or "always"
                if notify_mode != "off" and entries_with_reports:
                    token_groups = group_reports_by_iyuu_token(entries_with_reports)
                    iyuu_results: list[dict[str, Any]] = []
                    for tok, group_reports in token_groups.items():
                        has_problem = any(
                            a.get("authExpired") or int(a.get("errorCount") or 0) > 0
                            for a in group_reports
                        )
                        if notify_mode == "error_only" and not has_problem:
                            continue
                        title, desp = format_batch_report(
                            {**batch_record, "accounts": group_reports}
                        )
                        send_res = await send_iyuu_message(tok, title, desp)
                        iyuu_results.append(
                            {
                                "tokenMasked": mask_token(tok),
                                "accountUins": [a.get("uin") for a in group_reports],
                                **send_res,
                            }
                        )
                    if iyuu_results:
                        batch_record["iyuuResults"] = iyuu_results
                        ok_all = all(r.get("ok") for r in iyuu_results)
                        first_err = next((r.get("message") for r in iyuu_results if not r.get("ok")), "ok")
                        batch_record["iyuuResult"] = {
                            "ok": ok_all,
                            "sentCount": len(iyuu_results),
                            "message": first_err if not ok_all else f"已向 {len(iyuu_results)} 组接收端推送",
                        }

                await self.storage.append_history(batch_record)
                return {"ok": True, "batch": batch_record}
            finally:
                self.is_running = False
                self.current_target = None
                self.progress = None


def create_app(data_dir: Optional[str] = None) -> FastAPI:
    runtime = CloudRuntime()
    if data_dir:
        runtime.storage = CloudStorage(data_dir=data_dir)

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        await runtime.storage.init()
        if not runtime.scheduler.running:
            runtime.scheduler.start()
        runtime.sync_scheduler()
        cfg = runtime.storage.get_config()
        logger.info(
            "DNF Helper Cloud started. Hosted accounts=%d, scheduleTimes=%s, apiKeyReady=%s",
            len(runtime.storage.list_accounts_raw()),
            cfg.get("scheduleTimes"),
            bool(cfg.get("apiKey")),
        )
        yield
        for t in list(runtime.background_tasks):
            t.cancel()
        if runtime.scheduler.running:
            runtime.scheduler.shutdown(wait=False)

    app = FastAPI(title="DNF Helper Cloud Hosting Server", lifespan=lifespan)
    app.state.runtime = runtime

    async def require_api_key(x_api_key: Optional[str] = Header(default=None, alias="X-API-Key")) -> str:
        cfg = runtime.storage.get_config()
        expected = str(cfg.get("apiKey") or "")
        provided = (x_api_key or "").strip()
        if not expected or not provided or not hmac.compare_digest(provided, expected):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="API Key 无效或缺失",
            )
        return provided

    # ---- Public Endpoints ----

    @app.get("/")
    async def index() -> FileResponse:
        return FileResponse(STATIC_DIR / "index.html")

    @app.get("/api/health")
    async def health() -> dict[str, Any]:
        return {
            "ok": True,
            "service": "dnf-helper-cloud",
            "timezone": "Asia/Shanghai",
            "time": now_shanghai_iso(),
        }

    @app.get("/api/activities")
    async def get_public_activities() -> dict[str, Any]:
        await runtime.storage.purge_expired_activities()
        doc = runtime.storage.get_activities_doc()
        return {"ok": True, **doc}

    # ---- Authenticated Endpoints ----

    @app.get("/api/status", dependencies=[Depends(require_api_key)])
    async def get_status() -> dict[str, Any]:
        await runtime.storage.purge_expired_activities()
        cfg = runtime.storage.get_config()
        act_doc = runtime.storage.get_activities_doc()
        accounts = runtime.storage.list_accounts_sanitized()
        iyuu_token = str(cfg.get("iyuuToken") or "")
        return {
            "ok": True,
            "scheduleEnabled": cfg.get("scheduleEnabled", True),
            "scheduleTimes": cfg.get("scheduleTimes", ["12:00"]),
            "timezone": cfg.get("timezone", "Asia/Shanghai"),
            "iyuuNotifyMode": cfg.get("iyuuNotifyMode", "always"),
            "hasIyuuToken": bool(iyuu_token.strip()),
            "iyuuTokenMasked": mask_token(iyuu_token),
            "minDelayMs": cfg.get("minDelayMs", 900),
            "maxDelayMs": cfg.get("maxDelayMs", 1600),
            "nextRunTimes": runtime.get_next_run_times(),
            "isRunning": runtime.is_running,
            "currentTarget": runtime.current_target,
            "progress": runtime.progress,
            "hostedCount": len(accounts),
            "enabledHostedCount": sum(1 for a in accounts if a.get("enabled")),
            "pushEnabledHostedCount": sum(1 for a in accounts if a.get("hasIyuuToken")),
            "activityCount": len(act_doc.get("activities") or []),
            "activityVersion": act_doc.get("version", 1),
            "activityUpdatedAt": act_doc.get("updatedAt"),
            "activitySource": act_doc.get("source", "default"),
        }

    @app.put("/api/settings", dependencies=[Depends(require_api_key)])
    async def update_settings(body: SettingsUpdateBody) -> dict[str, Any]:
        try:
            cfg = await runtime.storage.update_config(
                new_api_key=body.newApiKey,
                schedule_enabled=body.scheduleEnabled,
                schedule_times=body.scheduleTimes,
                iyuu_token=body.iyuuToken,
                iyuu_notify_mode=body.iyuuNotifyMode,
                min_delay_ms=body.minDelayMs,
                max_delay_ms=body.maxDelayMs,
            )
            runtime.sync_scheduler()
            return {
                "ok": True,
                "message": "设置已保存并刷新定时任务",
                "scheduleEnabled": cfg.get("scheduleEnabled"),
                "scheduleTimes": cfg.get("scheduleTimes"),
                "iyuuNotifyMode": cfg.get("iyuuNotifyMode"),
                "hasIyuuToken": bool(str(cfg.get("iyuuToken") or "").strip()),
                "iyuuTokenMasked": mask_token(str(cfg.get("iyuuToken") or "")),
                "nextRunTimes": runtime.get_next_run_times(),
            }
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc))

    @app.get("/api/accounts", dependencies=[Depends(require_api_key)])
    async def list_accounts() -> dict[str, Any]:
        return {"ok": True, "accounts": runtime.storage.list_accounts_sanitized()}

    @app.post("/api/hosting/sync", dependencies=[Depends(require_api_key)])
    async def hosting_sync(body: HostingSyncBody) -> dict[str, Any]:
        acc = body.account or {}
        helper = acc.get("helperAuth") if isinstance(acc.get("helperAuth"), dict) else {}

        # Resolve QQ UIN from account.uin, helperAuth.uin, or uin cookie
        uin = normalize_uin(str(acc.get("uin") or "")) or normalize_uin(str(helper.get("uin") or ""))
        if not uin:
            for c in body.cookies:
                if isinstance(c, dict) and str(c.get("name") or "").lower() == "uin":
                    uin = normalize_uin(str(c.get("value") or ""))
                    if uin:
                        break
        if not uin:
            raise HTTPException(
                status_code=400,
                detail="未识别到 QQ 号 (uin)，请先在客户端完成「QQ 一码双登」",
            )

        has_helper = bool(str(helper.get("userId") or "").strip() and str(helper.get("token") or "").strip())
        if not body.cookies and not has_helper:
            raise HTTPException(
                status_code=400,
                detail="未携带任何有效的 Cookie 或助手凭据",
            )

        acc_normalized = {**acc, "uin": uin}
        if os.environ.get("DNF_SKIP_AUTH_PROBE") == "1":
            auth_status = {
                "webState": "valid" if body.cookies else "none",
                "webValid": bool(body.cookies),
                "webMessage": "官网与心悦登录态有效" if body.cookies else "未登录",
                "helperState": "valid" if has_helper else "none",
                "helperValid": has_helper,
                "helperMessage": "DNF 助手登录态有效" if has_helper else "DNF 助手未登录",
                "checkedAt": now_shanghai_iso(),
                "allValid": bool(body.cookies) and has_helper,
                "hasExpired": False,
            }
        else:
            def _on_sync_refreshed(next_acc: dict[str, Any]) -> None:
                nonlocal acc_normalized
                acc_normalized = next_acc

            auth_status = await probe_account_auth(
                acc_normalized,
                body.cookies,
                on_account_updated=_on_sync_refreshed,
            )

        saved = await runtime.storage.upsert_account(
            uin=uin,
            account=acc_normalized,
            cookies=body.cookies,
            enabled=body.enabled,
            label=body.label,
            iyuu_token=body.iyuuToken,
            auth_status=auth_status,
        )
        next_runs = runtime.get_next_run_times()
        schedule_tip = f"（下次定时执行：{next_runs[0]} UTC+8）" if next_runs else ""
        if auth_status.get("hasExpired"):
            expired_parts = []
            if auth_status.get("webState") == "expired":
                expired_parts.append("官网/心悦")
            if auth_status.get("helperState") == "expired":
                expired_parts.append("DNF助手")
            sync_msg = f"账号 {saved['label']} 已上传，但云端实测{'与'.join(expired_parts)}登录态已过期，请在客户端重新「QQ 一码双登」后再同步"
        else:
            web_txt = "官网/心悦在线" if auth_status.get("webValid") else "官网/心悦待确认"
            helper_txt = "DNF助手在线" if auth_status.get("helperValid") else ("DNF助手未登录" if auth_status.get("helperState") == "none" else "DNF助手待确认")
            sync_msg = f"账号 {saved['label']} 已上传并启动云端托管（{web_txt} · {helper_txt}）{schedule_tip}"
        return {
            "ok": True,
            "uin": uin,
            "account": saved,
            "authStatus": auth_status,
            "nextRunTimes": next_runs,
            "message": sync_msg,
        }

    @app.post("/api/accounts/{uin}/check-auth", dependencies=[Depends(require_api_key)])
    async def check_account_auth(uin: str) -> dict[str, Any]:
        raw = runtime.storage.get_account_raw(uin)
        if raw is None:
            raise HTTPException(status_code=404, detail=f"未找到托管账号 {uin}")
        refreshed_acc: Optional[dict[str, Any]] = None

        def _on_check_refreshed(next_acc: dict[str, Any]) -> None:
            nonlocal refreshed_acc
            refreshed_acc = next_acc

        auth_status = await probe_account_auth(
            raw.get("account") or {},
            raw.get("cookies") or [],
            on_account_updated=_on_check_refreshed,
        )
        updated = await runtime.storage.update_account_auth_status(
            uin,
            auth_status,
            account=refreshed_acc,
        )
        if auth_status.get("allValid"):
            msg = f"账号 {uin} 在线检测通过：官网/心悦与 DNF 助手均有效"
        elif auth_status.get("hasExpired"):
            parts = []
            if auth_status.get("webState") == "expired":
                parts.append("官网/心悦已过期")
            if auth_status.get("helperState") == "expired":
                parts.append("DNF助手已过期")
            msg = f"账号 {uin} 登录态异常：{'、'.join(parts)}，请在客户端重新「QQ 一码双登」后同步"
        else:
            msg = f"账号 {uin} 检测结果：{auth_status.get('webMessage')}；{auth_status.get('helperMessage')}"
        return {
            "ok": True,
            "uin": uin,
            "authStatus": auth_status,
            "account": updated,
            "message": msg,
        }

    @app.patch("/api/accounts/{uin}", dependencies=[Depends(require_api_key)])
    async def patch_account(uin: str, body: AccountPatchBody) -> dict[str, Any]:
        updated = await runtime.storage.update_account_meta(
            uin,
            enabled=body.enabled,
            label=body.label,
            iyuu_token=body.iyuuToken,
            exchange_priorities=body.exchangePriorities,
        )
        if updated is None:
            raise HTTPException(status_code=404, detail=f"未找到托管账号 {uin}")
        return {"ok": True, "account": updated}

    @app.delete("/api/accounts/{uin}", dependencies=[Depends(require_api_key)])
    async def delete_account(uin: str) -> dict[str, Any]:
        removed = await runtime.storage.delete_account(uin)
        if not removed:
            raise HTTPException(status_code=404, detail=f"未找到托管账号 {uin}")
        return {"ok": True, "message": f"已取消账号 {uin} 的云端托管"}

    @app.post("/api/run", dependencies=[Depends(require_api_key)])
    async def trigger_run(body: Optional[RunBody] = None) -> dict[str, Any]:
        if runtime.is_running or runtime.run_lock.locked():
            return {"ok": False, "started": False, "message": "已有云端任务正在执行中，请稍候"}

        target_uin = body.uin.strip() if body and body.uin else None
        if target_uin and runtime.storage.get_account_raw(target_uin) is None:
            raise HTTPException(status_code=404, detail=f"未找到托管账号 {target_uin}")

        accounts = runtime.storage.list_accounts_raw()
        if not target_uin and not any(a.get("enabled", True) for a in accounts):
            return {"ok": False, "started": False, "message": "当前没有已启用的托管账号"}

        task = asyncio.create_task(
            runtime.run_hosted_accounts(trigger="manual", target_uin=target_uin)
        )
        runtime.background_tasks.add(task)
        task.add_done_callback(runtime.background_tasks.discard)
        return {
            "ok": True,
            "started": True,
            "message": f"已启动云端执行（目标：{target_uin or '全部已启用账号'}）",
        }

    @app.put("/api/activities", dependencies=[Depends(require_api_key)])
    async def put_activities(payload: Any = Body(...)) -> dict[str, Any]:
        try:
            validated = validate_activities_payload(payload)
            active, removed = filter_expired_activities(
                validated,
                now=runtime.storage.current_time(),
            )
            if not active:
                raise ValueError("上传的活动均已过期，未保存")
            doc = await runtime.storage.set_activities(active, source="custom")
            suffix = f"（已自动清理 {len(removed)} 项过期活动）" if removed else ""
            return {
                "ok": True,
                "message": f"已发布 {len(active)} 项活动到云端{suffix}",
                "removedExpiredCount": len(removed),
                **doc,
            }
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc))

    @app.post("/api/activities/reset", dependencies=[Depends(require_api_key)])
    async def reset_activities() -> dict[str, Any]:
        try:
            doc = await runtime.storage.reset_activities()
            return {"ok": True, "message": "已恢复为内置默认活动规则", **doc}
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc))

    @app.get("/api/history", dependencies=[Depends(require_api_key)])
    async def get_history() -> dict[str, Any]:
        return {"ok": True, "history": runtime.storage.get_history()}

    @app.post("/api/iyuu/test", dependencies=[Depends(require_api_key)])
    async def test_iyuu(body: Optional[IyuuTestBody] = None) -> dict[str, Any]:
        cfg = runtime.storage.get_config()
        raw_tokens = ""
        target_label = "自定义接收端"
        if body and body.uin and body.uin.strip():
            target_uin = body.uin.strip()
            entry = runtime.storage.get_account_raw(target_uin)
            if entry is None:
                raise HTTPException(status_code=404, detail=f"未找到托管账号 {target_uin}")
            raw_tokens = str(entry.get("iyuuToken") or "")
            target_label = f"{entry.get('label') or target_uin} ({target_uin})"
        elif body and body.token and body.token.strip():
            raw_tokens = body.token.strip()

        tokens = parse_iyuu_tokens(raw_tokens)
        if not tokens:
            raise HTTPException(
                status_code=400,
                detail="该账号未配置 IYUU Token（未填写则不推送）",
            )

        results = []
        for tok in tokens:
            r = await send_iyuu_message(
                tok,
                "DNF领奖助手云端托管 · 测试通知",
                f"账号 **{target_label}** 的 IYUU 微信推送链路正常！\n\n"
                f"- **服务器时间**：{now_shanghai_iso()} (UTC+8)\n"
                f"- **定时触发**：{', '.join(cfg.get('scheduleTimes') or ['12:00'])}",
            )
            results.append(r)
        ok_all = all(r.get("ok") for r in results)
        msg = (
            f"已成功向 {len(results)} 个接收 Token 发送测试通知"
            if ok_all
            else next((str(r.get("message") or "") for r in results if not r.get("ok")), "推送失败")
        )
        return {
            "ok": ok_all,
            "sentCount": len(results),
            "statusCode": results[0].get("statusCode", 200) if results else 200,
            "message": msg,
        }

    @app.exception_handler(HTTPException)
    async def http_exception_handler(_request: Any, exc: HTTPException) -> JSONResponse:
        return JSONResponse(
            status_code=exc.status_code,
            content={"ok": False, "detail": exc.detail, "message": str(exc.detail)},
        )

    return app


app = create_app()

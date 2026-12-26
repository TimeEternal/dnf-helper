"""Async Python protocol engine mirroring DNF Helper's Dart protocol layer."""

from __future__ import annotations

import asyncio
import base64
import ctypes
import hashlib
import hmac
import json
import random
import re
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime
from http.cookies import SimpleCookie
from typing import Any, Callable, Optional
from urllib.parse import quote, unquote, urlencode, urljoin, urlparse, parse_qs, urlunparse
from zoneinfo import ZoneInfo

import httpx

from storage import is_activity_expired

TZ_SHANGHAI = ZoneInfo("Asia/Shanghai")

K_DNF_QQ_CONNECT_APP_ID = "101491592"
K_DNF_AMS_TARGET_QQ_APP_ID = "1107991855"

K_DEFAULT_AMS_ENDPOINT = "https://comm.ams.game.qq.com/ams/ame/amesvr"
K_DEFAULT_IDE_ENDPOINT = "https://comm.ams.game.qq.com/ide/"
K_DEFAULT_IDE_BIND_ENDPOINT = "https://x6m5.ams.game.qq.com/ide/"
K_TENCENT_ACI_ROLE_URL = "https://comm.aci.game.qq.com/main"

K_DEFAULT_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
)

K_CHRONICLE_TGH_APP_ID = "1000045"
K_CHRONICLE_HMAC_SECRET = "nKJH89hh@8yoHJ98y&IOhIUt9hbOh98ht"
K_CHRONICLE_APP_ID_TASK = "1000042"
K_CHRONICLE_GAME_ID = "1006"
K_CHRONICLE_SUB_GAME_ID = "10014"
K_CHRONICLE_APP_ID = "1105742785"
K_CHRONICLE_VERSION_CODE = "2104150001"
K_CHRONICLE_VERSION_NAME = "4.15.0"

K_YOYO_BASE = "https://dzhu.qq.com/yoyo"
K_PEAK_BASE = "https://dzhu.qq.com/peak"
K_NATIVE_API_BASE = "https://api.dnfhelper.qq.com"

K_CHRONICLE_WEBVIEW_UA = (
    "Mozilla/5.0 (Linux; Android 13; 23113RKC6C Build/TKQ1.220829.002; wv) "
    "AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/134.0.0.0 Mobile Safari/537.36 "
    f"GH_QQConnect GameHelper_{K_CHRONICLE_SUB_GAME_ID}/{K_CHRONICLE_VERSION_CODE}"
)

_COOKIE_NAME_RE = re.compile(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$")
_ASCII_VAL_RE = re.compile(r"^[\x20-\x7e]*$")


def now_shanghai_iso() -> str:
    return datetime.now(TZ_SHANGHAI).isoformat(timespec="seconds")


def compute_gtk(skey_or_pskey: str) -> int:
    """Tencent g_tk / bkn (Times33 hash matching JS/Dart 32-bit signed semantics)."""
    h = 5381
    for ch in skey_or_pskey:
        shifted = ctypes.c_int32(h << 5).value
        h = ctypes.c_int32(h + shifted + ord(ch)).value
    return h & 0x7FFFFFFF


def normalize_uin(raw_uin: Optional[str]) -> Optional[str]:
    if not raw_uin:
        return None
    trimmed = re.sub(r"^[oO]", "", raw_uin.strip()).lstrip("0")
    if re.fullmatch(r"\d{5,15}", trimmed):
        return trimmed
    return None


def pick_gtk_secret(cookies: dict[str, str]) -> Optional[str]:
    for key in ("p_skey", "skey", "rv2"):
        val = (cookies.get(key) or "").strip()
        if val:
            return val
    return None


def interpolate_template(text: str, variables: dict[str, str]) -> str:
    return re.sub(
        r"\{\{\s*([a-zA-Z0-9_]+)\s*\}\}",
        lambda m: variables.get(m.group(1), ""),
        text,
    )


def _as_int(value: Any) -> Optional[int]:
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return int(value)
    if isinstance(value, str):
        try:
            return int(value.strip())
        except ValueError:
            return None
    return None


@dataclass
class StoredCookie:
    name: str
    value: str
    domain: str
    path: str = "/"
    secure: bool = False
    http_only: bool = False
    expires_at_epoch_sec: Optional[int] = None

    @property
    def is_expired(self) -> bool:
        if self.expires_at_epoch_sec is None:
            return False
        return int(time.time()) > self.expires_at_epoch_sec

    @property
    def key(self) -> str:
        return f"{self.domain.lower()}|{self.path}|{self.name}"

    def matches_host(self, host: str) -> bool:
        target = host.lower()
        dom = self.domain.lower()
        if dom.startswith("."):
            bare = dom[1:]
            return target == bare or target.endswith(dom)
        return target == dom or target.endswith(f".{dom}")

    def to_json(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "name": self.name,
            "value": self.value,
            "domain": self.domain,
            "path": self.path,
            "secure": self.secure,
            "httpOnly": self.http_only,
        }
        if self.expires_at_epoch_sec is not None:
            out["expiresAtEpochSec"] = self.expires_at_epoch_sec
        return out

    @classmethod
    def from_json(cls, data: dict[str, Any]) -> StoredCookie:
        exp = data.get("expiresAtEpochSec")
        return cls(
            name=str(data.get("name") or ""),
            value=str(data.get("value") or ""),
            domain=str(data.get("domain") or ""),
            path=str(data.get("path") or "/"),
            secure=data.get("secure") is True,
            http_only=data.get("httpOnly") is True,
            expires_at_epoch_sec=int(exp) if isinstance(exp, (int, float)) else None,
        )


class CookieJar:
    """In-memory mirror of Dart CookieJarStore."""

    def __init__(self, cookies: Optional[list[dict[str, Any]]] = None) -> None:
        self._cookies: dict[str, StoredCookie] = {}
        if cookies:
            for item in cookies:
                if not isinstance(item, dict):
                    continue
                c = StoredCookie.from_json(item)
                if c.name and c.domain and not c.is_expired:
                    self._cookies[c.key] = c

    def export_cookies(self) -> list[dict[str, Any]]:
        return [c.to_json() for c in self._cookies.values() if not c.is_expired]

    def set_cookie(self, cookie: StoredCookie) -> None:
        if not cookie.name or not cookie.domain:
            return
        if not cookie.value:
            self._cookies.pop(cookie.key, None)
        else:
            self._cookies[cookie.key] = cookie

    def absorb_set_cookies(self, request_url: str, set_cookie_headers: list[str]) -> None:
        if not set_cookie_headers:
            return
        parsed_req = urlparse(request_url)
        req_host = parsed_req.hostname or ""
        seven_days_later = int(time.time()) + 7 * 24 * 3600

        for header_line in set_cookie_headers:
            sc = SimpleCookie()
            try:
                sc.load(header_line)
            except Exception:
                continue
            for name, morsel in sc.items():
                raw_domain = str(morsel["domain"] or "").strip() or req_host
                raw_path = str(morsel["path"] or "").strip() or "/"
                max_age_raw = str(morsel["max-age"] or "").strip()
                expires_raw = str(morsel["expires"] or "").strip()
                max_age = _as_int(max_age_raw) if max_age_raw else None

                if not morsel.value or (max_age is not None and max_age <= 0):
                    self._cookies.pop(f"{raw_domain.lower()}|{raw_path}|{name}", None)
                    continue

                exp = seven_days_later
                if max_age is not None:
                    exp = int(time.time()) + max_age
                elif expires_raw:
                    try:
                        from email.utils import parsedate_to_datetime
                        dt = parsedate_to_datetime(expires_raw)
                        exp = int(dt.timestamp())
                    except Exception:
                        exp = seven_days_later

                self.set_cookie(
                    StoredCookie(
                        name=name,
                        value=morsel.value,
                        domain=raw_domain,
                        path=raw_path,
                        secure=bool(morsel["secure"]),
                        http_only=bool(morsel["httponly"]),
                        expires_at_epoch_sec=exp,
                    )
                )

    def get_cookies_map_for_url(self, target_url: str) -> dict[str, str]:
        parsed = urlparse(target_url)
        target_host = (parsed.hostname or "dnf.qq.com").lower()
        valid = [c for c in self._cookies.values() if not c.is_expired]
        out: dict[str, str] = {}

        # 1. Broad .qq.com cookies first
        for c in valid:
            dom = c.domain.lower()
            if (
                dom.endswith("qq.com")
                and not c.matches_host("dnf.qq.com")
                and not c.matches_host(target_host)
                and dom in (".qq.com", "qq.com")
            ):
                out[c.name] = c.value

        # 2. dnf.qq.com cookies
        for c in valid:
            if c.matches_host("dnf.qq.com"):
                out[c.name] = c.value

        # 3. Target host cookies (most specific wins)
        matched = [c for c in valid if c.matches_host(target_host)]
        matched.sort(key=lambda c: len(c.domain))
        for c in matched:
            out[c.name] = c.value
        return out

    def build_cookie_header_for_url(self, url: str) -> str:
        merged = self.get_cookies_map_for_url(url)
        parts = []
        for k, v in merged.items():
            if v and _COOKIE_NAME_RE.match(k) and _ASCII_VAL_RE.match(v):
                parts.append(f"{k}={v}")
        return "; ".join(parts)


@dataclass
class HttpResponseData:
    status_code: int
    content: bytes
    headers: dict[str, str]

    def text_utf8(self) -> str:
        return self.content.decode("utf-8", errors="replace")

    def text_gbk_or_utf8(self) -> str:
        try:
            return self.content.decode("gb18030")
        except Exception:
            return self.text_utf8()


async def direct_fetch(
    client: httpx.AsyncClient,
    cookie_jar: CookieJar,
    url: str,
    *,
    method: str = "GET",
    headers: Optional[dict[str, str]] = None,
    body: Optional[str] = None,
    follow_redirects: bool = True,
    max_redirects: int = 4,
) -> HttpResponseData:
    current_url = url
    current_method = method.upper()
    current_body = body
    base_headers = dict(headers or {})

    for hop in range(max_redirects + 1):
        req_headers = {
            k: v
            for k, v in base_headers.items()
            if _ASCII_VAL_RE.match(v)
        }
        has_explicit_cookie = any(k.lower() == "cookie" for k in req_headers)
        if not has_explicit_cookie:
            cookie_hdr = cookie_jar.build_cookie_header_for_url(current_url)
            if cookie_hdr:
                req_headers["Cookie"] = cookie_hdr

        content_bytes: Optional[bytes] = None
        if current_body is not None and current_method not in ("GET", "HEAD"):
            content_bytes = current_body.encode("utf-8")

        resp = await client.request(
            current_method,
            current_url,
            headers=req_headers,
            content=content_bytes,
            follow_redirects=False,
        )

        set_cookies = resp.headers.get_list("set-cookie")
        if set_cookies:
            cookie_jar.absorb_set_cookies(current_url, set_cookies)

        loc = resp.headers.get("location")
        if follow_redirects and loc and 300 <= resp.status_code < 400 and hop < max_redirects:
            current_url = urljoin(current_url, loc)
            current_method = "GET"
            current_body = None
            continue

        flat_headers = {k.lower(): v for k, v in resp.headers.items()}
        return HttpResponseData(
            status_code=resp.status_code,
            content=resp.content,
            headers=flat_headers,
        )

    raise RuntimeError(f"重定向次数过多: {url}")


# ---- Response Parser ----

_AUTH_EXPIRED_CODES = {"101", "102", "100001", "100002", "-100001", "400001", "401"}
_RATE_LIMIT_CODES = {"190001", "99999", "-9999", "429"}

_AUTH_PATTERNS = [
    re.compile(r"未登录"),
    re.compile(r"登录态"),
    re.compile(r"重新登录"),
    re.compile(r"登录失效"),
    re.compile(r"请先登录"),
    re.compile(r"invalid.*skey", re.IGNORECASE),
    re.compile(r"need.*login", re.IGNORECASE),
]

_ALREADY_CLAIMED_PATTERNS = [
    re.compile(p)
    for p in (
        r"已领取",
        r"已经领取",
        r"重复领取",
        r"领取过",
        r"已签到",
        r"已经签到",
        r"今日已",
        r"已达上限",
        r"达到上限",
        r"不能重复",
        r"已兑换",
        r"已参与",
        r"已用完",
        r"次数已用完",
        r"已耗尽",
    )
]

_NOT_QUALIFIED_PATTERNS = [
    re.compile(p)
    for p in (
        r"未绑定",
        r"尚未绑定",
        r"先绑定",
        r"绑定大区",
        r"绑定角色",
        r"资格不足",
        r"无资格",
        r"没有资格",
        r"不满足",
        r"未满足",
        r"尚未.*登录游戏",
        r"未登录游戏",
        r"次数不足",
        r"积分不足",
        r"未达到",
        r"活动已结束",
        r"活动结束",
        r"领取已结束",
        r"已结束",
        r"不在活动时间",
        r"已过期",
        r"尚未开始",
        r"尚未加入",
        r"未加入",
        r"请先加入",
        r"请先于",
        r"请先领取",
        r"请先完成",
        r"尚未完成",
        r"尚未达成",
        r"未达成",
        r"未完成",
    )
]

_RATE_LIMIT_PATTERNS = [
    re.compile(p)
    for p in (
        r"系统繁忙",
        r"请求频繁",
        r"操作频繁",
        r"操作太快",
        r"稍后再试",
        r"活动太火爆",
        r"拥挤",
    )
]

_REWARD_DIRECT_KEYS = (
    "sPackageName",
    "packageName",
    "sPrizeName",
    "prizeName",
    "sRewardName",
    "rewardName",
    "giftName",
    "itemName",
    "sGoodsName",
    "sItemName",
)


def parse_loose_json(raw_text: str) -> Optional[dict[str, Any]]:
    trimmed = raw_text.strip()
    if not trimmed:
        return None
    try:
        parsed = json.loads(trimmed)
        if isinstance(parsed, dict):
            return parsed
    except Exception:
        pass

    # Handle Tencent JSONP wrappers like: try{miloJsonpCb_12345({...});}catch(e){}
    jsonp_match = re.search(r"[A-Za-z0-9_$]+\s*\(\s*(\{[\s\S]*\})\s*\)", trimmed)
    if jsonp_match:
        try:
            parsed = json.loads(jsonp_match.group(1))
            if isinstance(parsed, dict):
                return parsed
        except Exception:
            pass

    first = trimmed.find("{")
    last = trimmed.rfind("}")
    if first >= 0 and last > first:
        try:
            parsed = json.loads(trimmed[first : last + 1])
            if isinstance(parsed, dict):
                return parsed
        except Exception:
            return None
    return None


def _read_str(obj: Optional[dict[str, Any]], keys: tuple[str, ...]) -> Optional[str]:
    if not isinstance(obj, dict):
        return None
    for k in keys:
        val = obj.get(k)
        if isinstance(val, str) and val.strip():
            return val.strip()
        if isinstance(val, (int, float)) and not isinstance(val, bool):
            return str(val)
    return None


def _collect_rewards(obj: dict[str, Any]) -> list[str]:
    rewards: list[str] = []
    seen_vals: set[str] = set()
    visited: set[int] = set()

    def walk(node: Any, depth: int) -> None:
        if node is None or depth > 5:
            return
        if not isinstance(node, (dict, list)):
            return
        nid = id(node)
        if nid in visited:
            return
        visited.add(nid)

        if isinstance(node, list):
            for item in node:
                walk(item, depth + 1)
            return

        for k in _REWARD_DIRECT_KEYS:
            v = node.get(k)
            if isinstance(v, str) and v.strip():
                text = v.strip()
                if text not in seen_vals:
                    seen_vals.add(text)
                    rewards.append(text)
        for v in node.values():
            if isinstance(v, (dict, list)):
                walk(v, depth + 1)

    walk(obj, 0)
    return rewards


@dataclass
class ParsedApiResponse:
    outcome: str
    ret_code: Optional[str]
    message: str
    rewards: list[str]
    raw_preview: str


def parse_tencent_api_response(raw_text: str, http_status: int) -> ParsedApiResponse:
    normalized = re.sub(r"\s+", " ", raw_text).strip()
    raw_preview = normalized[:320]

    if http_status in (401, 403):
        return ParsedApiResponse(
            outcome="auth_expired",
            ret_code=str(http_status),
            message=f"HTTP {http_status}：登录态可能已过期或无权限",
            rewards=[],
            raw_preview=raw_preview,
        )
    if http_status == 429:
        return ParsedApiResponse(
            outcome="rate_limited",
            ret_code="429",
            message="HTTP 429：请求过于频繁，需要降速重试",
            rewards=[],
            raw_preview=raw_preview,
        )
    if http_status >= 500:
        return ParsedApiResponse(
            outcome="rate_limited",
            ret_code=str(http_status),
            message=f"HTTP {http_status}：服务端繁忙",
            rewards=[],
            raw_preview=raw_preview,
        )

    data = parse_loose_json(raw_text)
    if data is None:
        snippet = raw_preview[:120]
        return ParsedApiResponse(
            outcome="error",
            ret_code=str(http_status),
            message=f"非 JSON 响应：{snippet}" if snippet else "空响应",
            rewards=[],
            raw_preview=raw_preview,
        )

    effective_data = data
    nested_data = data.get("data")
    if isinstance(nested_data, str) and nested_data.strip().startswith("{"):
        inner = parse_loose_json(nested_data)
        if inner is not None:
            effective_data = inner

    flow_ret = effective_data.get("flowRet") if isinstance(effective_data.get("flowRet"), dict) else None
    mod_ret = effective_data.get("modRet") if isinstance(effective_data.get("modRet"), dict) else None
    j_data = effective_data.get("jData") if isinstance(effective_data.get("jData"), dict) else None

    top_ret = _read_str(effective_data, ("ret", "iRet", "code", "errcode", "status"))
    flow_code = _read_str(flow_ret, ("iRet", "ret", "code"))
    mod_code = _read_str(mod_ret, ("iRet", "ret", "code"))
    ide_code = _read_str(j_data, ("iRet", "ret", "code"))

    effective_code = top_ret
    if flow_code is not None and flow_code != "0":
        effective_code = flow_code
    elif mod_code is not None:
        effective_code = mod_code
    elif ide_code is not None:
        effective_code = ide_code
    elif flow_code is not None:
        effective_code = flow_code

    message = (
        _read_str(mod_ret, ("sMsg", "msg", "message"))
        or _read_str(j_data, ("sMsg", "msg", "message"))
        or _read_str(flow_ret, ("sMsg", "msg", "message"))
        or _read_str(effective_data, ("sMsg", "msg", "message", "errmsg"))
        or ("请求成功" if effective_code == "0" else "接口返回异常")
    )

    rewards = _collect_rewards(effective_data)
    if not rewards:
        gift_match = re.search(r"恭喜您获得了(?:礼包|奖励|道具)?[：:]\s*([^,，!！\r\n]+)", message)
        if gift_match and gift_match.group(1).strip():
            rewards.append(gift_match.group(1).strip())

    raw_top_msg = _read_str(effective_data, ("msg", "sMsg", "message")) or ""
    if re.search(r"no\s*g_tk", raw_top_msg, re.IGNORECASE) or re.search(
        r'"msg"\s*:\s*"no\s*g_tk"', raw_text, re.IGNORECASE
    ):
        return ParsedApiResponse(
            outcome="auth_expired",
            ret_code=effective_code or "-3",
            message="老版道聚城需传统 QQ 登录态 (skey/g_tk)，请在客户端重新同步登录态",
            rewards=[],
            raw_preview=raw_preview,
        )

    is_role_check_err = bool(re.search(r"角色校验错误", message))
    is_game_login_task = bool(re.search(r"登录游戏", message))
    if not is_role_check_err and not is_game_login_task:
        if (effective_code is not None and effective_code in _AUTH_EXPIRED_CODES) or any(
            p.search(message) for p in _AUTH_PATTERNS
        ):
            return ParsedApiResponse(
                outcome="auth_expired",
                ret_code=effective_code,
                message=message,
                rewards=[],
                raw_preview=raw_preview,
            )

    if (effective_code is not None and effective_code in _RATE_LIMIT_CODES) or any(
        p.search(message) for p in _RATE_LIMIT_PATTERNS
    ):
        return ParsedApiResponse(
            outcome="rate_limited",
            ret_code=effective_code,
            message=message,
            rewards=[],
            raw_preview=raw_preview,
        )

    if any(p.search(message) for p in _ALREADY_CLAIMED_PATTERNS):
        return ParsedApiResponse(
            outcome="already_claimed",
            ret_code=effective_code,
            message=message,
            rewards=[],
            raw_preview=raw_preview,
        )

    if any(p.search(message) for p in _NOT_QUALIFIED_PATTERNS):
        return ParsedApiResponse(
            outcome="not_qualified",
            ret_code=effective_code,
            message=message,
            rewards=[],
            raw_preview=raw_preview,
        )

    if effective_code in ("0", "200"):
        suffix = f"（获得：{'、'.join(rewards)}）" if rewards else ""
        return ParsedApiResponse(
            outcome="success",
            ret_code=effective_code,
            message=f"{message}{suffix}",
            rewards=rewards,
            raw_preview=raw_preview,
        )

    return ParsedApiResponse(
        outcome="error",
        ret_code=effective_code,
        message=message,
        rewards=[],
        raw_preview=raw_preview,
    )


# ---- ACI Role Query (for ide_bind auto-bind) ----

def _parse_js_object_literal(raw_text: str) -> Optional[dict[str, Any]]:
    start = raw_text.find("{")
    end = raw_text.rfind("}")
    if start < 0 or end <= start:
        return None
    body = raw_text[start : end + 1]
    try:
        parsed = json.loads(body)
        if isinstance(parsed, dict):
            return parsed
    except Exception:
        pass

    buf: list[str] = []
    i = 0
    while i < len(body):
        ch = body[i]
        if ch in ("'", '"'):
            quote_char = ch
            buf.append('"')
            i += 1
            while i < len(body):
                c = body[i]
                if c == "\\" and i + 1 < len(body):
                    nxt = body[i + 1]
                    buf.append("'" if nxt == "'" else f"\\{nxt}")
                    i += 2
                    continue
                if c == quote_char:
                    buf.append('"')
                    i += 1
                    break
                if c == '"':
                    buf.append('\\"')
                elif c == "\n":
                    buf.append("\\n")
                elif c == "\r":
                    buf.append("\\r")
                else:
                    buf.append(c)
                i += 1
            continue
        buf.append(ch)
        i += 1

    normalized = re.sub(r'([{,]\s*)([a-zA-Z_][a-zA-Z0-9_]*)(\s*:)', r'\1"\2"\3', "".join(buf))
    normalized = re.sub(r",\s*([}\]])", r"\1", normalized)
    try:
        parsed = json.loads(normalized)
        if isinstance(parsed, dict):
            return parsed
    except Exception:
        return None
    return None


def parse_dnf_role_result(raw_text: str, area_id: str) -> dict[str, Any]:
    compact = re.sub(r"\s+", " ", raw_text).strip()
    raw_preview = compact[:400]
    obj = _parse_js_object_literal(raw_text)
    if obj is None:
        return {
            "ok": False,
            "areaId": area_id,
            "roles": [],
            "message": "解析腾讯角色接口响应失败",
            "rawPreview": raw_preview,
        }

    ret_code = _as_int(obj.get("retCode"))
    if ret_code is None:
        ret_code = -1
    msg = str(obj.get("msg") or "").strip()

    if ret_code == -1019 or re.search(r"未登录|登录态|重新登录", msg):
        return {
            "ok": False,
            "areaId": area_id,
            "roles": [],
            "retCode": str(ret_code),
            "message": "未登录或登录态已过期",
            "rawPreview": raw_preview,
        }

    if ret_code != 0:
        return {
            "ok": False,
            "areaId": area_id,
            "roles": [],
            "retCode": str(ret_code),
            "message": msg or f"查询角色失败（错误码 {ret_code}）",
            "rawPreview": raw_preview,
        }

    data_str = str(obj.get("data") or "")
    params: dict[str, str] = {}
    for part in data_str.split("&"):
        if "=" not in part:
            continue
        k, v = part.split("=", 1)
        if k.strip():
            params[k.strip()] = v

    res_flag = params.get("result")
    if res_flag and _as_int(res_flag) != 0:
        return {
            "ok": False,
            "areaId": area_id,
            "roles": [],
            "retCode": res_flag,
            "message": "当前查询人数较多或该区暂不可查询",
            "rawPreview": raw_preview,
        }

    role_msg = params.get("msg") or params.get("_webplat_msg") or ""
    if not role_msg:
        return {
            "ok": True,
            "areaId": area_id,
            "roles": [],
            "retCode": "0",
            "message": "该大区下暂无 DNF 角色",
            "rawPreview": raw_preview,
        }

    segments = [s for s in role_msg.split("|") if s.strip()]
    roles: list[dict[str, str]] = []
    first_tokens = segments[0].strip().split() if segments else []
    start_idx = 0 if len(first_tokens) >= 2 and re.fullmatch(r"\d{4,}", first_tokens[0]) else 1

    for idx in range(start_idx, len(segments)):
        parts = segments[idx].strip().split()
        if len(parts) >= 2:
            roles.append(
                {
                    "roleId": parts[0],
                    "roleName": unquote(parts[1]),
                    "roleJob": parts[2] if len(parts) > 2 else "",
                    "roleLevel": parts[3] if len(parts) > 3 else "",
                }
            )

    return {
        "ok": True,
        "areaId": area_id,
        "roles": roles,
        "retCode": "0",
        "message": f"成功获取 {len(roles)} 个角色" if roles else "该大区下暂无 DNF 角色",
        "rawPreview": raw_preview,
        "checkparam": obj.get("checkparam") if isinstance(obj.get("checkparam"), str) else None,
        "md5str": obj.get("md5str") if isinstance(obj.get("md5str"), str) else None,
    }


async def fetch_dnf_roles(
    client: httpx.AsyncClient,
    cookie_jar: CookieJar,
    area_id: str,
) -> dict[str, Any]:
    clean_area = area_id.strip()
    if not clean_area:
        return {"ok": False, "areaId": "", "roles": [], "message": "未配置大区"}

    merged = cookie_jar.get_cookies_map_for_url(K_TENCENT_ACI_ROLE_URL)
    dnf_map = cookie_jar.get_cookies_map_for_url("https://dnf.qq.com/")
    openid = dnf_map.get("openid") or ""
    access_token = dnf_map.get("access_token") or ""
    appid = dnf_map.get("appid") or K_DNF_QQ_CONNECT_APP_ID
    acctype = dnf_map.get("acctype") or "qc"

    cb = f"{int(time.time() * 1000)}{random.randint(0, 19999)}"
    query_params: dict[str, str] = {
        "game": "dnf",
        "area": clean_area,
        "sCloudApiName": "ams.gameattr.role",
        "callback": cb,
    }

    if openid and access_token:
        query_params.update(
            {
                "needGopenid": "1",
                "isPreengage": "1",
                "sAMSTrusteeship": "1",
                "sAMSAcctype": "qq",
                "sAMSAccessToken": access_token,
                "sAMSAppOpenId": openid,
                "sAMSTargetAppId": K_DNF_AMS_TARGET_QQ_APP_ID,
                "sAMSSourceAppId": appid,
                "openid": "<sAMSGameOpenId>",
                "iUin": "<sAMSGameOpenId>",
                "uin": "<sAMSGameOpenId>",
            }
        )
        cookie_header = (
            f"acctype={acctype}; openid={openid}; "
            f"access_token={access_token}; appid={appid}"
        )
    else:
        secret = pick_gtk_secret(merged)
        if secret:
            query_params["g_tk"] = str(compute_gtk(secret))
        cookie_header = "; ".join(f"{k}={v}" for k, v in merged.items() if v)

    target_url = f"{K_TENCENT_ACI_ROLE_URL}?{urlencode(query_params)}"
    headers = {"Referer": "https://dnf.qq.com/"}
    if cookie_header:
        headers["Cookie"] = cookie_header

    try:
        res = await direct_fetch(client, cookie_jar, target_url, method="GET", headers=headers)
        return parse_dnf_role_result(res.text_gbk_or_utf8(), clean_area)
    except Exception as exc:
        return {"ok": False, "areaId": clean_area, "roles": [], "message": f"查询角色失败：{exc}"}


# ---- Request Builder ----

def _extract_origin(url_str: str) -> str:
    parsed = urlparse(url_str)
    if parsed.scheme and parsed.netloc:
        return f"{parsed.scheme}://{parsed.netloc}"
    return "https://dnf.qq.com"


def _build_template_vars(
    account: dict[str, Any],
    cookies: dict[str, str],
    gtk: Optional[int],
) -> dict[str, str]:
    return {
        "uin": str(account.get("uin") or ""),
        "area": str(account.get("areaId") or ""),
        "areaId": str(account.get("areaId") or ""),
        "roleId": str(account.get("roleId") or ""),
        "roleName": str(account.get("roleName") or ""),
        "skey": cookies.get("skey") or "",
        "p_skey": cookies.get("p_skey") or "",
        "g_tk": str(gtk) if gtk is not None else "",
        "timestamp": str(int(time.time() * 1000)),
    }


def build_step_request(
    account: dict[str, Any],
    activity: dict[str, Any],
    step: dict[str, Any],
    cookie_jar: CookieJar,
) -> dict[str, Any]:
    kind = str(step.get("kind") or "").lower()
    act_url = str(activity.get("url") or "").strip()

    if kind == "ams" and isinstance(step.get("ams"), dict):
        cfg = step["ams"]
        base_url = str(cfg.get("endpoint") or "").strip() or K_DEFAULT_AMS_ENDPOINT
        referer = str(cfg.get("referer") or "").strip() or act_url or "https://dnf.qq.com/"
        cookies = cookie_jar.get_cookies_map_for_url(base_url)
        gtk_secret = pick_gtk_secret(cookies)
        gtk = compute_gtk(gtk_secret) if gtk_secret else None
        vars_map = _build_template_vars(account, cookies, gtk)

        svc = str(cfg.get("sServiceType") or "") or "dnf"
        query = {
            "ameVersion": "0.3",
            "sServiceType": interpolate_template(svc, vars_map),
            "iActivityId": interpolate_template(str(cfg.get("iActivityId") or ""), vars_map),
            "sServiceDepartment": "group_k",
            "sSDID": "",
            "isXhrPost": "true",
        }
        if isinstance(cfg.get("queryParams"), dict):
            for k, v in cfg["queryParams"].items():
                query[str(k)] = interpolate_template(str(v), vars_map)

        form: dict[str, str] = {
            "iActivityId": interpolate_template(str(cfg.get("iActivityId") or ""), vars_map),
            "iFlowId": interpolate_template(str(cfg.get("iFlowId") or ""), vars_map),
            "sServiceType": interpolate_template(svc, vars_map),
            "xhr": "1",
            "xhrPostKey": f"xhr_{int(time.time() * 1000)}",
            "isXhrPost": "true",
        }
        if gtk is not None:
            form["g_tk"] = str(gtk)
        area_id = str(account.get("areaId") or "")
        if area_id:
            form["sArea"] = area_id
        if isinstance(cfg.get("extraParams"), dict):
            for k, v in cfg["extraParams"].items():
                form[str(k)] = interpolate_template(str(v), vars_map)

        return {
            "url": f"{base_url}?{urlencode(query)}",
            "method": "POST",
            "headers": {
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                "X-Requested-With": "XMLHttpRequest",
                "Referer": referer,
                "Origin": _extract_origin(referer),
                "User-Agent": K_DEFAULT_UA,
            },
            "body": urlencode(form),
        }

    if kind == "ide" and isinstance(step.get("ide"), dict):
        cfg = step["ide"]
        base_url = str(cfg.get("endpoint") or "").strip() or K_DEFAULT_IDE_ENDPOINT
        referer = str(cfg.get("referer") or "").strip() or act_url or "https://dnf.qq.com/"
        cookies = cookie_jar.get_cookies_map_for_url(base_url)
        gtk_secret = pick_gtk_secret(cookies)
        gtk = compute_gtk(gtk_secret) if gtk_secret else None
        vars_map = _build_template_vars(account, cookies, gtk)

        parsed_u = urlparse(base_url)
        if isinstance(cfg.get("queryParams"), dict) and cfg["queryParams"]:
            merged_q = {k: v[-1] for k, v in parse_qs(parsed_u.query, keep_blank_values=True).items()}
            for k, v in cfg["queryParams"].items():
                merged_q[str(k)] = interpolate_template(str(v), vars_map)
            base_url = urlunparse(parsed_u._replace(query=urlencode(merged_q)))

        i_chart = interpolate_template(str(cfg.get("iChartId") or ""), vars_map)
        i_sub = interpolate_template(str(cfg.get("iSubChartId") or "") or str(cfg.get("iChartId") or ""), vars_map)
        eas_url_raw = str(cfg.get("easUrl") or "") or referer
        form = {
            "iChartId": i_chart,
            "iSubChartId": i_sub,
            "sIdeToken": interpolate_template(str(cfg.get("sIdeToken") or ""), vars_map),
            "e_code": "0",
            "g_code": "0",
            "eas_url": quote(eas_url_raw, safe=""),
            "eas_refer": quote(referer, safe=""),
        }
        if cookies.get("openid") and cookies.get("access_token"):
            form["needGopenid"] = "1"
            form["isPreengage"] = "1"
        if gtk is not None:
            form["g_tk"] = str(gtk)
        if isinstance(cfg.get("extraParams"), dict):
            for k, v in cfg["extraParams"].items():
                form[str(k)] = interpolate_template(str(v), vars_map)

        return {
            "url": base_url,
            "method": "POST",
            "headers": {
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                "X-Requested-With": "XMLHttpRequest",
                "Referer": referer,
                "Origin": _extract_origin(referer),
                "User-Agent": K_DEFAULT_UA,
            },
            "body": urlencode(form),
        }

    if kind == "ceiba" and isinstance(step.get("ceiba"), dict):
        cfg = step["ceiba"]
        base_endpoint = (
            str(cfg.get("endpoint") or "").strip()
            or "https://agw.xinyue.qq.com/amp2.WPESrv/WPEIndex"
        )
        referer = str(cfg.get("referer") or "").strip() or act_url or "https://act.xinyue.qq.com/"
        cookies = cookie_jar.get_cookies_map_for_url(base_endpoint)

        headers: dict[str, str] = {
            "Content-Type": "application/json; charset=UTF-8",
            "T-MODE": "true",
            "Referer": referer,
            "Origin": _extract_origin(referer),
            "User-Agent": K_DEFAULT_UA,
        }
        if cookies.get("openid") and cookies.get("access_token"):
            headers["T-OPENID"] = cookies["openid"]
            headers["T-APPID"] = cookies.get("appid") or K_DNF_QQ_CONNECT_APP_ID
            headers["T-ACCESS-TOKEN"] = cookies["access_token"]
            headers["T-ACCOUNT-TYPE"] = cookies.get("acctype") or "qc"
        elif cookies.get("uin") and cookies.get("skey"):
            headers["T-OPENID"] = re.sub(r"^[0o]+", "", cookies["uin"], flags=re.IGNORECASE)
            headers["T-APPID"] = ""
            headers["T-ACCESS-TOKEN"] = cookies["skey"]
            headers["T-ACCOUNT-TYPE"] = "qq"

        inner_data: dict[str, Any] = {"ceiba_plat_id": "android"}
        if isinstance(cfg.get("extraData"), dict):
            inner_data.update(cfg["extraData"])

        act_id = str(cfg.get("actId") or "")
        flow_id = str(cfg.get("flowId") or "")
        payload = {
            "biz_id": str(cfg.get("bizId") or "") or "tgclub",
            "act_id": act_id,
            "flow_id": flow_id,
            "data": json.dumps(inner_data, ensure_ascii=False),
        }
        parsed_u = urlparse(base_endpoint)
        merged_q = {k: v[-1] for k, v in parse_qs(parsed_u.query, keep_blank_values=True).items()}
        merged_q["flowId"] = flow_id
        merged_q["actId"] = act_id
        target_url = urlunparse(parsed_u._replace(query=urlencode(merged_q)))

        return {
            "url": target_url,
            "method": "POST",
            "headers": headers,
            "body": json.dumps(payload, ensure_ascii=False),
        }

    if kind == "http" and isinstance(step.get("http"), dict):
        cfg = step["http"]
        raw_url = str(cfg.get("url") or "")
        cookies = cookie_jar.get_cookies_map_for_url(raw_url)
        gtk_secret = pick_gtk_secret(cookies)
        gtk = compute_gtk(gtk_secret) if gtk_secret else None
        vars_map = _build_template_vars(account, cookies, gtk)

        target_url = interpolate_template(raw_url, vars_map)
        referer = interpolate_template(
            str(cfg.get("referer") or "").strip() or act_url or "https://dnf.qq.com/",
            vars_map,
        )
        headers = {
            "Referer": referer,
            "Origin": _extract_origin(referer),
            "User-Agent": K_DEFAULT_UA,
        }
        if isinstance(cfg.get("headers"), dict):
            for k, v in cfg["headers"].items():
                headers[str(k)] = interpolate_template(str(v), vars_map)

        method = str(cfg.get("method") or "POST").upper()
        body: Optional[str] = None
        if method == "POST":
            body_type = str(cfg.get("bodyType") or "none")
            raw_body = cfg.get("body")
            if body_type == "form" and isinstance(raw_body, dict):
                form = {str(k): interpolate_template(str(v), vars_map) for k, v in raw_body.items()}
                body = urlencode(form)
                headers.setdefault("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
            elif body_type == "json":
                if isinstance(raw_body, str):
                    body = interpolate_template(raw_body, vars_map)
                elif isinstance(raw_body, dict):
                    body = json.dumps(
                        {str(k): interpolate_template(str(v), vars_map) for k, v in raw_body.items()},
                        ensure_ascii=False,
                    )
                headers.setdefault("Content-Type", "application/json; charset=UTF-8")
            elif body_type == "raw" and isinstance(raw_body, str):
                body = interpolate_template(raw_body, vars_map)

        return {
            "url": target_url,
            "method": method,
            "headers": headers,
            "body": body,
        }

    raise ValueError(f'步骤 "{step.get("name")}" 缺少对应类型 ({kind}) 的配置')


# ---- Chronicle 4.0 ----

def _rfc3986_encode(val: str) -> str:
    return quote(val, safe="-_.~")


def sign_chronicle_request(method: str, path: str, params: dict[str, str]) -> str:
    sorted_query = "&".join(f"{k}={params[k]}" for k in sorted(params.keys()))
    base_str = f"{method.upper()}&{_rfc3986_encode(path)}&{_rfc3986_encode(sorted_query)}"
    digest = hmac.new(
        K_CHRONICLE_HMAC_SECRET.encode("utf-8"),
        base_str.encode("utf-8"),
        hashlib.sha1,
    ).digest()
    return base64.b64encode(digest).decode("ascii")


def build_clsq_verify_header(token: str, uin: str, user_id: str) -> str:
    return base64.b64encode(f"{token};{uin};{user_id}".encode("utf-8")).decode("ascii")


def extract_circle_id_from_payload(payload: Any) -> Optional[str]:
    if not isinstance(payload, dict):
        return None
    data = payload.get("data")
    candidates: list[Any] = []
    if isinstance(data, list):
        candidates.append(data)
    elif isinstance(data, dict):
        candidates.extend([data.get("list"), data.get("circles"), data.get("items")])
    candidates.append(payload.get("list"))

    for arr in candidates:
        if not isinstance(arr, list):
            continue
        for item in arr:
            if not isinstance(item, dict):
                continue
            raw = item.get("cleId") or item.get("cirId") or item.get("circleId") or item.get("id")
            text = str(raw).strip() if raw is not None else ""
            if text and text != "0":
                return text
    return None


def extract_unique_role_id_from_payload(
    payload: Any,
    target_role_id: Optional[str] = None,
) -> Optional[str]:
    matches: list[tuple[str, str, bool]] = []
    seen: set[int] = set()

    def walk(node: Any) -> None:
        if node is None or not isinstance(node, (dict, list)):
            return
        nid = id(node)
        if nid in seen:
            return
        seen.add(nid)
        if isinstance(node, list):
            for item in node:
                walk(item)
            return
        raw_u = node.get("uniqueRoleId") or node.get("unique_role_id") or node.get("sUniqueRoleId")
        if raw_u is not None and str(raw_u).strip():
            u_str = str(raw_u).strip()
            r_str = str(node.get("roleId") or node.get("sRoleId") or node.get("role_id") or "").strip()
            main_val = node.get("isMainRole") or node.get("is_main_role") or node.get("mainRole") or 0
            is_main = _as_int(main_val) == 1
            matches.append((u_str, r_str, is_main))
        for v in node.values():
            if isinstance(v, (dict, list)):
                walk(v)

    walk(payload)
    if not matches:
        return None
    clean_target = (target_role_id or "").strip()
    if clean_target:
        for u_str, r_str, _ in matches:
            if r_str == clean_target:
                return u_str
    for u_str, _, is_main in matches:
        if is_main:
            return u_str
    return matches[0][0]


async def run_chronicle_automation(
    *,
    account: dict[str, Any],
    activity_id: str,
    activity_name: str,
    step_id: str,
    step_name: str,
    config: dict[str, Any],
    client: httpx.AsyncClient,
    cookie_jar: CookieJar,
    on_sub_log: Optional[Callable[[str, str], None]] = None,
) -> dict[str, Any]:
    t0 = time.monotonic()
    timestamp = now_shanghai_iso()
    helper = account.get("helperAuth") if isinstance(account.get("helperAuth"), dict) else None
    user_id = str(helper.get("userId") or "").strip() if helper else ""
    token = str(helper.get("token") or "").strip() if helper else ""

    if not helper or not user_id or not token:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": activity_id,
            "activityName": activity_name,
            "outcome": "not_qualified",
            "retCode": "NO_HELPER_TOKEN",
            "message": "尚未配置 DNF 助手凭据（userId / token），请先在客户端重新「QQ 一码双登」后托管",
            "rewards": [],
            "rawPreview": "missing helperAuth.userId or helperAuth.token",
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    raw_uin = str(helper.get("uin") or account.get("uin") or "")
    uin = raw_uin if re.fullmatch(r"\d{5,15}", raw_uin) else re.sub(r"^QC:", "", raw_uin, flags=re.IGNORECASE)
    s_partition = str(account.get("areaId") or "").strip()
    s_role_id = str(account.get("roleId") or "").strip()
    unique_role_id = str(helper.get("uniqueRoleId") or "").strip() or s_role_id

    dnf_cookies = cookie_jar.get_cookies_map_for_url("https://dnf.qq.com/")
    dzhu_cookies = cookie_jar.get_cookies_map_for_url("https://dzhu.qq.com/")
    app_openid = (
        str(helper.get("openid") or "").strip()
        or dzhu_cookies.get("appOpenid")
        or dzhu_cookies.get("openid")
        or dnf_cookies.get("openid")
        or ""
    ).strip()
    access_token = (
        str(helper.get("accessToken") or "").strip()
        or dzhu_cookies.get("accessToken")
        or dzhu_cookies.get("access_token")
        or dnf_cookies.get("access_token")
        or ""
    ).strip()

    kc_parts = ["acctype=qc"]
    if uin:
        kc_parts.append(f"uin=o0{uin}")
    if app_openid:
        kc_parts.extend(
            [
                f"openid={app_openid}",
                f"openId={app_openid}",
                f"appOpenid={app_openid}",
                f"appOpenId={app_openid}",
            ]
        )
    if access_token:
        kc_parts.extend([f"access_token={access_token}", f"accessToken={access_token}"])
    kc_parts.extend([f"appid={K_CHRONICLE_APP_ID}", f"appId={K_CHRONICLE_APP_ID}"])
    kc_cookie_hdr = "; ".join(kc_parts) if (app_openid and access_token) else ""

    base_headers: dict[str, str] = {
        "Clsq-Verify": build_clsq_verify_header(token, uin, user_id),
        "Referer": "https://dzhu.qq.com/fe/dnf/calculation4.0/",
        "Origin": "https://dzhu.qq.com",
        "User-Agent": K_CHRONICLE_WEBVIEW_UA,
    }
    if kc_cookie_hdr:
        base_headers["Cookie"] = kc_cookie_hdr

    sub_game_id = str(helper.get("cGameId") or "").strip() or K_CHRONICLE_SUB_GAME_ID

    async def native_post(sub_path: str, extra: Optional[dict[str, str]] = None) -> dict[str, Any]:
        payload: dict[str, str] = {
            "userId": user_id,
            "token": token,
            "cGameId": K_CHRONICLE_GAME_ID,
            "cCurrentGameId": sub_game_id,
            "gameId": K_CHRONICLE_GAME_ID,
            "cLoginType": "1",
            "cSystem": "android",
            "cClientVersionCode": K_CHRONICLE_VERSION_CODE,
            "cClientVersionName": K_CHRONICLE_VERSION_NAME,
            "cRand": str(int(time.time() * 1000)),
            "uin": uin,
        }
        if extra:
            payload.update(extra)
        res = await direct_fetch(
            client,
            cookie_jar,
            f"{K_NATIVE_API_BASE}{sub_path}",
            method="POST",
            headers={
                "Clsq-Verify": build_clsq_verify_header(token, uin, user_id),
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                "User-Agent": f"GameHelper/{K_CHRONICLE_VERSION_NAME} Android",
            },
            body=urlencode(payload),
        )
        text = res.text_utf8()
        try:
            decoded = json.loads(text)
            if isinstance(decoded, dict):
                return decoded
        except Exception:
            pass
        return {"returnCode": -1, "returnMsg": text[:200]}

    # Resolve 10-digit Assistant uniqueRoleId if needed
    if not unique_role_id or unique_role_id == s_role_id:
        for ep, ex in (
            ("/game/mainroles", {}),
            ("/game/allrolelistv2", {"targetUserId": user_id}),
            ("/game/allrolelist", {"targetUserId": user_id}),
        ):
            try:
                role_res = await native_post(ep, ex)
                resolved = extract_unique_role_id_from_payload(role_res, target_role_id=s_role_id)
                if resolved and resolved != s_role_id:
                    unique_role_id = resolved
                    if on_sub_log:
                        on_sub_log("info", f"编年有礼 4.0：已自动解析助手 uniqueRoleId={unique_role_id}")
                    break
            except Exception:
                pass

    def build_peak_fo() -> dict[str, str]:
        fo: dict[str, str] = {
            "userId": user_id,
            "gameId": K_CHRONICLE_GAME_ID,
            "sPartition": s_partition,
            "sRoleId": s_role_id,
            "game_code": "dnf",
            "token": token,
            "uin": uin,
            "uniqueRoleId": unique_role_id,
            "openid": "",
        }
        if app_openid:
            fo["appOpenid"] = app_openid
        if access_token:
            fo["accessToken"] = access_token
        return fo

    def build_base_fo() -> dict[str, str]:
        fo = build_peak_fo()
        fo.update(
            {
                "cGameId": sub_game_id,
                "cCurrentGameId": sub_game_id,
                "cSystem": "android",
                "cClientVersionCode": K_CHRONICLE_VERSION_CODE,
                "cClientVersionName": K_CHRONICLE_VERSION_NAME,
            }
        )
        return fo

    async def yoyo_post(sub_path: str, extra: Optional[dict[str, str]] = None) -> dict[str, Any]:
        path = f"/yoyo{sub_path}"
        payload = build_base_fo()
        if extra:
            payload.update(extra)
        payload["cRand"] = str(int(time.time() * 1000))
        payload["tghappid"] = K_CHRONICLE_TGH_APP_ID
        sig = sign_chronicle_request("POST", path, payload)
        body = urlencode({**payload, "sig": sig})
        res = await direct_fetch(
            client,
            cookie_jar,
            f"{K_YOYO_BASE}{sub_path}",
            method="POST",
            headers={
                **base_headers,
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
            },
            body=body,
        )
        text = res.text_utf8()
        try:
            decoded = json.loads(text)
            if isinstance(decoded, dict):
                return decoded
        except Exception:
            pass
        return {"returnCode": -1, "returnMsg": text[:200]}

    async def peak_get(sub_path: str, extra: Optional[dict[str, str]] = None) -> dict[str, Any]:
        path = f"/peak{sub_path}"
        query = build_peak_fo()
        if extra:
            query.update(extra)
        query["appidTask"] = K_CHRONICLE_APP_ID_TASK
        query["cRand"] = str(int(time.time() * 1000))
        query["tghappid"] = K_CHRONICLE_TGH_APP_ID
        sig = sign_chronicle_request("GET", path, query)
        qs = urlencode({**query, "sig": sig})
        res = await direct_fetch(
            client,
            cookie_jar,
            f"{K_PEAK_BASE}{sub_path}?{qs}",
            method="GET",
            headers=base_headers,
        )
        text = res.text_utf8()
        try:
            decoded = json.loads(text)
            if isinstance(decoded, dict):
                return decoded
        except Exception:
            pass
        return {"code": -1, "msg_err": text[:200]}

    cached_moment_id: Optional[str] = None

    async def fetch_sample_moment_id() -> Optional[str]:
        nonlocal cached_moment_id
        if cached_moment_id is not None:
            return cached_moment_id
        endpoints = (
            ("/moment/getlastmoment", {"page": "1", "pageSize": "10", "num": "10"}),
            ("/moment/cirrecomoments", {"page": "1", "pageSize": "10", "num": "10"}),
            ("/moment/home", {"page": "1", "pageSize": "10", "num": "10", "type": "0"}),
            ("/moment/feedlist", {"page": "1", "pageSize": "10", "num": "10", "type": "0"}),
        )
        for ep, ex in endpoints:
            feed = await native_post(ep, ex)
            data = feed.get("data")
            candidates: list[Any] = []
            if isinstance(data, dict):
                candidates.extend(
                    data.get(k)
                    for k in ("list", "moments", "momentList", "feedList", "feeds", "items")
                )
            elif isinstance(data, list):
                candidates.append(data)
            candidates.append(feed.get("list"))
            for arr in candidates:
                if isinstance(arr, list) and arr and isinstance(arr[0], dict):
                    first = arr[0]
                    nested = first["moment"] if isinstance(first.get("moment"), dict) else first
                    mid = str(
                        nested.get("momentId")
                        or nested.get("id")
                        or nested.get("iId")
                        or first.get("momentId")
                        or first.get("id")
                        or ""
                    )
                    if mid:
                        cached_moment_id = mid
                        return mid
        return None

    async def execute_native_behavior(task: dict[str, Any]) -> None:
        name = str(task.get("name") or "")
        action_id = str(task.get("mActionId") or "")

        if re.search(r"排行", name):
            loc_res = await yoyo_post("/share/getalllocations")
            prof_res = await yoyo_post("/share/getlbsprofessionlist", {"gameId": K_CHRONICLE_GAME_ID})
            loc_list = loc_res.get("data") if isinstance(loc_res.get("data"), list) else []
            prof_data = prof_res.get("data")
            job_list = (
                prof_data.get("jobList")
                if isinstance(prof_data, dict) and isinstance(prof_data.get("jobList"), list)
                else []
            )
            code = str(loc_list[0].get("fullId") or "440000") if loc_list and isinstance(loc_list[0], dict) else "440000"
            role_job_id = str(job_list[0].get("szCareerId") or "0") if job_list and isinstance(job_list[0], dict) else "0"
            rank_res = await yoyo_post(
                "/share/getlbsranklist",
                {
                    "gameId": K_CHRONICLE_GAME_ID,
                    "type": "1",
                    "roleJobId": role_job_id,
                    "code": code,
                    "isShare": "1",
                },
            )
            if on_sub_log:
                on_sub_log(
                    "info",
                    f"编年行为[查看地区排行榜] => code={code}, ret={rank_res.get('returnCode') or rank_res.get('result') or 'ok'}",
                )
        elif action_id == "045" or re.search(r"圈子", name):
            reco = await native_post(
                "/circle/getrecocirclelist",
                {"userId": user_id, "gameId": sub_game_id, "dstType": "1"},
            )
            cle_id = extract_circle_id_from_payload(reco)
            if cle_id is None:
                gc = await native_post(
                    "/circle/getgamecircle",
                    {"gameId": sub_game_id, "timeStamp": "0"},
                )
                cle_id = extract_circle_id_from_payload(gc)
            cle_id = cle_id or "4714"

            await native_post(
                "/moment/hottopiclist",
                {"gameId": K_CHRONICLE_GAME_ID, "userId": user_id, "tagId": "4", "fromIds": ""},
            )
            if s_role_id:
                await native_post(
                    "/game/chatgroups",
                    {"roleId": s_role_id, "gameId": sub_game_id, "apiVersion": "2"},
                )
            detail = await native_post(
                "/circle/detail",
                {"gameId": sub_game_id, "cleId": cle_id},
            )
            feed_res = await native_post(
                "/circle/momentlist",
                {
                    "gameId": sub_game_id,
                    "cleId": cle_id,
                    "fromId": "0",
                    "fromIds": "",
                    "fromTime": "0",
                    "sortType": "0",
                    "apiVersion": "0",
                    "cornerVersion": "v2",
                },
            )
            if on_sub_log:
                on_sub_log(
                    "info",
                    f"编年行为[发现/进入圈子详细页] => gameId={sub_game_id}, cleId={cle_id}, "
                    f"detailRet={detail.get('returnCode') or detail.get('result') or 'ok'}, "
                    f"feedRet={feed_res.get('returnCode') or feed_res.get('result') or 'ok'}",
                )
        elif re.search(r"点赞|点个赞", name):
            mid = await fetch_sample_moment_id()
            like_params = {"roleId": s_role_id, "type": "1"}
            if mid is not None:
                like_params["momentId"] = mid
            like_res = await native_post("/moment/like", like_params)
            if on_sub_log:
                on_sub_log(
                    "info",
                    f"编年行为[动态点赞] => momentId={mid or 'default'}, ret={like_res.get('returnCode') or like_res.get('result') or 'ok'}",
                )
        elif re.search(r"分享|周报", name):
            share_res = await native_post(
                "/user/sharecallback",
                {
                    "source": "weekreport" if re.search(r"周报", name) else "moment",
                    "action": "1",
                    "id": action_id or "1",
                },
            )
            if on_sub_log:
                on_sub_log(
                    "info",
                    f"编年行为[分享回调:{name}] => ret={share_res.get('returnCode') or share_res.get('result') or 'ok'}",
                )
        elif re.search(r"浏览|阅读|资讯|内容|动态", name):
            mid = await fetch_sample_moment_id()
            if mid is not None:
                det = await native_post("/moment/detail", {"momentId": mid})
                if on_sub_log:
                    on_sub_log(
                        "info",
                        f"编年行为[浏览动态] => momentId={mid}, ret={det.get('returnCode') or det.get('result') or 'ok'}",
                    )
            else:
                info_list = await native_post("/game/listinfov2", {"page": "1", "pageSize": "10", "type": "0"})
                data = info_list.get("data")
                arr = data.get("list") if isinstance(data, dict) and isinstance(data.get("list"), list) else []
                first = arr[0] if arr and isinstance(arr[0], dict) else {}
                info_id = str(first.get("iInfoId") or first.get("infoId") or first.get("id") or "")
                det = (
                    await native_post("/game/infocolumndetail", {"infoId": info_id, "iInfoId": info_id})
                    if info_id
                    else info_list
                )
                if on_sub_log:
                    on_sub_log(
                        "info",
                        f"编年行为[浏览资讯] => infoId={info_id or 'list'}, ret={det.get('returnCode') or det.get('result') or 'ok'}",
                    )

        if action_id:
            rep = await yoyo_post("/dnf/actionreport", {"actionId": action_id})
            rep_code = rep.get("returnCode") if rep.get("returnCode") is not None else rep.get("result", "ok")
            rep_msg = str(rep.get("returnMsg") or rep.get("msg") or "").strip()
            if on_sub_log:
                extra_msg = f" ({rep_msg})" if rep_msg else ""
                on_sub_log(
                    "info",
                    f"编年上报 actionreport【{name or action_id}】(actionId={action_id}) => ret={rep_code}{extra_msg}",
                )

    def extract_tasks(res_obj: dict[str, Any]) -> list[dict[str, Any]]:
        data = res_obj.get("data")
        if not isinstance(data, dict):
            return []
        all_tasks: list[dict[str, Any]] = []
        for k in ("taskList", "dailyTaskList", "weeklyTaskList", "tasks", "list"):
            arr = data.get(k)
            if isinstance(arr, list):
                all_tasks.extend(item for item in arr if isinstance(item, dict))
        return all_tasks

    rewards: list[str] = []
    claimed_exp_count = 0
    claimed_gift_count = 0
    reported_count = 0

    try:
        task_res = await yoyo_post("/dnf/getusertasklist")
        if _as_int(task_res.get("returnCode")) == -30003:
            raw_json = json.dumps(task_res, ensure_ascii=False)
            return {
                "stepId": step_id,
                "stepName": step_name,
                "activityId": activity_id,
                "activityName": activity_name,
                "outcome": "auth_expired",
                "retCode": "-30003",
                "message": "DNF 助手登录态失效（token 过期或已在手机/模拟器另行登录），请重新「QQ 一码双登」后同步托管",
                "rewards": [],
                "rawPreview": raw_json[:260],
                "durationMs": int((time.monotonic() - t0) * 1000),
                "timestamp": timestamp,
            }

        tasks = extract_tasks(task_res)
        if on_sub_log:
            on_sub_log(
                "info",
                f"编年有礼 4.0：读取到 {len(tasks)} 个任务项（uniqueRoleId={unique_role_id}，accessToken={'有' if access_token else '无'}）",
            )

        if config.get("reportBehaviors", True):
            unfinished = [
                t
                for t in tasks
                if _as_int(t.get("mStatus")) == 0
                and str(t.get("mActionId") or "").strip()
                and str(t.get("mActionId") or "").strip() != "001"
                and not re.search(r"签到|地下城|登录游戏|在线|通关", str(t.get("name") or ""))
            ]
            for t in unfinished:
                await execute_native_behavior(t)
                reported_count += 1
                await asyncio.sleep(0.6)

            if unfinished:
                refreshed = await yoyo_post("/dnf/getusertasklist")
                refreshed_list = extract_tasks(refreshed)
                if refreshed_list:
                    tasks = refreshed_list
                    for u in unfinished:
                        uid = str(u.get("mActionId") or "")
                        after = next((t for t in tasks if str(t.get("mActionId") or "") == uid), None)
                        if after is not None and _as_int(after.get("mStatus")) != 2 and on_sub_log:
                            on_sub_log(
                                "warn",
                                f"编年任务【{after.get('name') or uid}】(actionId={uid}) 上报后状态仍为 mStatus={after.get('mStatus')}",
                            )

        sign_task_claimed = False
        if config.get("claimTasks", True):
            for t in tasks:
                name = str(t.get("name") or "")
                m_aid = str(t.get("mActionId") or "")
                m_status = _as_int(t.get("mStatus"))
                m_exp = _as_int(t.get("mExp")) or 0
                is_sign = m_aid == "001" or bool(re.search(r"签到", name))

                if m_aid and (m_status == 2 or (is_sign and m_status == 0)):
                    ex_params = {"actionId": m_aid, "accType": "qc"}
                    if access_token:
                        ex_params["accessToken"] = access_token
                    claim = await yoyo_post("/dnf/doactionincrexp", ex_params)
                    if _as_int(claim.get("result")) == 0 or _as_int(claim.get("returnCode")) == 0:
                        claimed_exp_count += 1
                        if is_sign:
                            sign_task_claimed = True
                        rewards.append(f"{name or m_aid} (+{m_exp}经验)")
                        if on_sub_log:
                            on_sub_log("success", f"编年领经验成功：【{name}】+{m_exp}")
                    else:
                        if on_sub_log:
                            on_sub_log(
                                "info",
                                f"编年任务【{name}】：{claim.get('returnMsg') or claim.get('msg') or '不可领取'}",
                            )
                    await asyncio.sleep(0.45)

                p_aid = str(t.get("pActionId") or "")
                p_status = _as_int(t.get("pStatus"))
                p_exp = _as_int(t.get("pExp")) or 0
                if p_aid and p_status == 2:
                    ex_p = {"actionId": p_aid, "accType": "qc"}
                    if access_token:
                        ex_p["accessToken"] = access_token
                    claim_p = await yoyo_post("/dnf/doactionincrexp", ex_p)
                    if _as_int(claim_p.get("result")) == 0 or _as_int(claim_p.get("returnCode")) == 0:
                        claimed_exp_count += 1
                        rewards.append(f"搭档奖励:{name or p_aid} (+{p_exp}经验)")
                        if on_sub_log:
                            on_sub_log("success", f"编年搭档奖励成功：【{name}】+{p_exp}")
                    await asyncio.sleep(0.45)

        if config.get("claimSign", True):
            today_ymd = datetime.now(TZ_SHANGHAI).strftime("%Y-%m-%d")
            month_sign_res, sign_list_res = await asyncio.gather(
                yoyo_post("/dnf/getmonthsigngifts"),
                peak_get("/list/sign"),
            )
            sign_gifts = [
                g
                for g in (sign_list_res.get("gifts") or [])
                if isinstance(g, dict)
            ]
            claimed_sign_keys: set[str] = set()

            async def claim_one_sign_gift(amsid: str, date_str: str, label: str) -> None:
                nonlocal claimed_gift_count
                key = f"{amsid}:{date_str}"
                if not amsid or key in claimed_sign_keys:
                    return
                claimed_sign_keys.add(key)
                send_res = await peak_get(
                    "/send/sign",
                    {"amsid": amsid, "date": date_str, "num": "1"},
                )
                if send_res.get("msg") == "success" or _as_int(send_res.get("code")) == 200:
                    claimed_gift_count += 1
                    rewards.append(label)
                    if on_sub_log:
                        on_sub_log("success", f"编年每日签到礼包领取成功：{label}")
                else:
                    if on_sub_log:
                        on_sub_log(
                            "warn",
                            f"编年签到礼包【{label}】：{send_res.get('msg_err') or send_res.get('msg') or send_res.get('code')}",
                        )
                await asyncio.sleep(0.5)

            month_data = month_sign_res.get("data")
            today_item: Optional[dict[str, Any]] = None
            if isinstance(month_data, dict):
                for v in month_data.values():
                    if isinstance(v, dict) and v.get("isToday") is True:
                        today_item = v
                        break
                if today_item is None and isinstance(month_data.get(today_ymd), dict):
                    today_item = month_data[today_ymd]
            elif isinstance(month_data, list):
                for v in month_data:
                    if isinstance(v, dict) and (v.get("isToday") is True or str(v.get("sDays") or "") == today_ymd):
                        today_item = v
                        break

            if today_item is not None:
                if _as_int(today_item.get("signStatus")) == 0 and not sign_task_claimed:
                    ex_s = {"actionId": "001", "accType": "qc"}
                    if access_token:
                        ex_s["accessToken"] = access_token
                    sign_exp = await yoyo_post("/dnf/doactionincrexp", ex_s)
                    if _as_int(sign_exp.get("result")) == 0 or _as_int(sign_exp.get("returnCode")) == 0:
                        claimed_exp_count += 1
                        sign_task_claimed = True
                        exp = _as_int(today_item.get("mExp")) or 10
                        rewards.append(f"DNF助手签到 (+{exp}经验)")
                        if on_sub_log:
                            on_sub_log("success", f"编年助手签到成功：+{exp} 经验")
                    await asyncio.sleep(0.4)

                if _as_int(today_item.get("giftStatus")) == 0:
                    item_days = str(today_item.get("sDays") or "") or None
                    item_code = str(today_item.get("sLbcode") or "") or None
                    matched_peak = next(
                        (
                            g
                            for g in sign_gifts
                            if (item_days and (str(g.get("sDays") or "") == item_days or str(g.get("date") or "") == item_days))
                            or (item_code and str(g.get("sLbcode") or "") == item_code)
                        ),
                        None,
                    )
                    amsid = item_code or str((matched_peak or {}).get("sLbcode") or "")
                    date_str = str((matched_peak or {}).get("date") or item_days or today_ymd)
                    label = str(today_item.get("sName") or (matched_peak or {}).get("sName") or f"今日签到礼包({date_str})")
                    await claim_one_sign_gift(amsid, date_str, label)

            for g in sign_gifts:
                st = _as_int(g.get("status"))
                code = str(g.get("sLbcode") or "")
                if st in (0, 3) and code:
                    await claim_one_sign_gift(
                        code,
                        str(g.get("date") or g.get("sDays") or today_ymd),
                        str(g.get("sName") or f"签到礼包({code})"),
                    )

            cum_res = await yoyo_post("/dnf/signcumulativereward")
            if (
                _as_int(cum_res.get("returnCode")) == 0
                and _as_int(cum_res.get("result")) == 0
                and isinstance(cum_res.get("data"), list)
                and cum_res["data"]
            ):
                for item in cum_res["data"]:
                    if not isinstance(item, dict):
                        continue
                    claimed_gift_count += 1
                    label = str(item.get("sAvatarName") or item.get("name") or item.get("giftName") or "月累签奖励")
                    rewards.append(label)
                    if on_sub_log:
                        on_sub_log("success", f"编年累签奖励领取成功：{label}")

        if config.get("claimLevelRewards", True):
            basic_res = await peak_get("/list/basic")
            unclaimed: list[tuple[int, dict[str, Any]]] = []
            for mold, key in ((1, "basic1List"), (2, "basic2List")):
                raw = basic_res.get(key)
                if not isinstance(raw, list):
                    continue
                for g in raw:
                    if (
                        isinstance(g, dict)
                        and _as_int(g.get("isUsed")) == 0
                        and _as_int(g.get("isLock")) == 0
                        and str(g.get("sLbCode") or "").strip()
                    ):
                        unclaimed.append((mold, g))

            if unclaimed:
                if on_sub_log:
                    on_sub_log("info", f"编年有礼 4.0：检测到 {len(unclaimed)} 个未领等级奖励，执行一键领取...")
                batch_res = await peak_get("/batchSend/basic", {"num": "1"})
                batch_num = _as_int(batch_res.get("sendNum")) or 0
                if _as_int(batch_res.get("code")) == 200 and batch_num > 0:
                    claimed_gift_count += batch_num
                    batch_gifts = [g for g in (batch_res.get("basicGifts") or []) if isinstance(g, dict)]
                    names = (
                        [str(g.get("giftName") or g.get("sName") or g.get("name") or f"等级礼包({g.get('sLbCode') or ''})") for g in batch_gifts]
                        if batch_gifts
                        else [str(g.get("giftName") or g.get("sName") or f"等级礼包({g.get('sLbCode')})") for _, g in unclaimed]
                    )
                    rewards.extend(names)
                    if on_sub_log:
                        on_sub_log("success", f"编年等级奖励一键领取成功（共 {batch_num} 个）：{'、'.join(names)}")
                else:
                    batch_code = _as_int(batch_res.get("code")) or -1
                    if on_sub_log:
                        on_sub_log(
                            "warn",
                            f"编年一键领取返回：{batch_res.get('msg_err') or batch_res.get('msg') or batch_res.get('code')}",
                        )
                    if batch_code != 51:
                        for mold, g in unclaimed:
                            code = str(g.get("sLbCode") or "")
                            if not code:
                                continue
                            send_res = await peak_get(
                                "/send/basic",
                                {
                                    "isLock": "0",
                                    "amsid": code,
                                    "iLbSel1": str(_as_int(g.get("iLbSel1")) or 0),
                                    "num": "1",
                                    "mold": str(mold),
                                },
                            )
                            if send_res.get("msg") == "success" or _as_int(send_res.get("code")) == 200:
                                claimed_gift_count += 1
                                label = str(g.get("giftName") or g.get("sName") or f"等级礼包({code})")
                                rewards.append(label)
                                if on_sub_log:
                                    on_sub_log("success", f"编年等级奖励领取成功：{label}")
                            await asyncio.sleep(0.55)

        total_claimed = claimed_exp_count + claimed_gift_count
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": activity_id,
            "activityName": activity_name,
            "outcome": "success" if total_claimed > 0 else "already_claimed",
            "retCode": "0",
            "message": (
                f"编年有礼 4.0 完成：上报 {reported_count} 项行为，领取 {claimed_exp_count} 项经验、{claimed_gift_count} 个礼包"
                if total_claimed > 0
                else f"编年有礼 4.0 今日暂无更多可领奖励（已上报 {reported_count} 项行为）"
            ),
            "rewards": rewards,
            "rawPreview": f"reported={reported_count}, exp={claimed_exp_count}, gifts={claimed_gift_count}",
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }
    except Exception as exc:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": activity_id,
            "activityName": activity_name,
            "outcome": "error",
            "retCode": None,
            "message": f"编年有礼 4.0 执行异常：{exc}",
            "rewards": rewards,
            "rawPreview": str(exc),
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }


# ---- IDE Auto-Bind ----

async def _execute_ide_auto_bind(
    *,
    account: dict[str, Any],
    activity: dict[str, Any],
    step: dict[str, Any],
    client: httpx.AsyncClient,
    cookie_jar: CookieJar,
) -> dict[str, Any]:
    t0 = time.monotonic()
    timestamp = now_shanghai_iso()
    cfg = step.get("ideBind") if isinstance(step.get("ideBind"), dict) else None
    step_id = str(step.get("id") or "")
    step_name = str(step.get("name") or "")
    act_id = str(activity.get("id") or "")
    act_name = str(activity.get("name") or "")

    if cfg is None:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": act_id,
            "activityName": act_name,
            "outcome": "error",
            "retCode": None,
            "message": "缺少 ideBind 配置",
            "rewards": [],
            "rawPreview": "",
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    endpoint = str(cfg.get("endpoint") or "").strip() or K_DEFAULT_IDE_BIND_ENDPOINT
    referer = str(cfg.get("referer") or "").strip() or str(activity.get("url") or "").strip() or "https://dnf.qq.com/"

    query_step = {
        "id": f"{step_id}-query",
        "name": "查询绑定大区",
        "kind": "ide",
        "ide": {
            "endpoint": endpoint,
            "iChartId": str(cfg.get("queryChartId") or ""),
            "iSubChartId": str(cfg.get("queryChartId") or ""),
            "sIdeToken": str(cfg.get("queryToken") or ""),
            "referer": referer,
            "extraParams": {"query": "true"},
        },
    }
    built_q = build_step_request(account, activity, query_step, cookie_jar)
    resp_q = await direct_fetch(
        client,
        cookie_jar,
        built_q["url"],
        method=built_q["method"],
        headers=built_q["headers"],
        body=built_q["body"],
    )
    query_text = resp_q.text_utf8()
    parsed_q = parse_tencent_api_response(query_text, resp_q.status_code)

    if parsed_q.outcome == "auth_expired":
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": act_id,
            "activityName": act_name,
            "outcome": "auth_expired",
            "retCode": parsed_q.ret_code,
            "message": parsed_q.message,
            "rewards": [],
            "rawPreview": parsed_q.raw_preview,
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    query_json = parse_loose_json(query_text) or {}
    j_data = query_json.get("jData") if isinstance(query_json.get("jData"), dict) else None
    bind_data = (
        (j_data.get("bindarea") if j_data and isinstance(j_data.get("bindarea"), dict) else None)
        or (j_data.get("data") if j_data and isinstance(j_data.get("data"), dict) else None)
        or j_data
        or {}
    )
    existing_area = str(
        bind_data.get("Farea")
        or bind_data.get("FPartition")
        or bind_data.get("area")
        or bind_data.get("partition")
        or bind_data.get("sArea")
        or ""
    )
    existing_role = str(
        bind_data.get("FroleName") or bind_data.get("roleName") or bind_data.get("sRoleName") or ""
    )

    if existing_area and existing_area != "0":
        decoded_role = unquote(existing_role)
        role_suffix = f", {decoded_role}" if decoded_role else ""
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": act_id,
            "activityName": act_name,
            "outcome": "already_claimed",
            "retCode": "0",
            "message": f"该活动已绑定大区 (area={existing_area}{role_suffix})，无需重复绑定",
            "rewards": [],
            "rawPreview": parsed_q.raw_preview,
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    area_id = str(account.get("areaId") or "")
    saved_role_id = str(account.get("roleId") or "")
    if not area_id or not saved_role_id:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": act_id,
            "activityName": act_name,
            "outcome": "not_qualified",
            "retCode": "NO_DEFAULT_ROLE",
            "message": "活动未绑定角色，且账号未保存默认大区和角色",
            "rewards": [],
            "rawPreview": parsed_q.raw_preview,
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    role_info = await fetch_dnf_roles(client, cookie_jar, area_id)
    if not role_info.get("ok") or not role_info.get("checkparam") or not role_info.get("md5str"):
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": act_id,
            "activityName": act_name,
            "outcome": "not_qualified",
            "retCode": role_info.get("retCode") or "ACI_FAIL",
            "message": f"自动绑角前拉取角色签名失败：{role_info.get('message')}",
            "rewards": [],
            "rawPreview": str(role_info.get("rawPreview") or ""),
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    roles = role_info.get("roles") or []
    matched = next((r for r in roles if r.get("roleId") == saved_role_id), roles[0] if roles else None)
    role_id = (matched or {}).get("roleId") or saved_role_id
    role_name = (matched or {}).get("roleName") or str(account.get("roleName") or "") or role_id
    area_name = str(account.get("areaName") or "") or area_id

    commit_step = {
        "id": f"{step_id}-commit",
        "name": "提交绑定默认角色",
        "kind": "ide",
        "ide": {
            "endpoint": endpoint,
            "iChartId": str(cfg.get("commitChartId") or ""),
            "iSubChartId": str(cfg.get("commitChartId") or ""),
            "sIdeToken": str(cfg.get("commitToken") or ""),
            "referer": referer,
            "extraParams": {
                "query": "false",
                "sArea": area_id,
                "sPartition": area_id,
                "sAreaName": quote(area_name, safe=""),
                "sRoleId": role_id,
                "sRoleName": quote(role_name, safe=""),
                "sMd5str": role_info["md5str"],
                "sCheckparam": role_info["checkparam"],
                "ams_md5str": role_info["md5str"],
                "ams_checkparam": role_info["checkparam"],
            },
        },
    }
    built_c = build_step_request(account, activity, commit_step, cookie_jar)
    resp_c = await direct_fetch(
        client,
        cookie_jar,
        built_c["url"],
        method=built_c["method"],
        headers=built_c["headers"],
        body=built_c["body"],
    )
    parsed_c = parse_tencent_api_response(resp_c.text_utf8(), resp_c.status_code)

    return {
        "stepId": step_id,
        "stepName": step_name,
        "activityId": act_id,
        "activityName": act_name,
        "outcome": parsed_c.outcome,
        "retCode": parsed_c.ret_code,
        "message": (
            f"已自动绑定默认角色：{area_name} · {role_name}"
            if parsed_c.outcome == "success"
            else f"自动绑定角色结果：{parsed_c.message}"
        ),
        "rewards": [],
        "rawPreview": parsed_c.raw_preview,
        "durationMs": int((time.monotonic() - t0) * 1000),
        "timestamp": timestamp,
    }


def _format_helper_reward_list(raw_list: Any) -> str:
    if not isinstance(raw_list, list):
        return ""
    parts: list[str] = []
    for item in raw_list:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        if not name:
            continue
        num_val = _as_int(item.get("num"))
        if num_val is not None and num_val > 0:
            parts.append(f"{name}×{num_val}")
        else:
            parts.append(name)
    return "、".join(parts)


def _as_bool(v: Any) -> bool:
    if isinstance(v, bool):
        return v
    if isinstance(v, (int, float)):
        return v != 0
    if isinstance(v, str):
        return v.strip().lower() in ("true", "1")
    return False


def _resolve_ordered_exchange_catalog(
    catalog: list[dict[str, Any]],
    prefs: Optional[list[dict[str, Any]]],
) -> list[dict[str, Any]]:
    if not catalog:
        return []
    if not prefs:
        return [dict(item) for item in catalog if isinstance(item, dict)]
    by_key = {str(item.get("key") or ""): item for item in catalog if isinstance(item, dict)}
    seen: set[str] = set()
    ordered: list[dict[str, Any]] = []
    for pref in prefs:
        if not isinstance(pref, dict):
            continue
        key = str(pref.get("key") or "")
        item = by_key.get(key)
        if item is None or key in seen:
            continue
        seen.add(key)
        merged = dict(item)
        merged["enabled"] = pref.get("enabled", True) is not False
        ordered.append(merged)
    for item in catalog:
        if not isinstance(item, dict):
            continue
        key = str(item.get("key") or "")
        if key and key not in seen:
            seen.add(key)
            ordered.append(dict(item))
    return ordered


def _find_matching_exchange_item(
    pref: dict[str, Any],
    live_items: list[dict[str, Any]],
) -> Optional[dict[str, Any]]:
    target_id = str(pref.get("rewardId") or "").strip()
    if target_id:
        for item in live_items:
            if str(item.get("id") or "").strip() == target_id:
                return item
    keyword = str(pref.get("matchKeyword") or pref.get("label") or "").strip().lower()
    if not keyword:
        return None
    for item in live_items:
        full = _format_helper_reward_list(item.get("rewardList")).lower()
        raw_name = str(item.get("name") or "").strip().lower()
        if full == keyword or raw_name == keyword or full.startswith(keyword) or raw_name.startswith(keyword):
            return item
    for item in live_items:
        full = _format_helper_reward_list(item.get("rewardList")).lower()
        raw_name = str(item.get("name") or "").strip().lower()
        if keyword in full or keyword in raw_name:
            return item
    return None


async def run_helper_act_automation(
    *,
    account: dict[str, Any],
    activity_id: str,
    activity_name: str,
    step_id: str,
    step_name: str,
    config: dict[str, Any],
    client: httpx.AsyncClient,
    cookie_jar: CookieJar,
    on_sub_log: Optional[Callable[[str, str], None]] = None,
) -> dict[str, Any]:
    """Generic DNF Helper zangyi/activity automation with strict truncated priority exchange."""
    t0 = time.monotonic()
    timestamp = now_shanghai_iso()
    helper = account.get("helperAuth") if isinstance(account.get("helperAuth"), dict) else {}
    user_id = str(helper.get("userId") or "").strip()
    token = str(helper.get("token") or "").strip()

    if not user_id or not token:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": activity_id,
            "activityName": activity_name,
            "outcome": "not_qualified",
            "retCode": "NO_HELPER_TOKEN",
            "message": "尚未配置 DNF 助手凭据（userId / token），请先在客户端完成「QQ 一码双登」",
            "rewards": [],
            "rawPreview": "missing helperAuth.userId or helperAuth.token",
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    raw_uin = str(helper.get("uin") or account.get("uin") or "")
    uin = raw_uin if re.match(r"^\d{5,15}$", raw_uin) else re.sub(r"^QC:", "", raw_uin, flags=re.IGNORECASE)
    base_url = str(config.get("baseUrl") or "https://dzhu.qq.com/zangyi/activity/act").strip()
    route_prefix = str(config.get("routePrefix") or "treasure").strip()
    act_param_id = str(config.get("activityId") or "").strip()
    source = str(config.get("source") or "dz").strip()
    sub_game_id = str(config.get("gameId") or helper.get("cGameId") or K_CHRONICLE_SUB_GAME_ID).strip()
    c_game_id = str(config.get("cGameId") or K_CHRONICLE_GAME_ID).strip()
    referer = str(config.get("referer") or "").strip() or "https://dzhu.qq.com/"
    origin = _extract_origin(base_url)
    topic_id = str(config.get("topicId") or "").strip()
    share_fallback_id = str(config.get("shareTaskFallbackId") or "").strip()
    complete_tasks = config.get("completeTasks", True) is not False
    do_lottery = config.get("doLottery", True) is not False
    max_draws = _as_int(config.get("maxLotteryDraws")) or 50
    claim_cum = config.get("claimCumRewards", True) is not False
    auto_exchange = config.get("autoExchange", True) is not False
    truncate_exchange = config.get("truncateExchange", True) is not False
    currency_name = str(config.get("currencyName") or "灵石").strip()
    catalog = config.get("exchangeCatalog") if isinstance(config.get("exchangeCatalog"), list) else []

    area_id = str(account.get("areaId") or "").strip()
    role_id = str(account.get("roleId") or "").strip() or str(helper.get("uniqueRoleId") or "").strip()
    verify_header = build_clsq_verify_header(token, uin, user_id)

    async def native_post(sub_path: str, extra: Optional[dict[str, str]] = None) -> dict[str, Any]:
        payload = {
            "userId": user_id,
            "token": token,
            "cGameId": c_game_id,
            "cCurrentGameId": sub_game_id,
            "gameId": sub_game_id,
            "cLoginType": "1",
            "cSystem": "android",
            "cClientVersionCode": K_CHRONICLE_VERSION_CODE,
            "cClientVersionName": K_CHRONICLE_VERSION_NAME,
            "cRand": str(int(time.time() * 1000)),
            "uin": uin,
            **(extra or {}),
        }
        res = await direct_fetch(
            client,
            cookie_jar,
            f"https://api.dnfhelper.qq.com{sub_path}",
            method="POST",
            headers={
                "Clsq-Verify": verify_header,
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                "User-Agent": f"GameHelper/{K_CHRONICLE_VERSION_NAME} Android",
            },
            body=urlencode({k: v for k, v in payload.items() if v}),
        )
        decoded = parse_loose_json(res.text_utf8())
        return decoded if isinstance(decoded, dict) else {"returnCode": -1, "returnMsg": res.text_utf8()[:200]}

    if not role_id or not area_id:
        try:
            role_res = await native_post("/game/mainroles")
            data = role_res.get("data")
            if isinstance(data, list) and data:
                chosen = next((x for x in data if isinstance(x, dict) and _as_int(x.get("isMainRole")) == 1), None)
                if chosen is None:
                    chosen = next((x for x in data if isinstance(x, dict)), None)
                if isinstance(chosen, dict):
                    if not role_id:
                        role_id = str(chosen.get("roleId") or chosen.get("sRoleId") or chosen.get("uniqueRoleId") or "").strip()
                    if not area_id:
                        area_id = str(chosen.get("serverId") or chosen.get("areaId") or chosen.get("sPartition") or "").strip()
        except Exception:
            pass

    async def act_post(action: str, extra: Optional[dict[str, str]] = None) -> dict[str, Any]:
        sep = "&" if "?" in base_url else "?"
        url = f"{base_url}{sep}r={route_prefix}/{action}"
        payload: dict[str, str] = {
            "gameId": sub_game_id,
            "cCurrentGameId": sub_game_id,
            "cGameId": c_game_id,
            "userId": user_id,
            "token": token,
            "cClientVersionCode": K_CHRONICLE_VERSION_CODE,
            "activityId": act_param_id,
            "source": source,
        }
        if area_id:
            payload["areaId"] = area_id
            payload["serverId"] = area_id
        if role_id:
            payload["originalRoleId"] = role_id
        if extra:
            payload.update(extra)
        res = await direct_fetch(
            client,
            cookie_jar,
            url,
            method="POST",
            headers={
                "Clsq-Verify": verify_header,
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                "Referer": referer,
                "Origin": origin,
                "User-Agent": K_CHRONICLE_WEBVIEW_UA,
            },
            body=urlencode({k: v for k, v in payload.items() if v}),
        )
        decoded = parse_loose_json(res.text_utf8())
        return decoded if isinstance(decoded, dict) else {"result": -1, "returnCode": -1, "returnMsg": res.text_utf8()[:200]}

    async def fetch_likeable_moment_id() -> Optional[str]:
        probes: list[tuple[str, dict[str, str]]] = []
        if topic_id:
            probes.append(("/moment/topicmoments", {"topicId": topic_id, "id": topic_id, "page": "1", "pageSize": "10"}))
        probes.extend([
            ("/moment/getlastmoment", {"page": "1", "pageSize": "10", "num": "10"}),
            ("/moment/cirrecomoments", {"page": "1", "pageSize": "10", "num": "10"}),
            ("/moment/home", {"page": "1", "pageSize": "10", "num": "10", "type": "0"}),
        ])
        for ep, ex in probes:
            try:
                feed = await native_post(ep, ex)
                data = feed.get("data")
                candidates: list[Any] = []
                if isinstance(data, dict):
                    candidates.extend([data.get(k) for k in ("list", "moments", "momentList", "feedList", "feeds", "items")])
                candidates.append(feed.get("list"))
                if isinstance(data, list):
                    candidates.append(data)
                for arr in candidates:
                    if not isinstance(arr, list):
                        continue
                    for entry in arr:
                        if not isinstance(entry, dict):
                            continue
                        nested = entry.get("moment") if isinstance(entry.get("moment"), dict) else entry
                        mid = str(
                            nested.get("momentId")
                            or nested.get("id")
                            or nested.get("iId")
                            or entry.get("momentId")
                            or entry.get("id")
                            or ""
                        ).strip()
                        if mid and mid != "0":
                            return mid
            except Exception:
                continue
        return None

    def is_auth_expired_resp(resp: dict[str, Any]) -> bool:
        return _as_int(resp.get("returnCode")) == -30003

    def is_ok_resp(resp: dict[str, Any]) -> bool:
        rc = _as_int(resp.get("returnCode"))
        rs = _as_int(resp.get("result"))
        return rc == 0 and (rs is None or rs == 0)

    def build_auth_expired(resp: dict[str, Any]) -> dict[str, Any]:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": activity_id,
            "activityName": activity_name,
            "outcome": "auth_expired",
            "retCode": "-30003",
            "message": "DNF 助手登录态失效（token 过期或已在手机/模拟器另行登录），请重新「QQ 一码双登」后同步",
            "rewards": [],
            "rawPreview": json.dumps(resp, ensure_ascii=False)[:260],
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }

    rewards: list[str] = []
    tasks_completed = 0
    tasks_claimed = 0
    draws_done = 0
    total_stone_gained = 0
    cum_claimed = 0
    exchanged_count = 0
    exchange_note: Optional[str] = None

    try:
        info_resp = await act_post("getInfo")
        if is_auth_expired_resp(info_resp):
            return build_auth_expired(info_resp)
        if not is_ok_resp(info_resp) or not isinstance(info_resp.get("data"), dict):
            return {
                "stepId": step_id,
                "stepName": step_name,
                "activityId": activity_id,
                "activityName": activity_name,
                "outcome": "error",
                "retCode": str(info_resp.get("returnCode") or ""),
                "message": str(info_resp.get("returnMsg") or info_resp.get("msg") or "获取活动信息失败"),
                "rewards": [],
                "rawPreview": json.dumps(info_resp, ensure_ascii=False)[:260],
                "durationMs": int((time.monotonic() - t0) * 1000),
                "timestamp": timestamp,
            }

        info: dict[str, Any] = dict(info_resp["data"])
        stone = _as_int(info.get("stone")) or 0
        remain_times = _as_int(info.get("remainTimes")) or 0
        used_times = _as_int(info.get("usedTimes")) or 0
        if on_sub_log:
            on_sub_log("info", f"初始状态：{currency_name}={stone}，剩余抽奖次数={remain_times}，累计消耗={used_times}")

        async def refresh_info() -> bool:
            nonlocal info, stone, remain_times, used_times
            nxt = await act_post("getInfo")
            if is_auth_expired_resp(nxt):
                return False
            if is_ok_resp(nxt) and isinstance(nxt.get("data"), dict):
                info = dict(nxt["data"])
                if _as_int(info.get("stone")) is not None:
                    stone = _as_int(info.get("stone")) or 0
                if _as_int(info.get("remainTimes")) is not None:
                    remain_times = _as_int(info.get("remainTimes")) or 0
                if _as_int(info.get("usedTimes")) is not None:
                    used_times = _as_int(info.get("usedTimes")) or 0
            return True

        # 1. Tasks
        if complete_tasks:
            tasks = [t for t in (info.get("taskList") or []) if isinstance(t, dict)]
            triggered = False
            for task in tasks:
                if (_as_int(task.get("status")) or 0) != 0:
                    continue
                t_id = str(task.get("id") or "").strip()
                t_type = str(task.get("type") or "").strip()
                t_title = str(task.get("title") or t_id).strip()
                if t_type == "share" or (share_fallback_id and t_id == share_fallback_id):
                    target_id = t_id or share_fallback_id
                    res = await act_post("taskComplete", {"taskId": target_id} if target_id else {})
                    if is_auth_expired_resp(res):
                        return build_auth_expired(res)
                    if is_ok_resp(res):
                        tasks_completed += 1
                        triggered = True
                        if on_sub_log:
                            on_sub_log("info", f"已完成分享任务【{t_title}】")
                    await asyncio.sleep(0.35)
                elif t_type in ("dz_view", "click_jump"):
                    mid = await fetch_likeable_moment_id()
                    if mid:
                        await native_post("/moment/detail", {"momentId": mid})
                        like_extra = {"momentId": mid, "type": "1"}
                        if role_id:
                            like_extra["roleId"] = role_id
                        like_res = await native_post("/moment/like", like_extra)
                        triggered = True
                        if on_sub_log:
                            on_sub_log("info", f"执行任务【{t_title}】动态点赞 (momentId={mid}) => ret={like_res.get('returnCode', like_res.get('result', 'ok'))}")
                        await asyncio.sleep(0.5)
                    if not await refresh_info():
                        return build_auth_expired({"returnCode": -30003})
                    updated = next((x for x in (info.get("taskList") or []) if isinstance(x, dict) and str(x.get("id") or "") == t_id), None)
                    ref_status = _as_int((updated or {}).get("status")) or 0
                    if ref_status == 1:
                        tasks_completed += 1
                    elif ref_status == 0 and t_id:
                        fb = await act_post("taskComplete", {"taskId": t_id})
                        if is_auth_expired_resp(fb):
                            return build_auth_expired(fb)
                        if is_ok_resp(fb):
                            tasks_completed += 1
                            triggered = True
            if triggered:
                if not await refresh_info():
                    return build_auth_expired({"returnCode": -30003})

            for task in [t for t in (info.get("taskList") or []) if isinstance(t, dict) and _as_int(t.get("status")) == 1]:
                t_id = str(task.get("id") or "").strip()
                t_title = str(task.get("title") or t_id).strip()
                if not t_id:
                    continue
                pick = await act_post("pickUpTaskReward", {"taskId": t_id})
                if is_auth_expired_resp(pick):
                    return build_auth_expired(pick)
                if is_ok_resp(pick):
                    tasks_claimed += 1
                    r_txt = _format_helper_reward_list((pick.get("data") or {}).get("rewardList") if isinstance(pick.get("data"), dict) else None)
                    if on_sub_log:
                        on_sub_log("success", f"领取任务【{t_title}】成功{f'：{r_txt}' if r_txt else ''}")
                await asyncio.sleep(0.35)
            if tasks_claimed > 0:
                if not await refresh_info():
                    return build_auth_expired({"returnCode": -30003})

        # 2. Quick Draw loop
        if do_lottery and remain_times > 0:
            while remain_times > 0 and draws_done < max_draws:
                before_stone = stone
                draw_res = await act_post("lottery")
                if is_auth_expired_resp(draw_res):
                    return build_auth_expired(draw_res)
                if not is_ok_resp(draw_res):
                    if on_sub_log:
                        on_sub_log("warn", f"快速抽奖停止：{draw_res.get('returnMsg') or draw_res.get('returnCode')}")
                    break
                draws_done += 1
                data = draw_res.get("data") if isinstance(draw_res.get("data"), dict) else {}
                nxt_stone = _as_int(data.get("stone"))
                gained = _as_int(data.get("addStone"))
                if gained is None:
                    gained = _as_int(data.get("gainStone"))
                if gained is None:
                    gained = (nxt_stone - before_stone) if nxt_stone is not None else 0
                if nxt_stone is not None:
                    stone = nxt_stone
                elif gained > 0:
                    stone += gained
                if gained > 0:
                    total_stone_gained += gained
                nxt_remain = _as_int(data.get("remainTimes"))
                remain_times = nxt_remain if nxt_remain is not None else (remain_times - 1)
                if on_sub_log:
                    g_txt = f"+{gained} {currency_name}，" if gained > 0 else ""
                    on_sub_log("success", f"快速抽奖 #{draws_done}：{g_txt}当前 {currency_name}={stone}，剩余次数={remain_times}")
                if remain_times > 0 and draws_done < max_draws:
                    await asyncio.sleep(0.45)
            if not await refresh_info():
                return build_auth_expired({"returnCode": -30003})

        # 3. Cumulative rewards
        if claim_cum:
            for item in [c for c in (info.get("cumRewardList") or []) if isinstance(c, dict) and _as_int(c.get("status")) == 1]:
                r_id = str(item.get("id") or "").strip()
                label = _format_helper_reward_list(item.get("rewardList"))
                pick = await act_post("pickUpCumReward", {"rewardId": r_id} if r_id else {})
                if is_auth_expired_resp(pick):
                    return build_auth_expired(pick)
                if is_ok_resp(pick):
                    cum_claimed += 1
                    r_name = label or f"累计奖励#{r_id}"
                    rewards.append(r_name)
                    if on_sub_log:
                        on_sub_log("success", f"领取累计奖励：{r_name}")
                await asyncio.sleep(0.35)
            if cum_claimed > 0:
                if not await refresh_info():
                    return build_auth_expired({"returnCode": -30003})

        # 4. Strict Truncated Priority Exchange
        if auto_exchange:
            raw_priorities = account.get("exchangePriorities")
            user_prefs = raw_priorities.get(activity_id) if isinstance(raw_priorities, dict) else None
            ordered = _resolve_ordered_exchange_catalog(catalog, user_prefs if isinstance(user_prefs, list) else None)
            enabled_prefs = [p for p in ordered if p.get("enabled", True) is not False]

            def is_sold_out(it: dict[str, Any]) -> bool:
                return _as_bool(it.get("totalLimitReached"))

            def is_user_maxed(it: dict[str, Any]) -> bool:
                if _as_bool(it.get("userLimitReached")):
                    return True
                ul = _as_int(it.get("userLimit")) or 0
                picked = _as_int(it.get("userPickedCount")) or 0
                return ul > 0 and picked >= ul

            truncated = False
            for pref in enabled_prefs:
                if truncated:
                    break
                live_items = [x for x in (info.get("exchangeList") or []) if isinstance(x, dict)]
                live = _find_matching_exchange_item(pref, live_items)
                if live is None:
                    continue
                live_id = str(live.get("id") or "").strip()
                live_name = _format_helper_reward_list(live.get("rewardList")) or str(pref.get("label") or live_id)

                if is_sold_out(live):
                    if on_sub_log:
                        on_sub_log("info", f"优先级【{live_name}】已全服售罄，顺延下一优先目标")
                    continue
                if is_user_maxed(live):
                    if on_sub_log:
                        on_sub_log("info", f"优先级【{live_name}】已达个人兑换上限，顺延下一优先目标")
                    continue

                for _ in range(20):
                    if is_sold_out(live) or is_user_maxed(live):
                        break
                    point = _as_int(live.get("point")) or 0
                    can_redeem = (stone >= point) if live.get("canRedeem") is None else _as_bool(live.get("canRedeem"))
                    if stone < point:
                        short = point - stone
                        msg = f"优先目标【{live_name}】需 {point} {currency_name}（当前 {stone}，差 {short}），{'按截断规则暂停后续兑换' if truncate_exchange else '跳过'}"
                        exchange_note = msg
                        if on_sub_log:
                            on_sub_log("info", msg)
                        if truncate_exchange:
                            truncated = True
                        break
                    if not can_redeem:
                        msg = f"优先目标【{live_name}】当前暂不可兑，{'按截断规则暂停后续兑换' if truncate_exchange else '跳过'}"
                        exchange_note = msg
                        if on_sub_log:
                            on_sub_log("info", msg)
                        if truncate_exchange:
                            truncated = True
                        break

                    ex_res = await act_post("exchange", {"rewardId": live_id})
                    if is_auth_expired_resp(ex_res):
                        return build_auth_expired(ex_res)
                    if not is_ok_resp(ex_res):
                        if on_sub_log:
                            on_sub_log("warn", f"兑换【{live_name}】失败：{ex_res.get('returnMsg') or ex_res.get('msg') or '失败'}")
                        if not await refresh_info():
                            return build_auth_expired({"returnCode": -30003})
                        live_items = [x for x in (info.get("exchangeList") or []) if isinstance(x, dict)]
                        refreshed = _find_matching_exchange_item(pref, live_items)
                        if refreshed is not None and (is_sold_out(refreshed) or is_user_maxed(refreshed)):
                            break
                        if truncate_exchange:
                            truncated = True
                        break

                    exchanged_count += 1
                    redeemed_txt = _format_helper_reward_list(
                        (ex_res.get("data") or {}).get("rewardList") if isinstance(ex_res.get("data"), dict) else None
                    )
                    disp = redeemed_txt or live_name
                    rewards.append(disp)
                    if on_sub_log:
                        on_sub_log("success", f"兑换成功：{disp}（消耗 {point} {currency_name}）")
                    await asyncio.sleep(0.45)
                    if not await refresh_info():
                        return build_auth_expired({"returnCode": -30003})
                    live_items = [x for x in (info.get("exchangeList") or []) if isinstance(x, dict)]
                    refreshed = _find_matching_exchange_item(pref, live_items)
                    if refreshed is None:
                        break
                    live = refreshed

        did_action = any([tasks_completed, tasks_claimed, draws_done, cum_claimed, exchanged_count])
        parts: list[str] = []
        if tasks_claimed > 0:
            parts.append(f"领任务 {tasks_claimed} 项")
        if draws_done > 0:
            g_str = f"(+{total_stone_gained}{currency_name})" if total_stone_gained > 0 else ""
            parts.append(f"快速抽奖 {draws_done} 次{g_str}")
        if cum_claimed > 0:
            parts.append(f"领累计礼 {cum_claimed} 项")
        if exchanged_count > 0:
            parts.append(f"兑换 {exchanged_count} 件")
        parts.append(f"当前{currency_name}={stone}")
        if exchange_note and exchanged_count == 0:
            parts.append(exchange_note)

        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": activity_id,
            "activityName": activity_name,
            "outcome": "success" if did_action else "already_claimed",
            "retCode": "0",
            "message": " · ".join(parts) if parts else "今日任务与抽奖均已完成",
            "rewards": rewards,
            "rawPreview": f"stone={stone}, remainTimes={remain_times}, usedTimes={used_times}, draws={draws_done}, exchanged={exchanged_count}",
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }
    except Exception as exc:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": activity_id,
            "activityName": activity_name,
            "outcome": "error",
            "retCode": None,
            "message": f"助手活动执行异常：{exc}",
            "rewards": rewards,
            "rawPreview": str(exc),
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }


async def execute_activity_step(
    *,
    account: dict[str, Any],
    activity: dict[str, Any],
    step: dict[str, Any],
    client: httpx.AsyncClient,
    cookie_jar: CookieJar,
    on_sub_log: Optional[Callable[[str, str], None]] = None,
) -> dict[str, Any]:
    t0 = time.monotonic()
    timestamp = now_shanghai_iso()
    kind = str(step.get("kind") or "").lower()
    step_id = str(step.get("id") or "")
    step_name = str(step.get("name") or "")
    act_id = str(activity.get("id") or "")
    act_name = str(activity.get("name") or "")

    try:
        if kind == "ide_bind":
            return await _execute_ide_auto_bind(
                account=account,
                activity=activity,
                step=step,
                client=client,
                cookie_jar=cookie_jar,
            )
        if kind == "helper_act":
            return await run_helper_act_automation(
                account=account,
                activity_id=act_id,
                activity_name=act_name,
                step_id=step_id,
                step_name=step_name,
                config=step.get("helperAct") if isinstance(step.get("helperAct"), dict) else {},
                client=client,
                cookie_jar=cookie_jar,
                on_sub_log=on_sub_log,
            )
        if kind == "chronicle":
            return await run_chronicle_automation(
                account=account,
                activity_id=act_id,
                activity_name=act_name,
                step_id=step_id,
                step_name=step_name,
                config=step.get("chronicle") if isinstance(step.get("chronicle"), dict) else {},
                client=client,
                cookie_jar=cookie_jar,
                on_sub_log=on_sub_log,
            )

        built = build_step_request(account, activity, step, cookie_jar)
        resp = await direct_fetch(
            client,
            cookie_jar,
            built["url"],
            method=built["method"],
            headers=built["headers"],
            body=built["body"],
        )
        parsed = parse_tencent_api_response(resp.text_utf8(), resp.status_code)
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": act_id,
            "activityName": act_name,
            "outcome": parsed.outcome,
            "retCode": parsed.ret_code,
            "message": parsed.message,
            "rewards": parsed.rewards,
            "rawPreview": parsed.raw_preview,
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }
    except Exception as exc:
        return {
            "stepId": step_id,
            "stepName": step_name,
            "activityId": act_id,
            "activityName": act_name,
            "outcome": "error",
            "retCode": None,
            "message": f"请求异常：{exc}",
            "rewards": [],
            "rawPreview": str(exc),
            "durationMs": int((time.monotonic() - t0) * 1000),
            "timestamp": timestamp,
        }


def _level_from_outcome(outcome: str) -> str:
    if outcome == "success":
        return "success"
    if outcome in ("already_claimed", "not_qualified", "skipped"):
        return "info"
    if outcome == "rate_limited":
        return "warn"
    return "error"


async def refresh_helper_token_silently(
    client: httpx.AsyncClient,
    account: dict[str, Any],
) -> tuple[bool, dict[str, Any], str]:
    """Silently renew DNF Assistant short-lived session token using the 90-day QQ OAuth openid + accessToken."""
    helper = account.get("helperAuth") if isinstance(account.get("helperAuth"), dict) else {}
    openid = str(helper.get("openid") or "").strip()
    access_token = str(helper.get("accessToken") or "").strip()
    if not openid or not access_token:
        return False, account, "缺少 90 天 QQ 授权凭据（openid/accessToken），无法静默续期"

    payload = {
        "loginType": "qqConnect",
        "appId": K_CHRONICLE_APP_ID,
        "keyType": "1",
        "openid": openid,
        "accessToken": access_token,
        "expiresIn": "7776000",
        "payToken": "",
        "cGameId": K_CHRONICLE_GAME_ID,
        "cCurrentGameId": K_CHRONICLE_GAME_ID,
        "cSystem": "android",
        "cClientVersionCode": K_CHRONICLE_VERSION_CODE,
        "cClientVersionName": K_CHRONICLE_VERSION_NAME,
        "cRand": str(int(time.time() * 1000)),
    }
    try:
        res = await direct_fetch(
            client,
            CookieJar([]),
            f"{K_NATIVE_API_BASE}/user/login",
            method="POST",
            headers={
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                "User-Agent": f"GameHelper/{K_CHRONICLE_VERSION_NAME} Android",
            },
            body=urlencode(payload),
        )
        decoded = parse_loose_json(res.text_utf8())
        if not isinstance(decoded, dict):
            return False, account, "静默续期响应格式异常"
        code = _as_int(decoded.get("returnCode") if decoded.get("returnCode") is not None else decoded.get("result"))
        data = decoded.get("data")
        if code == 0 and isinstance(data, dict) and data.get("userId") and data.get("token"):
            new_user_id = str(data.get("userId") or "").strip()
            new_token = str(data.get("token") or "").strip()
            if not new_user_id or not new_token:
                return False, account, "静默续期未返回有效 token"
            raw_uin = re.sub(r"\D", "", str(data.get("uin") or ""))
            next_helper = {
                **helper,
                "userId": new_user_id,
                "token": new_token,
            }
            if raw_uin:
                next_helper["uin"] = raw_uin
            updated_account = {
                **account,
                "helperAuth": next_helper,
                "lastLoginAt": now_shanghai_iso(),
            }
            return True, updated_account, "DNF 助手已使用 90 天授权无感续期并在线"
        msg = str(decoded.get("returnMsg") or decoded.get("msg") or "")
        return False, account, f"自动续期失败（code={code}{' ' + msg if msg else ''}）"
    except Exception as exc:
        return False, account, f"自动续期网络异常：{exc}"


async def probe_account_auth(
    account: dict[str, Any],
    cookies: list[dict[str, Any]],
    *,
    on_account_updated: Optional[Callable[[dict[str, Any]], None]] = None,
) -> dict[str, Any]:
    """Actively probe both core auth channels online:
    1) QQ Connect (official web + Xinyue Ceiba) via ams.game.qq.com/ams/userLoginSvr
    2) DNF Assistant (Chronicle 4.0) via dzhu.qq.com/yoyo/dnf/getusertasklist
       (with automatic silent renewal via saved 90-day openid+accessToken if short token expired)
    """
    cookie_jar = CookieJar(cookies)
    dnf_cookies = cookie_jar.get_cookies_map_for_url("https://dnf.qq.com/")
    helper = account.get("helperAuth") if isinstance(account.get("helperAuth"), dict) else {}

    openid = str(dnf_cookies.get("openid") or helper.get("openid") or "").strip()
    access_token = str(dnf_cookies.get("access_token") or helper.get("accessToken") or "").strip()
    acctype = str(dnf_cookies.get("acctype") or "qc").strip() or "qc"
    appid = str(dnf_cookies.get("appid") or K_DNF_QQ_CONNECT_APP_ID).strip() or K_DNF_QQ_CONNECT_APP_ID
    has_legacy_web = bool(pick_gtk_secret(dnf_cookies))

    web_state = "none"
    web_msg = "官网与心悦未登录"
    helper_state = "none"
    helper_msg = "DNF 助手未登录"

    async def _probe_web(client: httpx.AsyncClient) -> tuple[str, str]:
        if openid and access_token:
            params = {
                "callback": f"miloJsonpCb_{random.randint(10000, 99999)}",
                "acctype": acctype,
                "appid": appid,
                "access_token": access_token,
                "openid": openid,
                "_": str(int(time.time() * 1000)),
            }
        elif has_legacy_web:
            params = {
                "callback": f"miloJsonpCb_{random.randint(10000, 99999)}",
                "_": str(int(time.time() * 1000)),
            }
        else:
            return "none", "官网与心悦未登录"

        try:
            url = f"https://ams.game.qq.com/ams/userLoginSvr?{urlencode(params)}"
            res = await direct_fetch(
                client,
                cookie_jar,
                url,
                method="GET",
                headers={"Referer": "https://dnf.qq.com/", "User-Agent": K_DEFAULT_UA},
            )
            parsed = parse_loose_json(res.text_utf8())
            if not isinstance(parsed, dict):
                return "unknown", "官网登录态响应异常，暂无法确认"
            if str(parsed.get("isLogin") or "") == "1":
                return "valid", "官网与心悦登录态有效"
            return "expired", "官网与心悦登录态已过期，请在客户端重新「QQ 一码双登」"
        except Exception:
            return "unknown", "网络异常，暂无法在线校验官网登录态"

    async def _probe_helper(
        client: httpx.AsyncClient,
        cur_account: dict[str, Any],
        *,
        allow_silent_refresh: bool = True,
    ) -> tuple[str, str]:
        cur_helper = cur_account.get("helperAuth") if isinstance(cur_account.get("helperAuth"), dict) else {}
        user_id = str(cur_helper.get("userId") or "").strip()
        token = str(cur_helper.get("token") or "").strip()
        if not user_id or not token:
            return "none", "DNF 助手未登录"
        try:
            raw_uin = str(cur_helper.get("uin") or cur_account.get("uin") or "")
            uin = raw_uin if re.fullmatch(r"\d{5,15}", raw_uin) else re.sub(r"^QC:", "", raw_uin, flags=re.IGNORECASE)
            sub_game_id = str(cur_helper.get("cGameId") or "").strip() or K_CHRONICLE_SUB_GAME_ID
            s_role_id = str(cur_account.get("roleId") or "").strip()
            unique_role_id = str(cur_helper.get("uniqueRoleId") or "").strip() or s_role_id
            helper_openid = str(cur_helper.get("openid") or openid or "").strip()
            helper_access_token = str(cur_helper.get("accessToken") or access_token or "").strip()
            payload: dict[str, str] = {
                "userId": user_id,
                "gameId": K_CHRONICLE_GAME_ID,
                "sPartition": str(cur_account.get("areaId") or "").strip(),
                "sRoleId": s_role_id,
                "game_code": "dnf",
                "token": token,
                "uin": uin,
                "uniqueRoleId": unique_role_id,
                "openid": "",
                "cGameId": sub_game_id,
                "cCurrentGameId": sub_game_id,
                "cSystem": "android",
                "cClientVersionCode": K_CHRONICLE_VERSION_CODE,
                "cClientVersionName": K_CHRONICLE_VERSION_NAME,
                "cRand": str(int(time.time() * 1000)),
                "tghappid": K_CHRONICLE_TGH_APP_ID,
            }
            if helper_openid:
                payload["appOpenid"] = helper_openid
            if helper_access_token:
                payload["accessToken"] = helper_access_token
            sig = sign_chronicle_request("POST", "/yoyo/dnf/getusertasklist", payload)
            body = urlencode({**payload, "sig": sig})
            res = await direct_fetch(
                client,
                cookie_jar,
                "https://dzhu.qq.com/yoyo/dnf/getusertasklist",
                method="POST",
                headers={
                    "Origin": "https://dzhu.qq.com",
                    "Referer": "https://dzhu.qq.com/",
                    "User-Agent": K_CHRONICLE_WEBVIEW_UA,
                    "Clsq-Verify": build_clsq_verify_header(token, uin, user_id),
                    "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                },
                body=body,
            )
            decoded = parse_loose_json(res.text_utf8())
            if not isinstance(decoded, dict):
                return "unknown", "DNF 助手响应异常，暂无法确认"
            code = _as_int(decoded.get("returnCode") if decoded.get("returnCode") is not None else decoded.get("result"))
            msg = str(decoded.get("returnMsg") or decoded.get("msg") or "")
            if code == 0:
                return "valid", "DNF 助手登录态有效"
            if code in (-30003, -30001, 10001, 401) or re.search(r"过期|失效|登录|token", msg, re.IGNORECASE):
                if allow_silent_refresh:
                    ok, refreshed_account, _ = await refresh_helper_token_silently(client, cur_account)
                    if ok:
                        if on_account_updated is not None:
                            on_account_updated(refreshed_account)
                        re_state, re_msg = await _probe_helper(
                            client,
                            refreshed_account,
                            allow_silent_refresh=False,
                        )
                        if re_state == "valid":
                            return "valid", "DNF 助手已无感自动续期并在线"
                        return re_state, re_msg
                return "expired", "DNF 助手登录态已过期（自动续期失败），请重新「QQ 一码双登」"
            return "unknown", f"DNF 助手状态待确认（code={code}）"
        except Exception as exc:
            err_s = str(exc).lower()
            if "timeout" in err_s or "timed out" in err_s:
                return "unknown", "连接 dzhu.qq.com 超时，暂无法验证助手状态"
            return "unknown", "网络异常，暂无法在线校验 DNF 助手登录态"

    async with httpx.AsyncClient(timeout=10.0) as client:
        (web_state, web_msg), (helper_state, helper_msg) = await asyncio.gather(
            _probe_web(client),
            _probe_helper(client, account),
        )

    return {
        "webState": web_state,
        "webValid": web_state == "valid",
        "webMessage": web_msg,
        "helperState": helper_state,
        "helperValid": helper_state == "valid",
        "helperMessage": helper_msg,
        "checkedAt": now_shanghai_iso(),
        "allValid": web_state == "valid" and helper_state == "valid",
        "hasExpired": web_state == "expired" or helper_state == "expired",
    }


async def run_activities_batch(
    *,
    account: dict[str, Any],
    cookies: list[dict[str, Any]],
    activities: list[dict[str, Any]],
    settings: dict[str, Any],
    on_progress: Optional[Callable[[int, int, str, str], None]] = None,
    on_log: Optional[Callable[[dict[str, str]], None]] = None,
    on_step_result: Optional[Callable[[dict[str, Any]], None]] = None,
    on_account_updated: Optional[Callable[[dict[str, Any]], None]] = None,
) -> tuple[dict[str, Any], list[dict[str, Any]], list[dict[str, str]]]:
    """Execute all enabled activities for one account and return (summary, updated_cookies, logs)."""
    run_id = str(uuid.uuid4())
    started_at = now_shanghai_iso()
    cookie_jar = CookieJar(cookies)
    working_account = dict(account)
    helper_refreshed = False
    results: list[dict[str, Any]] = []
    all_rewards: list[str] = []
    logs: list[dict[str, str]] = []
    auth_expired = False
    web_auth_expired = False
    helper_auth_expired = False
    web_ran = False
    helper_ran = False
    auth_expired_activities: list[str] = []

    min_delay = int(settings.get("minDelayMs", 900))
    max_delay = int(settings.get("maxDelayMs", 1600))
    default_retries = int(settings.get("defaultMaxRetries", 2))
    stop_on_auth = settings.get("stopOnAuthExpired", True)

    def emit(level: str, message: str, activity_name: Optional[str] = None, step_name: Optional[str] = None) -> None:
        entry = {
            "level": level,
            "timestamp": now_shanghai_iso(),
            "message": message,
        }
        if activity_name:
            entry["activityName"] = activity_name
        if step_name:
            entry["stepName"] = step_name
        if len(logs) < 600:
            logs.append(entry)
        if on_log is not None:
            on_log(entry)

    enabled_activities = [
        a
        for a in activities
        if isinstance(a, dict)
        and a.get("enabled", True) is not False
        and not is_activity_expired(a)
    ]
    total_steps_planned = sum(
        len([s for s in (a.get("steps") or []) if isinstance(s, dict) and s.get("enabled", True) is not False])
        for a in enabled_activities
    )
    completed_steps = 0
    if on_progress is not None:
        on_progress(0, total_steps_planned, "", "准备开始执行")

    emit(
        "info",
        f"开始执行任务批次：共 {len(enabled_activities)} 个已启用活动（账号：{account.get('uin') or '未知'}）",
    )

    async with httpx.AsyncClient(timeout=20.0) as client:
        for act_idx, act in enumerate(enabled_activities):
            act_id = str(act.get("id") or "")
            act_name = str(act.get("name") or "")
            enabled_steps = [
                s for s in (act.get("steps") or []) if isinstance(s, dict) and s.get("enabled", True) is not False
            ]
            if not enabled_steps:
                continue

            emit("info", f"进入活动【{act_name}】，共 {len(enabled_steps)} 个步骤", activity_name=act_name)

            for idx, step in enumerate(enabled_steps):
                step_name = str(step.get("name") or "")
                step_kind = str(step.get("kind") or "").lower()
                if on_progress is not None:
                    on_progress(completed_steps, total_steps_planned, act_name, step_name)

                max_retries = _as_int(step.get("maxRetries"))
                if max_retries is None:
                    max_retries = default_retries

                final_res: Optional[dict[str, Any]] = None
                for attempt in range(max_retries + 1):
                    if attempt > 0:
                        backoff_s = 1.5 * attempt
                        emit(
                            "warn",
                            f"触发频控/繁忙，{int(backoff_s * 1000)}ms 后进行第 {attempt} 次重试...",
                            activity_name=act_name,
                            step_name=step_name,
                        )
                        await asyncio.sleep(backoff_s)

                    res = await execute_activity_step(
                        account=working_account,
                        activity=act,
                        step=step,
                        client=client,
                        cookie_jar=cookie_jar,
                        on_sub_log=lambda lvl, msg: emit(lvl, msg, activity_name=act_name, step_name=step_name),
                    )
                    if (
                        step_kind in ("chronicle", "helper_act")
                        and res["outcome"] == "auth_expired"
                        and not helper_refreshed
                    ):
                        helper_refreshed = True
                        emit(
                            "info",
                            "检测到 DNF 助手短期 token 失效，正在使用 90 天 QQ 授权无感自动续期...",
                            activity_name=act_name,
                            step_name=step_name,
                        )
                        ok, refreshed_acc, refresh_msg = await refresh_helper_token_silently(
                            client,
                            working_account,
                        )
                        if ok:
                            working_account = refreshed_acc
                            if on_account_updated is not None:
                                on_account_updated(working_account)
                            emit(
                                "success",
                                "DNF 助手无感续期成功，正在自动重试当前编年步骤...",
                                activity_name=act_name,
                                step_name=step_name,
                            )
                            res = await execute_activity_step(
                                account=working_account,
                                activity=act,
                                step=step,
                                client=client,
                                cookie_jar=cookie_jar,
                                on_sub_log=lambda lvl, msg: emit(lvl, msg, activity_name=act_name, step_name=step_name),
                            )
                        else:
                            emit(
                                "warn",
                                f"DNF 助手无感续期未成功：{refresh_msg}",
                                activity_name=act_name,
                                step_name=step_name,
                            )
                    final_res = res
                    if res["outcome"] != "rate_limited" or attempt == max_retries:
                        break

                completed_steps += 1
                if on_progress is not None:
                    on_progress(completed_steps, total_steps_planned, act_name, step_name)

                if final_res is not None:
                    results.append(final_res)
                    all_rewards.extend(final_res.get("rewards") or [])
                    if on_step_result is not None:
                        on_step_result(final_res)
                    emit(
                        _level_from_outcome(final_res["outcome"]),
                        f"[{final_res['outcome']}] {final_res['message']}",
                        activity_name=act_name,
                        step_name=step_name,
                    )
                    step_kind = str(step.get("kind") or "").lower()
                    is_legacy_daoju = act_id == "live-dnf-daoju-judou" or (
                        step_kind == "ams"
                        and str((step.get("ams") or {}).get("sServiceType") or "").lower() == "djc"
                    )
                    if step_kind in ("chronicle", "helper_act"):
                        helper_ran = True
                    elif not is_legacy_daoju:
                        web_ran = True

                    if final_res["outcome"] == "auth_expired":
                        if not is_legacy_daoju:
                            auth_expired = True
                            if step_kind in ("chronicle", "helper_act"):
                                helper_auth_expired = True
                            else:
                                web_auth_expired = True
                            if act_name and act_name not in auth_expired_activities:
                                auth_expired_activities.append(act_name)
                        if stop_on_auth:
                            skipped = len(enabled_steps) - idx - 1
                            completed_steps += max(0, skipped)
                            if on_progress is not None and skipped > 0:
                                on_progress(completed_steps, total_steps_planned, act_name, step_name)
                            emit(
                                "warn",
                                f"活动【{act_name}】需老版道聚城传统 skey 登录态，已跳过（不影响主通道活动）。"
                                if is_legacy_daoju
                                else f"活动【{act_name}】登录态失效，跳过该活动剩余步骤并继续其他独立通道活动。",
                                activity_name=act_name,
                            )
                            break

                is_last = idx == len(enabled_steps) - 1 and act_idx == len(enabled_activities) - 1
                if not is_last:
                    override = _as_int(step.get("delayMs"))
                    if override is not None and override >= 0:
                        delay_ms = override
                    else:
                        low = max(0, min(min_delay, max_delay))
                        high = max(low, max_delay)
                        delay_ms = low if low == high else random.randint(low, high)
                    if delay_ms > 0:
                        await asyncio.sleep(delay_ms / 1000.0)

    finished_at = now_shanghai_iso()
    success_details = [
        {
            "activityName": r["activityName"],
            "stepName": r["stepName"],
            "rewards": list(r.get("rewards") or []),
            "message": r["message"],
        }
        for r in results
        if r["outcome"] == "success"
    ]
    summary = {
        "runId": run_id,
        "startedAt": started_at,
        "finishedAt": finished_at,
        "accountUin": account.get("uin"),
        "totalSteps": len(results),
        "successCount": len(success_details),
        "alreadyClaimedCount": sum(1 for r in results if r["outcome"] == "already_claimed"),
        "notQualifiedCount": sum(1 for r in results if r["outcome"] == "not_qualified"),
        "errorCount": sum(
            1 for r in results if r["outcome"] in ("error", "rate_limited", "auth_expired")
        ),
        "authExpired": auth_expired,
        "webAuthExpired": web_auth_expired,
        "helperAuthExpired": helper_auth_expired,
        "webRan": web_ran,
        "helperRan": helper_ran,
        "authExpiredActivities": auth_expired_activities,
        "rewards": all_rewards,
        "successDetails": success_details,
    }
    emit(
        "warn" if summary["errorCount"] > 0 else "success",
        f"执行完成：成功 {summary['successCount']}，已领 {summary['alreadyClaimedCount']}，"
        f"资格不足 {summary['notQualifiedCount']}，失败 {summary['errorCount']}",
    )
    return summary, cookie_jar.export_cookies(), logs

"""Unit tests for DNF Helper Cloud Engine & FastAPI endpoints."""

from __future__ import annotations

import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from engine import (  # noqa: E402
    CookieJar,
    build_step_request,
    compute_gtk,
    extract_circle_id_from_payload,
    extract_unique_role_id_from_payload,
    normalize_uin,
    parse_dnf_role_result,
    parse_tencent_api_response,
    sign_chronicle_request,
)
from iyuu import format_batch_report, group_reports_by_iyuu_token, parse_iyuu_tokens  # noqa: E402
from storage import (  # noqa: E402
    TZ_SHANGHAI,
    infer_expires_at_from_name,
    is_activity_expired,
    normalize_expires_at,
    validate_activities_payload,
)

try:
    from fastapi.testclient import TestClient  # noqa: E402
    from app import create_app  # noqa: E402

    HAS_FASTAPI = True
except ImportError:
    HAS_FASTAPI = False


class EngineUnitTests(unittest.TestCase):
    def test_compute_gtk(self) -> None:
        self.assertEqual(compute_gtk("test"), 2090756197)
        self.assertGreater(compute_gtk("@abc123456"), 0)

    def test_normalize_uin(self) -> None:
        self.assertEqual(normalize_uin("o0012345678"), "12345678")
        self.assertEqual(normalize_uin("O123456"), "123456")
        self.assertIsNone(normalize_uin("invalid"))

    def test_sign_chronicle_request_deterministic(self) -> None:
        s1 = sign_chronicle_request("POST", "/yoyo/dnf/getusertasklist", {"b": "2", "a": "1"})
        s2 = sign_chronicle_request("post", "/yoyo/dnf/getusertasklist", {"a": "1", "b": "2"})
        self.assertEqual(s1, s2)
        self.assertTrue(len(s1) > 10)

    def test_extract_circle_and_unique_role(self) -> None:
        self.assertEqual(
            extract_circle_id_from_payload(
                {"returnCode": 0, "data": [{"cleId": "4714", "gameId": "10014"}]}
            ),
            "4714",
        )
        self.assertEqual(
            extract_circle_id_from_payload({"data": {"list": [{"cirId": 4716}]}}),
            "4716",
        )
        self.assertIsNone(
            extract_circle_id_from_payload({"data": [{"cleId": "0"}]})
        )
        payload = {
            "data": [
                {"roleId": "11111111", "uniqueRoleId": "1000000001", "isMainRole": 1},
                {"roleId": "22222222", "uniqueRoleId": "1000000002", "isMainRole": 0},
            ]
        }
        self.assertEqual(
            extract_unique_role_id_from_payload(payload, target_role_id="22222222"),
            "1000000002",
        )
        self.assertEqual(extract_unique_role_id_from_payload(payload), "1000000001")

    def test_parse_tencent_api_response(self) -> None:
        raw_ok = 'cb({"flowRet":{"iRet":"0","sMsg":"ok"},"modRet":{"iRet":"0","sMsg":"领取成功","sPackageName":"黑钻7天"}});'
        parsed_ok = parse_tencent_api_response(raw_ok, 200)
        self.assertEqual(parsed_ok.outcome, "success")
        self.assertIn("黑钻7天", parsed_ok.rewards)

        raw_ceiba = '{"ret":0,"data":"{\\"ret\\":0,\\"msg\\":\\"今日已领取过该礼包\\"}"}'
        self.assertEqual(parse_tencent_api_response(raw_ceiba, 200).outcome, "already_claimed")

        raw_gtk = '{"ret":-3,"msg":"no g_tk"}'
        self.assertEqual(parse_tencent_api_response(raw_gtk, 200).outcome, "auth_expired")

        raw_game = '{"ret":-1,"sMsg":"您今日尚未登录游戏，无法领取"}'
        self.assertEqual(parse_tencent_api_response(raw_game, 200).outcome, "not_qualified")

        from engine import parse_loose_json
        jsonp = 'try{miloJsonpCb_12345({"isLogin":1,"nickName":"Hero"});}catch(e){}'
        obj = parse_loose_json(jsonp)
        self.assertIsNotNone(obj)
        self.assertEqual(obj["isLogin"], 1)
        self.assertEqual(obj["nickName"], "Hero")

    def test_parse_dnf_role_result(self) -> None:
        sample = "var cb={retCode:0,msg:'ok',data:'result=0&msg=1|12345678 %E5%89%91%E9%AD%82 0 110|',checkparam:'cp1',md5str:'md1'};"
        res = parse_dnf_role_result(sample, "1")
        self.assertTrue(res["ok"])
        self.assertEqual(len(res["roles"]), 1)
        self.assertEqual(res["roles"][0]["roleId"], "12345678")
        self.assertEqual(res["roles"][0]["roleName"], "剑魂")
        self.assertEqual(res["checkparam"], "cp1")
        self.assertEqual(res["md5str"], "md1")

    def test_cookie_jar_and_build_step(self) -> None:
        jar = CookieJar(
            [
                {"name": "p_skey", "value": "test", "domain": ".qq.com"},
                {"name": "openid", "value": "OID123", "domain": ".dnf.qq.com"},
                {"name": "access_token", "value": "TOK123", "domain": ".dnf.qq.com"},
            ]
        )
        req = build_step_request(
            account={"areaId": "1", "roleId": "100"},
            activity={"id": "a1", "name": "Act", "url": "https://dnf.qq.com/cp/test/"},
            step={
                "id": "s1",
                "name": "Claim",
                "kind": "ide",
                "ide": {"iChartId": "123", "sIdeToken": "abc"},
            },
            cookie_jar=jar,
        )
        self.assertEqual(req["method"], "POST")
        self.assertIn("iChartId=123", req["body"])
        self.assertIn("needGopenid=1", req["body"])
        self.assertIn("g_tk=2090756197", req["body"])

    def test_group_reports_by_iyuu_token(self) -> None:
        self.assertEqual(parse_iyuu_tokens(" TOK_A , TOK_B;TOK_A\nTOK_C "), ["TOK_A", "TOK_B", "TOK_C"])
        groups = group_reports_by_iyuu_token(
            [
                ({"uin": "111", "iyuuToken": "TOK_A"}, {"uin": "111"}),
                ({"uin": "222", "iyuuToken": "TOK_A"}, {"uin": "222"}),
                ({"uin": "333", "iyuuToken": "TOK_B, TOK_C"}, {"uin": "333"}),
                ({"uin": "444", "iyuuToken": ""}, {"uin": "444"}),
            ],
            default_token="TOK_DEFAULT",
        )
        self.assertEqual([r["uin"] for r in groups["TOK_A"]], ["111", "222"])
        self.assertEqual([r["uin"] for r in groups["TOK_B"]], ["333"])
        self.assertEqual([r["uin"] for r in groups["TOK_C"]], ["333"])
        self.assertNotIn("TOK_DEFAULT", groups)
        self.assertEqual(sum(len(v) for v in groups.values()), 4)

    def test_format_batch_report_full_rewards_and_details(self) -> None:
        rewards = [f"奖励{i}" for i in range(1, 16)]
        title, desp = format_batch_report(
            {
                "trigger": "manual",
                "finishedAt": "2026-12-16T20:10:00+08:00",
                "accounts": [
                    {
                        "uin": "100000001",
                        "label": "QQ 100000001",
                        "areaName": "山东三区",
                        "roleName": "剑魂",
                        "successCount": 2,
                        "alreadyClaimedCount": 25,
                        "notQualifiedCount": 14,
                        "errorCount": 1,
                        "authExpired": True,
                        "authExpiredActivities": ["DNF 道聚城每日聚豆签到 (长期)"],
                        "rewards": rewards,
                        "successDetails": [
                            {
                                "activityName": "心悦游戏特权专区 (长期)",
                                "stepName": "心悦特权每日礼包/成就点",
                                "rewards": [],
                                "message": "请求成功",
                            }
                        ],
                    }
                ],
            }
        )
        self.assertIn("获15项奖励", title)
        self.assertNotIn("登录态失效", title)
        self.assertIn("奖励15", desp)
        self.assertIn("心悦游戏特权专区 (长期) · 心悦特权每日礼包/成就点", desp)
        self.assertIn("DNF 道聚城每日聚豆签到 (长期)", desp)

    def test_activity_expiry_parsing_and_legacy_inference(self) -> None:
        from datetime import datetime

        self.assertEqual(normalize_expires_at("2026.12.7", strict=True), "2026-12-07")
        self.assertEqual(normalize_expires_at("2026-12-27 06:00", strict=True), "2026-12-27T06:00:00+08:00")
        with self.assertRaises(ValueError):
            normalize_expires_at("2026-02-30", strict=True)
        with self.assertRaises(ValueError):
            validate_activities_payload([{"id": "bad", "name": "Bad", "expiresAt": "not-a-date", "steps": []}])

        self.assertFalse(
            is_activity_expired(
                {"expiresAt": "2026-12-27"},
                now=datetime(2026, 12, 27, 23, 59, 59, tzinfo=TZ_SHANGHAI),
            )
        )
        self.assertTrue(
            is_activity_expired(
                {"expiresAt": "2026-12-27"},
                now=datetime(2026, 12, 28, 0, 0, 0, tzinfo=TZ_SHANGHAI),
            )
        )
        self.assertFalse(is_activity_expired({"id": "perm"}, now=datetime(2030, 1, 1, tzinfo=TZ_SHANGHAI)))
        self.assertEqual(
            infer_expires_at_from_name("WeGame 嘉年华 (12.23止)", reference_iso="2026-12-16T00:00:00Z"),
            "2026-12-23",
        )
        self.assertEqual(
            infer_expires_at_from_name("跨年活动 (1.05止)", reference_iso="2026-12-20T00:00:00+08:00"),
            "2027-01-05",
        )
        self.assertIsNone(infer_expires_at_from_name("心悦游戏特权专区 (长期)"))


@unittest.skipUnless(HAS_FASTAPI, "fastapi not installed in host python")
class ApiEndpointTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.prev_key = os.environ.get("DNF_API_KEY")
        self.prev_skip_probe = os.environ.get("DNF_SKIP_AUTH_PROBE")
        os.environ["DNF_API_KEY"] = "test_api_key_123456"
        os.environ["DNF_SKIP_AUTH_PROBE"] = "1"
        self.app = create_app(data_dir=self._tmp.name)

    def tearDown(self) -> None:
        if self.prev_key is None:
            os.environ.pop("DNF_API_KEY", None)
        else:
            os.environ["DNF_API_KEY"] = self.prev_key
        if self.prev_skip_probe is None:
            os.environ.pop("DNF_SKIP_AUTH_PROBE", None)
        else:
            os.environ["DNF_SKIP_AUTH_PROBE"] = self.prev_skip_probe
        self._tmp.cleanup()

    def test_cloud_api_flow(self) -> None:
        headers = {"X-API-Key": "test_api_key_123456"}
        with TestClient(self.app) as client:
            r_health = client.get("/api/health")
            self.assertEqual(r_health.status_code, 200)
            self.assertTrue(r_health.json()["ok"])

            r_act = client.get("/api/activities")
            self.assertEqual(r_act.status_code, 200)
            self.assertGreaterEqual(len(r_act.json()["activities"]), 1)

            r_unauth = client.get("/api/status")
            self.assertEqual(r_unauth.status_code, 401)

            r_sync = client.post(
                "/api/hosting/sync",
                headers=headers,
                json={
                    "account": {
                        "uin": "123456789",
                        "nickname": "Tester",
                        "areaId": "1",
                        "areaName": "广东一区",
                        "roleId": "8888",
                        "roleName": "红眼",
                        "helperAuth": {"userId": "u1", "token": "secret_token"},
                    },
                    "iyuuToken": "IYUU_FAKE_UNIT_TEST_TOKEN_123456",
                    "cookies": [
                        {"name": "p_skey", "value": "secret_skey", "domain": ".qq.com"}
                    ],
                },
            )
            self.assertEqual(r_sync.status_code, 200)
            self.assertEqual(r_sync.json()["uin"], "123456789")

            r_accounts = client.get("/api/accounts", headers=headers)
            self.assertEqual(r_accounts.status_code, 200)
            acc = r_accounts.json()["accounts"][0]
            self.assertNotIn("cookies", acc)
            self.assertNotIn("iyuuToken", acc)
            self.assertTrue(acc["hasHelperAuth"])
            self.assertTrue(acc["hasIyuuToken"])
            self.assertIn("...", acc["iyuuTokenMasked"])
            self.assertIsInstance(acc.get("authStatus"), dict)
            self.assertTrue(acc["authStatus"]["allValid"])

            r_patch_prio = client.patch(
                "/api/accounts/123456789",
                headers=headers,
                json={
                    "exchangePriorities": {
                        "live-dnf-sword-campaign": [
                            {"key": "amp_10", "enabled": True},
                            {"key": "qb_50", "enabled": False},
                        ]
                    }
                },
            )
            self.assertEqual(r_patch_prio.status_code, 200)
            patched_prio = r_patch_prio.json()["account"]["exchangePriorities"]["live-dnf-sword-campaign"]
            self.assertEqual(patched_prio[0], {"key": "amp_10", "enabled": True})
            self.assertEqual(patched_prio[1], {"key": "qb_50", "enabled": False})

            r_status = client.get("/api/status", headers=headers)
            self.assertEqual(r_status.status_code, 200)
            self.assertEqual(r_status.json()["pushEnabledHostedCount"], 1)

            r_set = client.put(
                "/api/settings",
                headers=headers,
                json={"scheduleEnabled": True, "scheduleTimes": ["12:00", "20:30"]},
            )
            self.assertEqual(r_set.status_code, 200)
            self.assertEqual(r_set.json()["scheduleTimes"], ["12:00", "20:30"])

            r_put_act = client.put(
                "/api/activities",
                headers=headers,
                json=[{"id": "custom-1", "name": "Custom", "steps": []}],
            )
            self.assertEqual(r_put_act.status_code, 200)
            self.assertEqual(len(client.get("/api/activities").json()["activities"]), 1)

            r_reset = client.post("/api/activities/reset", headers=headers)
            self.assertEqual(r_reset.status_code, 200)
            self.assertGreater(len(client.get("/api/activities").json()["activities"]), 1)

    def test_cloud_api_auto_purges_expired_activities(self) -> None:
        from datetime import datetime
        from storage import CloudStorage

        headers = {"X-API-Key": "test_api_key_123456"}
        current = [datetime(2026, 12, 26, 12, 0, 0, tzinfo=TZ_SHANGHAI)]
        self.app.state.runtime.storage = CloudStorage(
            data_dir=self._tmp.name,
            now_fn=lambda: current[0],
        )

        with TestClient(self.app) as client:
            # Default init on 2026-12-26 includes new activities and fixed celebration end date
            act_ids = {a["id"] for a in client.get("/api/activities").json()["activities"]}
            self.assertNotIn("live-dnf-a20261102wegame", act_ids)
            self.assertIn("live-dnf-celebration-2026", act_ids)
            self.assertIn("live-dnf-sword-campaign", act_ids)
            self.assertIn("live-dnf-a20261218dxl", act_ids)
            self.assertIn("live-dnf-a20261126covers", act_ids)
            self.assertIn("live-dnf-helper-chronicle", act_ids)

            # Invalid expiresAt is rejected
            r_bad = client.put(
                "/api/activities",
                headers=headers,
                json=[{"id": "bad", "name": "Bad", "expiresAt": "2026-99-99", "steps": []}],
            )
            self.assertEqual(r_bad.status_code, 400)

            # Mixed upload drops expired items and keeps active ones
            r_mix = client.put(
                "/api/activities",
                headers=headers,
                json=[
                    {"id": "expired-1", "name": "已过期", "expiresAt": "2026-12-25", "steps": []},
                    {"id": "soon-1", "name": "27日截止", "expiresAt": "2026-12-27", "steps": []},
                    {"id": "perm-1", "name": "长期活动", "steps": []},
                ],
            )
            self.assertEqual(r_mix.status_code, 200)
            self.assertEqual(r_mix.json()["removedExpiredCount"], 1)
            v_before = r_mix.json()["version"]
            self.assertEqual([a["id"] for a in r_mix.json()["activities"]], ["soon-1", "perm-1"])

            # Advancing past 2026-12-27 automatically purges soon-1 on next read and bumps version
            current[0] = datetime(2026, 12, 28, 0, 0, 1, tzinfo=TZ_SHANGHAI)
            r_after = client.get("/api/activities")
            self.assertEqual(r_after.status_code, 200)
            self.assertEqual([a["id"] for a in r_after.json()["activities"]], ["perm-1"])
            self.assertGreater(r_after.json()["version"], v_before)

            # Next run times only contain user daily_claim jobs (not internal purge job)
            status_data = client.get("/api/status", headers=headers).json()
            self.assertEqual(len(status_data["nextRunTimes"]), 1)
            self.assertTrue(status_data["nextRunTimes"][0].endswith("12:00:00"))


class CloudHelperSilentRefreshTests(unittest.IsolatedAsyncioTestCase):
    async def test_probe_account_auth_silently_refreshes_expired_helper_token(self) -> None:
        from unittest.mock import patch

        from engine import HttpResponseData, probe_account_auth

        calls: list[str] = []

        async def fake_fetch(client, cookie_jar, url, *, method="GET", headers=None, body=None, follow_redirects=True):
            calls.append(url)
            if "ams.game.qq.com/ams/userLoginSvr" in url:
                return HttpResponseData(
                    status_code=200,
                    content=b'try{miloJsonpCb_12345({"isLogin":"1","nickName":"Tester"});}catch(e){}',
                    headers={},
                )
            if "api.dnfhelper.qq.com/user/login" in url:
                return HttpResponseData(
                    status_code=200,
                    content=b'{"returnCode":0,"data":{"userId":"100000002","token":"fresh-token","uin":"100000001"}}',
                    headers={},
                )
            if "dzhu.qq.com/yoyo/dnf/getusertasklist" in url:
                if "token=fresh-token" in (body or ""):
                    return HttpResponseData(status_code=200, content=b'{"returnCode":0,"data":{}}', headers={})
                return HttpResponseData(status_code=200, content=b'{"returnCode":-30003,"returnMsg":"token\xe5\xb7\xb2\xe8\xbf\x87\xe6\x9c\x9f"}', headers={})
            raise AssertionError(f"Unexpected URL: {url}")

        updated_holder: list[dict] = []
        with patch("engine.direct_fetch", side_effect=fake_fetch):
            status = await probe_account_auth(
                {
                    "uin": "100000001",
                    "areaId": "16",
                    "roleId": "999999",
                    "helperAuth": {
                        "userId": "100000002",
                        "token": "stale-token",
                        "openid": "openid-90d",
                        "accessToken": "access-90d",
                    },
                },
                [{"name": "openid", "value": "openid-90d", "domain": ".qq.com"}, {"name": "access_token", "value": "access-90d", "domain": ".qq.com"}],
                on_account_updated=updated_holder.append,
            )

        self.assertTrue(status["allValid"])
        self.assertEqual(status["helperState"], "valid")
        self.assertEqual(len(updated_holder), 1)
        self.assertEqual(updated_holder[0]["helperAuth"]["token"], "fresh-token")
        self.assertTrue(any("api.dnfhelper.qq.com/user/login" in u for u in calls))

    async def test_helper_act_automation_truncated_priority_exchange(self) -> None:
        import json
        from urllib.parse import parse_qs
        from unittest.mock import patch

        from engine import HttpResponseData, run_helper_act_automation

        state = {"stone": 14600, "remain": 1, "used": 14, "share": 0, "equip": 0, "contract": 0}
        exchanged: list[str] = []

        async def fake_fetch(client, cookie_jar, url, *, method="GET", headers=None, body=None, follow_redirects=True):
            params = {k: v[-1] for k, v in parse_qs(body or "").items()}
            if "r=treasure/getInfo" in url:
                payload = {
                    "result": 0,
                    "returnCode": 0,
                    "data": {
                        "stone": state["stone"],
                        "remainTimes": state["remain"],
                        "usedTimes": state["used"],
                        "taskList": [
                            {"id": "treasure_times_share", "type": "share", "title": "分享活动", "status": state["share"]},
                        ],
                        "cumRewardList": [
                            {"id": "cum15", "status": 1 if state["used"] >= 15 else 0, "rewardList": [{"name": "调整箱", "num": 1}]},
                        ],
                        "exchangeList": [
                            {
                                "id": "ex_qb50",
                                "point": 30000,
                                "totalLimit": 100,
                                "totalLimitReached": True,
                                "userLimit": 1,
                                "userPickedCount": 0,
                                "userLimitReached": False,
                                "canRedeem": False,
                                "rewardList": [{"name": "50Q币", "num": 1}],
                            },
                            {
                                "id": "ex_equip",
                                "point": 10000,
                                "totalLimit": 0,
                                "totalLimitReached": False,
                                "userLimit": 2,
                                "userPickedCount": state["equip"],
                                "userLimitReached": state["equip"] >= 2,
                                "canRedeem": state["stone"] >= 10000 and state["equip"] < 2,
                                "rewardList": [{"name": "装备提升礼盒", "num": 1}],
                            },
                            {
                                "id": "ex_contract",
                                "point": 5000,
                                "totalLimit": 0,
                                "totalLimitReached": False,
                                "userLimit": 5,
                                "userPickedCount": state["contract"],
                                "userLimitReached": state["contract"] >= 5,
                                "canRedeem": state["stone"] >= 5000 and state["contract"] < 5,
                                "rewardList": [{"name": "王者契约礼包(1天)", "num": 1}],
                            },
                        ],
                    },
                }
            elif "r=treasure/taskComplete" in url:
                state["share"] = 1
                payload = {"result": 0, "returnCode": 0, "data": {}}
            elif "r=treasure/pickUpTaskReward" in url:
                state["share"] = 2
                state["remain"] += 1
                payload = {"result": 0, "returnCode": 0, "data": {"rewardList": [{"name": "鉴宝帖", "num": 1}]}}
            elif "r=treasure/lottery" in url:
                state["remain"] -= 1
                state["used"] += 1
                state["stone"] += 200
                payload = {"result": 0, "returnCode": 0, "data": {"stone": state["stone"], "remainTimes": state["remain"], "addStone": 200}}
            elif "r=treasure/pickUpCumReward" in url:
                state["used"] = 0
                payload = {"result": 0, "returnCode": 0, "data": {"pickupCount": 1}}
            elif "r=treasure/exchange" in url:
                rid = params.get("rewardId", "")
                exchanged.append(rid)
                if rid == "ex_equip":
                    state["stone"] -= 10000
                    state["equip"] += 1
                elif rid == "ex_contract":
                    state["stone"] -= 5000
                    state["contract"] += 1
                payload = {"result": 0, "returnCode": 0, "data": {"rewardList": []}}
            else:
                payload = {"result": 0, "returnCode": 0, "data": {}}
            return HttpResponseData(status_code=200, content=json.dumps(payload).encode("utf-8"), headers={})

        config = {
            "activityId": "1064",
            "routePrefix": "treasure",
            "truncateExchange": True,
            "exchangeCatalog": [
                {"key": "qb_50", "label": "50Q币×1", "matchKeyword": "50Q币", "cost": 30000},
                {"key": "equip_boost", "label": "装备提升礼盒×1", "matchKeyword": "装备提升礼盒", "cost": 10000},
                {"key": "contract_1d", "label": "王者契约礼包(1天)×1", "matchKeyword": "王者契约", "cost": 5000},
            ],
        }
        account = {
            "uin": "100000001",
            "areaId": "59",
            "roleId": "5661064",
            "helperAuth": {"userId": "372928448", "token": "tok"},
        }
        with patch("engine.direct_fetch", side_effect=fake_fetch):
            res = await run_helper_act_automation(
                account=account,
                activity_id="live-dnf-sword-campaign",
                activity_name="登仙录·鉴宝",
                step_id="s1",
                step_name="全自动",
                config=config,
                client=None,  # type: ignore[arg-type]
                cookie_jar=CookieJar(),
            )

        self.assertEqual(res["outcome"], "success")
        # 14600 + 2*200 = 15000 -> buys 1/2 equip_boost (5000 left) -> truncates and does NOT buy contract_1d!
        self.assertEqual(exchanged, ["ex_equip"])
        self.assertEqual(state["stone"], 5000)
        self.assertIn("调整箱×1", res["rewards"])
        self.assertIn("装备提升礼盒×1", res["rewards"])


if __name__ == "__main__":
    unittest.main()

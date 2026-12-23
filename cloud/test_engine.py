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


class CloudChronicleContentTests(unittest.IsolatedAsyncioTestCase):
    async def test_content_browse_043_uses_official_feed_and_server_confirmation(self) -> None:
        import json
        from unittest.mock import AsyncMock, patch
        from urllib.parse import parse_qs, urlparse

        from engine import HttpResponseData, run_chronicle_automation

        for fail_feed, confirm_task in ((False, True), (True, False), (False, False)):
            with self.subTest(fail_feed=fail_feed, confirm_task=confirm_task):
                calls = []
                reading_reported = False
                action_reported = False
                article_id = "1234567890123"

                async def fake_fetch(client, cookie_jar, url, *, method="GET", headers=None, body=None, **kwargs):
                    nonlocal reading_reported, action_reported
                    path = urlparse(url).path
                    fields = {k: v[0] for k, v in parse_qs(body or "", keep_blank_values=True).items()}
                    calls.append(path)
                    if not path.startswith("/yoyo/"):
                        self.assertEqual(fields["cDeviceId"], "44605d3448f36410c846f05d16785d01")
                        self.assertEqual(fields["cChannelId"], "2")
                    if path == "/yoyo/dnf/getusertasklist":
                        status = 2 if confirm_task and reading_reported and action_reported else 0
                        response = {"returnCode": 0, "data": {"taskList": [
                            {"mActionId": "043", "name": "浏览1篇内容", "mStatus": status, "mExp": 4},
                        ]}}
                    elif path == "/game/setting":
                        self.assertEqual(fields["apiVersion"], "5")
                        response = {"returnCode": 0, "data": {"games": [{
                            "id": 1006, "menu": True,
                            "menuInfo": json.dumps([{"type": 10002, "buttonId": 27, "btnGameId": 10014}]),
                        }]}}
                    elif path == "/game/newsconfig":
                        self.assertEqual(fields["gameId"], "1006")
                        self.assertEqual(fields["buttonId"], "27")
                        response = {"returnCode": 0, "data": {"channels": [{
                            "gameId": 10014, "channelId": 200, "subChannels": [
                                {"channelId": 201, "type": "video"},
                                {"channelId": 202, "type": "text", "protocolType": 2,
                                 "contentSourceGameId": 10014, "isRecommendReport": 1},
                            ],
                        }]}}
                    elif path == "/game/listinfov2":
                        self.assertEqual(fields["gameId"], "10014")
                        self.assertEqual(fields["type"], "202")
                        self.assertEqual(fields["protocolType"], "2")
                        self.assertEqual(fields["fromIds"], "")
                        self.assertEqual(fields["contentSourceGameId"], "10014")
                        response = {"returnCode": -20011} if fail_feed else {
                            "returnCode": 0, "data": {"list": [
                                {"iInfoId": "1", "sTitle": "视频", "sIsVideo": 1},
                                {"iInfoId": article_id, "sTitle": "模拟资讯", "algoType": "test-algo"},
                            ]},
                        }
                    elif path == "/report/reportexposure":
                        self.assertEqual(fields["infoIds"], article_id)
                        self.assertEqual(fields["channelId"], "202")
                        self.assertIn(fields["mode"], ("info_click", "info_view"))
                        self.assertEqual(fields["position"], "1" if fields["mode"] == "info_click" else "")
                        response = {"returnCode": 0}
                    elif path == "/game/detailinfov2":
                        self.assertEqual(fields["iInfoId"], article_id)
                        self.assertEqual(fields["gameId"], "10014")
                        self.assertEqual(fields["pos"], "2")
                        self.assertEqual(fields["pos2"], "1")
                        self.assertEqual(fields["apiVersion"], "1")
                        self.assertEqual(fields["algoType"], "test-algo")
                        self.assertEqual(fields["type"], "202")
                        response = {"returnCode": 0, "data": {"sContent": "<p>模拟资讯</p>"}}
                    elif path == "/game/inforeportapp":
                        self.assertEqual(fields["iInfoIds"], article_id)
                        action = json.loads(fields["infoAction"])
                        self.assertEqual(action["user_action"], 3)
                        self.assertEqual(action["sub_source"], 202)
                        self.assertGreaterEqual(action["time_long"], 0)
                        self.assertEqual(action["hasscrolled"], 0)
                        reading_reported = True
                        response = {"returnCode": 0}
                    elif path == "/yoyo/dnf/actionreport":
                        self.assertEqual(fields["actionId"], "043")
                        self.assertTrue(reading_reported)
                        action_reported = True
                        response = {"returnCode": 0}
                    elif path == "/yoyo/dnf/doactionincrexp":
                        self.assertEqual(fields["actionId"], "043")
                        self.assertTrue(confirm_task and reading_reported and action_reported)
                        response = {"result": 0}
                    else:
                        raise AssertionError(f"Unexpected request: {path}")
                    return HttpResponseData(status_code=200, content=json.dumps(response).encode(), headers={})

                with patch("engine.direct_fetch", side_effect=fake_fetch), patch("engine.asyncio.sleep", new_callable=AsyncMock):
                    result = await run_chronicle_automation(
                        account={"uin": "12345678", "areaId": "1", "roleId": "mock-role",
                                 "helperAuth": {"userId": "mock-helper", "token": "mock-token",
                                                "uniqueRoleId": "mock-unique-role"}},
                        activity_id="chronicle", activity_name="编年有礼",
                        step_id="test", step_name="浏览内容",
                        config={"reportBehaviors": True, "claimTasks": True,
                                "claimSign": False, "claimLevelRewards": False},
                        client=None, cookie_jar=CookieJar([]),
                    )
                if confirm_task:
                    self.assertEqual(result["outcome"], "success", result["message"])
                    self.assertIn("浏览1篇内容", result["rewards"][0])
                    self.assertEqual(calls, [
                        "/yoyo/dnf/getusertasklist", "/game/setting", "/game/newsconfig",
                        "/game/listinfov2", "/report/reportexposure", "/game/detailinfov2",
                        "/report/reportexposure", "/game/inforeportapp", "/yoyo/dnf/actionreport",
                        "/yoyo/dnf/getusertasklist", "/yoyo/dnf/doactionincrexp",
                    ])
                else:
                    self.assertEqual(result["outcome"], "not_qualified", result["message"])
                    self.assertIn("浏览内容任务尚未完成", result["message"])
                    self.assertNotIn("/yoyo/dnf/doactionincrexp", calls)
                    self.assertEqual(action_reported, not fail_feed)


if __name__ == "__main__":
    unittest.main()

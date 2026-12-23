import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dnf_helper/data/services/activity_runner.dart';
import 'package:dnf_helper/data/services/ams_engine.dart';
import 'package:dnf_helper/data/services/auth_service.dart';
import 'package:dnf_helper/data/services/chronicle_engine.dart';
import 'package:dnf_helper/data/services/cloud_sync_service.dart';
import 'package:dnf_helper/data/services/config_store.dart';
import 'package:dnf_helper/data/services/cookie_jar_store.dart';
import 'package:dnf_helper/data/services/direct_http_client.dart';
import 'package:dnf_helper/data/services/gtk_utils.dart';
import 'package:dnf_helper/data/services/request_analyzer.dart';
import 'package:dnf_helper/data/services/response_parser.dart';
import 'package:dnf_helper/data/services/server_role_service.dart';
import 'package:dnf_helper/domain/models/account_models.dart';
import 'package:dnf_helper/domain/models/activity_models.dart';
import 'package:dnf_helper/domain/models/run_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('gtk_utils', () {
    test('computeGtk matches standard Tencent Times33 hash', () {
      expect(computeGtk('@abc123456'), isPositive);
      // Known reference value for skey "test"
      expect(computeGtk('test'), 2090756197);
    });

    test('normalizeUin strips leading o and zeroes', () {
      expect(normalizeUin('o0012345678'), '12345678');
      expect(normalizeUin('O123456'), '123456');
      expect(normalizeUin('invalid'), isNull);
    });

    test('pickGtkSecret prioritizes p_skey > skey > rv2', () {
      expect(pickGtkSecret({'skey': 's1', 'p_skey': 'p1'}), 'p1');
      expect(pickGtkSecret({'skey': 's1', 'rv2': 'r1'}), 's1');
      expect(pickGtkSecret({'rv2': 'r1'}), 'r1');
      expect(pickGtkSecret({}), isNull);
    });

    test('interpolateTemplate replaces placeholders safely', () {
      expect(
        interpolateTemplate('area={{area}}&role={{ roleId }}', {
          'area': '101',
          'roleId': '9988',
        }),
        'area=101&role=9988',
      );
    });
  });

  group('response_parser', () {
    test('parses JSONP success with package reward', () {
      const raw =
          'cb({"flowRet":{"iRet":"0","sMsg":"ok"},"modRet":{"iRet":"0","sMsg":"领取成功","sPackageName":"黑钻7天"}});';
      final res = parseTencentApiResponse(raw, 200);
      expect(res.outcome, StepOutcome.success);
      expect(res.rewards, contains('黑钻7天'));
    });

    test('parses Ceiba nested JSON string payload', () {
      const raw = '{"ret":0,"data":"{\\"ret\\":0,\\"msg\\":\\"今日已领取过该礼包\\"}"}';
      final res = parseTencentApiResponse(raw, 200);
      expect(res.outcome, StepOutcome.alreadyClaimed);
    });

    test('detects no g_tk as authExpired', () {
      const raw = '{"ret":-3,"msg":"no g_tk"}';
      final res = parseTencentApiResponse(raw, 200);
      expect(res.outcome, StepOutcome.authExpired);
    });

    test('does not misclassify in-game login requirement as authExpired', () {
      const raw = '{"ret":-1,"sMsg":"您今日尚未登录游戏，无法领取"}';
      final res = parseTencentApiResponse(raw, 200);
      expect(res.outcome, StepOutcome.notQualified);
    });
  });

  group('chronicle_engine', () {
    test('signChronicleRequest produces deterministic Base64 HMAC-SHA1', () {
      final sig1 = signChronicleRequest('POST', '/yoyo/dnf/getusertasklist', {
        'b': '2',
        'a': '1',
      });
      final sig2 = signChronicleRequest('post', '/yoyo/dnf/getusertasklist', {
        'a': '1',
        'b': '2',
      });
      expect(sig1, equals(sig2));
      expect(sig1.isNotEmpty, isTrue);
    });

    test('extractUniqueRoleIdFromPayload matches targetRoleId or main role', () {
      final payload = {
        'data': [
          {'roleId': '11111111', 'uniqueRoleId': '1000000001', 'isMainRole': 1},
          {'roleId': '22222222', 'uniqueRoleId': '1000000002', 'isMainRole': 0},
        ],
      };
      expect(
        extractUniqueRoleIdFromPayload(payload, targetRoleId: '22222222'),
        '1000000002',
      );
      expect(extractUniqueRoleIdFromPayload(payload), '1000000001');
    });

    test('extractCircleIdFromPayload handles top-level array and nested list', () {
      expect(
        extractCircleIdFromPayload({
          'returnCode': 0,
          'data': [
            {'cleId': '4714', 'gameId': '10014', 'name': '互助问答'},
          ],
        }),
        '4714',
      );
      expect(
        extractCircleIdFromPayload({
          'data': {
            'list': [
              {'cirId': 4716},
            ],
          },
        }),
        '4716',
      );
      expect(
        extractCircleIdFromPayload({
          'data': [
            {'cleId': '0'},
          ],
        }),
        isNull,
      );
    });

    test('runChronicleAutomation sends official discover and circle detail calls for 045', () async {
      final calls = <({String url, Map<String, String> params})>[];
      var taskQueryCount = 0;

      Future<HttpResponseData> mockFetcher(
        String url, {
        required String method,
        required Map<String, String> headers,
        String? body,
        bool followRedirects = true,
      }) async {
        final params = body != null ? Uri.splitQueryString(body) : <String, String>{};
        calls.add((url: url, params: params));

        Map<String, dynamic> resp;
        if (url.endsWith('/dnf/getusertasklist')) {
          taskQueryCount++;
          resp = {
            'returnCode': 0,
            'data': {
              'taskList': [
                {
                  'mActionId': '045',
                  'name': '进入圈子详细页',
                  'mStatus': taskQueryCount == 1 ? 0 : 2,
                  'mExp': 5,
                },
              ],
            },
          };
        } else if (url.endsWith('/circle/getrecocirclelist')) {
          resp = {
            'returnCode': 0,
            'data': [
              {'cleId': '4714', 'gameId': '10014', 'name': '互助问答'},
            ],
          };
        } else {
          resp = {'returnCode': 0, 'result': 0, 'returnMsg': ''};
        }
        return HttpResponseData(
          statusCode: 200,
          headers: const {},
          bytes: Uint8List.fromList(utf8.encode(jsonEncode(resp))),
        );
      }

      final result = await runChronicleAutomation(
        account: const AccountProfile(
          uin: '123456',
          areaId: '59',
          roleId: '16017032',
          helperAuth: DnfHelperCredentials(
            userId: '372928448',
            token: 'tok',
            uin: '123456',
            uniqueRoleId: '1000000001',
          ),
        ),
        activityId: 'chronicle',
        activityName: '编年有礼 4.0',
        stepId: 's1',
        stepName: '全自动',
        config: const ChronicleStepConfig(
          reportBehaviors: true,
          claimTasks: true,
          claimSign: false,
          claimLevelRewards: false,
        ),
        fetcher: mockFetcher,
        sleep: (_) async {},
      );

      expect(result.outcome, StepOutcome.success);
      final recoCall = calls.firstWhere((c) => c.url.endsWith('/circle/getrecocirclelist'));
      expect(recoCall.params['gameId'], '10014');
      expect(recoCall.params['cCurrentGameId'], '10014');
      expect(recoCall.params['dstType'], '1');

      final detailCall = calls.firstWhere((c) => c.url.endsWith('/circle/detail'));
      expect(detailCall.params['gameId'], '10014');
      expect(detailCall.params['cleId'], '4714');

      final feedCall = calls.firstWhere((c) => c.url.endsWith('/circle/momentlist'));
      expect(feedCall.params['gameId'], '10014');
      expect(feedCall.params['cleId'], '4714');

      expect(calls.any((c) => c.url.endsWith('/moment/hottopiclist')), isTrue);
      expect(calls.any((c) => c.url.endsWith('/circle/bevisit')), isFalse);
      expect(calls.any((c) => c.url.endsWith('/dnf/actionreport')), isTrue);
      expect(calls.any((c) => c.url.endsWith('/dnf/doactionincrexp')), isTrue);
    });
  });

  group('server_role_service', () {
    test('parseDnfServerSelectJs parses unquoted JS server tree', () {
      const sample = '''
      DNFServerSelect.STD_DATA = [
        {t:"广东",v:"1",opt_data_array:[
          {t:"广东1区",v:"1",status:"1",display:"1"},
          {t:"隐藏服",v:"99",status:"1",display:"0"}
        ]}
      ];
      ''';
      final groups = parseDnfServerSelectJs(sample);
      expect(groups.length, 1);
      expect(groups.first.name, '广东');
      expect(groups.first.servers.length, 1);
      expect(groups.first.servers.first.name, '广东1区');
    });

    test('parseDnfRoleResult parses Tencent ACI JS object literal', () {
      const sample =
          "var cb={retCode:0,msg:'ok',data:'result=0&msg=1|12345678 %E5%89%91%E9%AD%82 0 110|',checkparam:'cp1',md5str:'md1'};";
      final res = parseDnfRoleResult(sample, '1');
      expect(res.ok, isTrue);
      expect(res.roles.length, 1);
      expect(res.roles.first.roleId, '12345678');
      expect(res.roles.first.roleName, '剑魂');
      expect(res.roles.first.roleLevel, '110');
      expect(res.checkparam, 'cp1');
      expect(res.md5str, 'md1');
    });
  });

  group('auth_service & request_analyzer & ams_engine', () {
    test('computeOpenSdkSign and parseAuthRedirectFragment work correctly', () {
      final url = buildDnfHelperOAuthUrl(1700000000000);
      expect(url, contains('client_id=$kDnfHelperAppId'));
      expect(url, contains('time=1700000000'));
      expect(url, contains('style=qr'));
      expect(url, contains('sign=${computeOpenSdkSign('1700000000')}'));

      final frag = parseAuthRedirectFragment(
        'auth://tauth.qq.com/#access_token=TOK123&expires_in=7776000&pay_token=PAY1&openid=OID1',
      );
      expect(frag, isNotNull);
      expect(frag!.accessToken, 'TOK123');
      expect(frag.openid, 'OID1');
    });

    test('analyzeNetworkRequest detects IDE and Ceiba requests', () {
      final ide = analyzeNetworkRequest(
        url: 'https://x6m5.ams.game.qq.com/ide/',
        method: 'POST',
        headers: {'Referer': 'https://dnf.qq.com/cp/test/'},
        postData: 'iChartId=643238&iSubChartId=643238&sIdeToken=7MS7bL',
      );
      expect(ide, isNotNull);
      expect(ide!.kind, StepKind.ide);
      expect(ide.stepDraft.ide?.iChartId, '643238');

      final ceiba = analyzeNetworkRequest(
        url: 'https://agw.xinyue.qq.com/amp2.WPESrv/WPEIndex?actId=15488&flowId=130233',
        method: 'POST',
        headers: {'Referer': 'https://act.xinyue.qq.com/'},
        postData: '{"biz_id":"tgclub","act_id":"15488","flow_id":"130233"}',
      );
      expect(ceiba, isNotNull);
      expect(ceiba!.kind, StepKind.ceiba);
      expect(ceiba.stepDraft.ceiba?.flowId, '130233');
    });

    test('buildStepRequest injects g_tk and QQ Connect params for IDE', () {
      final jar = CookieJarStore();
      jar.setCookie(
        const StoredCookie(
          name: 'p_skey',
          value: 'test',
          domain: '.qq.com',
        ),
      );
      jar.setCookie(
        const StoredCookie(
          name: 'openid',
          value: 'OID123',
          domain: '.dnf.qq.com',
        ),
      );
      jar.setCookie(
        const StoredCookie(
          name: 'access_token',
          value: 'TOK123',
          domain: '.dnf.qq.com',
        ),
      );
      final req = buildStepRequest(
        account: const AccountProfile(areaId: '1', roleId: '100'),
        activity: ActivityConfig(
          id: 'a1',
          name: 'Act',
          url: 'https://dnf.qq.com/cp/test/',
          createdAt: '2026-01-01',
          updatedAt: '2026-01-01',
          steps: const [],
        ),
        step: const ActivityStep(
          id: 's1',
          name: 'Claim',
          kind: StepKind.ide,
          ide: IdeStepConfig(iChartId: '123', sIdeToken: 'abc'),
        ),
        cookieResolver: CookieJarResolver(jar),
      );
      expect(req.method, 'POST');
      expect(req.body, contains('iChartId=123'));
      expect(req.body, contains('needGopenid=1'));
      expect(req.body, contains('g_tk=2090756197'));
    });
  });

  group('cloud hosting & server activities fallback', () {
    test('AppSettings serializes and falls back cleanly for legacy JSON', () {
      final legacy = AppSettings.fromJson(const {'themeMode': 'dark'});
      expect(legacy.themeMode, 'dark');
      expect(legacy.cloudServerUrl, 'https://sun.timeeternal.cn/dnf');
      expect(legacy.cloudApiKey, '');
      expect(legacy.cloudIyuuToken, '');
      expect(legacy.cloudHosted, isFalse);
      expect(legacy.dailyClaimTimeLabel, '23:00:00');

      final next = legacy.copyWith(
        cloudServerUrl: 'https://example.com/dnf',
        cloudApiKey: 'dnf_secret',
        cloudIyuuToken: 'IYUU_TEST_TOKEN',
        cloudHosted: true,
        dailyClaimTimeSeconds: 5 * 3600 + 7 * 60 + 9,
      );
      final decoded = AppSettings.fromJson(next.toJson());
      expect(decoded.cloudServerUrl, 'https://example.com/dnf');
      expect(decoded.cloudApiKey, 'dnf_secret');
      expect(decoded.cloudIyuuToken, 'IYUU_TEST_TOKEN');
      expect(decoded.cloudHosted, isTrue);
      expect(decoded.dailyClaimTimeLabel, '05:07:09');
      expect(
        AppSettings.fromJson({'dailyClaimTimeSeconds': 86400}).dailyClaimTimeLabel,
        '23:00:00',
      );
    });

    test('CookieJarStore.exportCookiesJson exports valid cookies', () {
      final jar = CookieJarStore();
      jar.setCookie(
        const StoredCookie(
          name: 'p_skey',
          value: 'val1',
          domain: '.qq.com',
        ),
      );
      final exported = jar.exportCookiesJson();
      expect(exported.length, 1);
      expect(exported.first['name'], 'p_skey');
      expect(exported.first['value'], 'val1');
    });

    test('ConfigStore.applyCloudActivities preserves enabled toggles and captured activities', () async {
      final dir = await Directory.systemTemp.createTemp('dnf_cfg_test_');
      try {
        final store = ConfigStore(filePath: '${dir.path}/data.json');
        await store.init();
        await store.upsertActivity(
          const ActivityConfig(
            id: 'captured-custom1',
            name: '本地采集活动',
            url: 'https://dnf.qq.com/',
            enabled: true,
            createdAt: '2026-01-01',
            updatedAt: '2026-01-01',
            steps: [],
          ),
        );
        await store.applyCloudActivities(const [
          ActivityConfig(
            id: 'cloud-a',
            name: '云端活动 A',
            url: 'https://dnf.qq.com/',
            enabled: true,
            createdAt: '2026-01-01',
            updatedAt: '2026-01-01',
            steps: [],
          ),
        ]);
        await store.toggleActivity('cloud-a', false);
        await store.applyCloudActivities(const [
          ActivityConfig(
            id: 'cloud-a',
            name: '云端活动 A（已更新）',
            url: 'https://dnf.qq.com/',
            enabled: true,
            createdAt: '2026-01-01',
            updatedAt: '2026-01-02',
            steps: [],
          ),
        ]);

        final acts = store.getActivities();
        expect(acts.any((a) => a.id == 'cloud-a' && !a.enabled && a.name.contains('已更新')), isTrue);
        expect(acts.any((a) => a.id == 'captured-custom1'), isTrue);
        expect(CloudSyncService.normalizeServerBaseUrl(' https://sun.timeeternal.cn/dnf/// '), 'https://sun.timeeternal.cn/dnf');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('runActivitiesBatch silently refreshes helper token and retries chronicle step', () async {
      var refreshCalls = 0;
      const initialAccount = AccountProfile(
        uin: '100000001',
        areaId: '16',
        roleId: '999999',
        helperAuth: DnfHelperCredentials(
          userId: '100000002',
          token: 'stale-token',
          uniqueRoleId: '1234567890',
          openid: 'openid-90d',
          accessToken: 'access-90d',
        ),
      );
      const act = ActivityConfig(
        id: 'chronicle-test',
        name: 'DNF 助手 · 编年有礼 4.0',
        url: 'https://dzhu.qq.com/',
        enabled: true,
        createdAt: '2026-01-01',
        updatedAt: '2026-01-01',
        steps: [
          ActivityStep(
            id: 'step-chr',
            name: '编年自动执行',
            kind: StepKind.chronicle,
            chronicle: ChronicleStepConfig(
              reportBehaviors: false,
              claimTasks: true,
              claimSign: false,
              claimLevelRewards: false,
            ),
          ),
        ],
      );

      final seenTokens = <String>[];
      final summary = await runActivitiesBatch(
        account: initialAccount,
        activities: const [act],
        settings: const AppSettings(minDelayMs: 0, maxDelayMs: 0),
        cookieResolver: CookieJarResolver(CookieJarStore()),
        sleep: (_) async {},
        onRefreshHelperAuth: () async {
          refreshCalls++;
          return initialAccount.copyWith(
            helperAuth: initialAccount.helperAuth!.copyWith(token: 'fresh-token'),
          );
        },
        fetcher: (
          url, {
          required method,
          required headers,
          body,
          followRedirects = true,
        }) async {
          final isFresh = (body ?? '').contains('token=fresh-token');
          seenTokens.add(isFresh ? 'fresh-token' : 'stale-token');
          final payload = isFresh
              ? {'returnCode': 0, 'data': {'taskList': []}}
              : {'returnCode': -30003, 'returnMsg': 'token已过期'};
          return HttpResponseData(
            statusCode: 200,
            bytes: Uint8List.fromList(utf8.encode(jsonEncode(payload))),
            headers: const {},
          );
        },
      );

      expect(refreshCalls, 1);
      expect(seenTokens.contains('stale-token'), isTrue);
      expect(seenTokens.contains('fresh-token'), isTrue);
      expect(summary.authExpired, isFalse);
      expect(summary.errorCount, 0);
    });
  });
}

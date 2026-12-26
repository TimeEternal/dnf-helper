import 'dart:convert';
import 'dart:typed_data';

import 'package:dnf_helper/data/services/activity_runner.dart';
import 'package:dnf_helper/data/services/auth_service.dart';
import 'package:dnf_helper/data/services/cookie_jar_store.dart';
import 'package:dnf_helper/data/services/direct_http_client.dart';
import 'package:dnf_helper/data/services/helper_act_engine.dart';
import 'package:dnf_helper/domain/models/account_models.dart';
import 'package:dnf_helper/domain/models/activity_models.dart';
import 'package:dnf_helper/domain/models/run_models.dart';
import 'package:dnf_helper/ui/core/theme/app_theme.dart';
import 'package:dnf_helper/ui/features/dashboard/exchange_priority_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _sampleCatalog = [
  ExchangePriorityItem(
    key: 'qb_50',
    label: '50Q币×1',
    matchKeyword: '50Q币',
    cost: 30000,
    userLimit: 1,
  ),
  ExchangePriorityItem(
    key: 'equip_boost',
    label: '装备提升礼盒×1',
    matchKeyword: '装备提升礼盒',
    cost: 10000,
    userLimit: 2,
  ),
  ExchangePriorityItem(
    key: 'contract_1d',
    label: '王者契约礼包(1天)×1',
    matchKeyword: '王者契约',
    cost: 5000,
    userLimit: 5,
  ),
];

const _sampleConfig = HelperActStepConfig(
  baseUrl: 'https://dzhu.qq.com/zangyi/activity/act',
  routePrefix: 'treasure',
  activityId: '1064',
  source: 'dz',
  referer: 'https://dzhu.qq.com/fe/dnf/sword-campaign/',
  topicId: '407206',
  shareTaskFallbackId: 'treasure_times_share',
  completeTasks: true,
  doLottery: true,
  claimCumRewards: true,
  autoExchange: true,
  truncateExchange: true,
  currencyName: '灵石',
  exchangeCatalog: _sampleCatalog,
);

AccountProfile _makeAccount({
  Map<String, List<ExchangePriorityPref>> priorities = const {},
}) {
  return AccountProfile(
    uin: '100000001',
    areaId: '59',
    roleId: '5661064',
    helperAuth: const DnfHelperCredentials(
      userId: '372928448',
      token: 'tok-valid',
      uin: '100000001',
      openid: 'oid-90d',
      accessToken: 'at-90d',
    ),
    exchangePriorities: priorities,
  );
}

void main() {
  group('helper_act models & priority resolution', () {
    test('AccountProfile serializes exchangePriorities and merges catalog order', () {
      final profile = _makeAccount(
        priorities: const {
          'live-dnf-sword-campaign': [
            ExchangePriorityPref(key: 'contract_1d', enabled: true),
            ExchangePriorityPref(key: 'qb_50', enabled: false),
          ],
        },
      );
      final decoded = AccountProfile.fromJson(profile.toJson());
      final ordered = resolveOrderedExchangeCatalog(
        _sampleCatalog,
        decoded.exchangePriorities['live-dnf-sword-campaign'],
      );
      expect(ordered.map((e) => e.key).toList(), [
        'contract_1d',
        'qb_50',
        'equip_boost',
      ]);
      expect(ordered[0].enabled, isTrue);
      expect(ordered[1].enabled, isFalse);
      expect(ordered[2].enabled, isTrue);
    });
  });

  group('runHelperActAutomation', () {
    test('completes tasks, runs quick lottery, claims cum rewards, and strictly truncates exchange', () async {
      var stone = 13000;
      var remainTimes = 1;
      var usedTimes = 14;
      var shareStatus = 0;
      var likeStatus = 0;
      var cumStatus = 0;
      var equipPicked = 0;
      var contractPicked = 0;
      final actionsCalled = <String>[];
      final exchangedIds = <String>[];

      Future<HttpResponseData> mockFetcher(
        String url, {
        required String method,
        required Map<String, String> headers,
        String? body,
        bool followRedirects = true,
      }) async {
        final params = body != null ? Uri.splitQueryString(body) : <String, String>{};
        Map<String, dynamic> resp;
        if (url.contains('/moment/topicmoments')) {
          resp = {
            'returnCode': 0,
            'data': [
              {'momentId': '998877'},
            ],
          };
        } else if (url.contains('/moment/like')) {
          actionsCalled.add('moment/like:${params['momentId']}');
          likeStatus = 1;
          resp = {'returnCode': 0, 'result': 0};
        } else if (url.contains('/moment/detail')) {
          resp = {'returnCode': 0, 'result': 0};
        } else if (url.contains('r=treasure/getInfo')) {
          resp = {
            'result': 0,
            'returnCode': 0,
            'data': {
              'stone': stone,
              'remainTimes': remainTimes,
              'usedTimes': usedTimes,
              'taskList': [
                {
                  'id': 't_like',
                  'type': 'dz_view',
                  'title': '点赞一条动态',
                  'refreshCycle': 'day',
                  'status': likeStatus,
                  'rewardList': [
                    {'name': '鉴宝帖', 'num': 1},
                  ],
                },
                {
                  'id': 'treasure_times_share',
                  'type': 'share',
                  'title': '分享活动',
                  'refreshCycle': 'week',
                  'status': shareStatus,
                  'rewardList': [
                    {'name': '鉴宝帖', 'num': 3},
                  ],
                },
              ],
              'cumRewardList': [
                {
                  'id': 'cum_15',
                  'conditionVal': 15,
                  'status': cumStatus,
                  'rewardList': [
                    {'name': '装备品级调整箱', 'num': 1},
                  ],
                },
              ],
              'exchangeList': [
                {
                  'id': 'ex_qb50',
                  'point': 30000,
                  'totalLimit': 100,
                  'totalLimitReached': true, // Sold out -> should skip!
                  'userLimit': 1,
                  'userPickedCount': 0,
                  'userLimitReached': false,
                  'canRedeem': false,
                  'rewardList': [
                    {'name': '50Q币', 'num': 1},
                  ],
                },
                {
                  'id': 'ex_equip',
                  'point': 10000,
                  'totalLimit': 0,
                  'totalLimitReached': false,
                  'userLimit': 2,
                  'userPickedCount': equipPicked,
                  'userLimitReached': equipPicked >= 2,
                  'canRedeem': stone >= 10000 && equipPicked < 2,
                  'rewardList': [
                    {'name': '装备提升礼盒', 'num': 1},
                  ],
                },
                {
                  'id': 'ex_contract',
                  'point': 5000,
                  'totalLimit': 0,
                  'totalLimitReached': false,
                  'userLimit': 5,
                  'userPickedCount': contractPicked,
                  'userLimitReached': contractPicked >= 5,
                  'canRedeem': stone >= 5000 && contractPicked < 5,
                  'rewardList': [
                    {'name': '王者契约礼包(1天)', 'num': 1},
                  ],
                },
              ],
            },
          };
        } else if (url.contains('r=treasure/taskComplete')) {
          actionsCalled.add('taskComplete:${params['taskId']}');
          if (params['taskId'] == 'treasure_times_share') shareStatus = 1;
          resp = {'result': 0, 'returnCode': 0, 'data': {}};
        } else if (url.contains('r=treasure/pickUpTaskReward')) {
          actionsCalled.add('pickUpTaskReward:${params['taskId']}');
          if (params['taskId'] == 't_like') {
            likeStatus = 2;
            remainTimes += 1;
          } else if (params['taskId'] == 'treasure_times_share') {
            shareStatus = 2;
            remainTimes += 3;
          }
          resp = {
            'result': 0,
            'returnCode': 0,
            'data': {
              'rewardList': [
                {'name': '鉴宝帖', 'num': 1},
              ],
            },
          };
        } else if (url.contains('r=treasure/lottery')) {
          actionsCalled.add('lottery');
          remainTimes -= 1;
          usedTimes += 1;
          stone += 400; // 5 draws total -> +2000 stone => 15000 stone!
          if (usedTimes >= 15 && cumStatus == 0) cumStatus = 1;
          resp = {
            'result': 0,
            'returnCode': 0,
            'data': {'stone': stone, 'remainTimes': remainTimes, 'addStone': 400},
          };
        } else if (url.contains('r=treasure/pickUpCumReward')) {
          actionsCalled.add('pickUpCumReward:${params['rewardId']}');
          cumStatus = 2;
          resp = {'result': 0, 'returnCode': 0, 'data': {'pickupCount': 1}};
        } else if (url.contains('r=treasure/exchange')) {
          final rid = params['rewardId'] ?? '';
          exchangedIds.add(rid);
          if (rid == 'ex_equip') {
            stone -= 10000;
            equipPicked += 1;
            resp = {
              'result': 0,
              'returnCode': 0,
              'data': {
                'rewardList': [
                  {'name': '装备提升礼盒', 'num': 1},
                ],
              },
            };
          } else if (rid == 'ex_contract') {
            stone -= 5000;
            contractPicked += 1;
            resp = {
              'result': 0,
              'returnCode': 0,
              'data': {
                'rewardList': [
                  {'name': '王者契约礼包(1天)', 'num': 1},
                ],
              },
            };
          } else {
            resp = {'result': -1, 'returnCode': -1, 'returnMsg': 'unknown'};
          }
        } else {
          resp = {'result': 0, 'returnCode': 0, 'data': {}};
        }

        return HttpResponseData(
          statusCode: 200,
          headers: const {},
          bytes: Uint8List.fromList(utf8.encode(jsonEncode(resp))),
        );
      }

      final result = await runHelperActAutomation(
        account: _makeAccount(),
        activityId: 'live-dnf-sword-campaign',
        activityName: 'DNF 助手 · 登仙录·鉴宝',
        stepId: 's1',
        stepName: '全自动',
        config: _sampleConfig,
        fetcher: mockFetcher,
        sleep: (_) async {},
      );

      expect(result.outcome, StepOutcome.success);
      expect(actionsCalled, contains('moment/like:998877'));
      expect(actionsCalled, contains('taskComplete:treasure_times_share'));
      expect(actionsCalled, contains('pickUpTaskReward:t_like'));
      expect(actionsCalled, contains('pickUpTaskReward:treasure_times_share'));
      expect(actionsCalled.where((a) => a == 'lottery').length, 5);
      expect(actionsCalled, contains('pickUpCumReward:cum_15'));

      // Critical truncated exchange check:
      // 1) qb_50 was sold out -> skipped to equip_boost.
      // 2) Started exchange with 15000 stone -> bought 1/2 equip_boost (-10000 => 5000 left).
      // 3) equip_boost is NOT finished (1/2 < 2/2) and 5000 < 10000 -> MUST TRUNCATE!
      // 4) contract_1d (cost 5000) MUST NOT be purchased!
      expect(exchangedIds, ['ex_equip']);
      expect(stone, 5000);
      expect(result.rewards, contains('装备品级调整箱×1'));
      expect(result.rewards, contains('装备提升礼盒×1'));
    });

    test('advances to second priority ONLY after first priority hits userLimit', () async {
      var stone = 26000;
      var equipPicked = 0;
      var contractPicked = 0;
      final exchangedIds = <String>[];

      Future<HttpResponseData> mockFetcher(
        String url, {
        required String method,
        required Map<String, String> headers,
        String? body,
        bool followRedirects = true,
      }) async {
        final params = body != null ? Uri.splitQueryString(body) : <String, String>{};
        Map<String, dynamic> resp;
        if (url.contains('r=treasure/getInfo')) {
          resp = {
            'result': 0,
            'returnCode': 0,
            'data': {
              'stone': stone,
              'remainTimes': 0,
              'usedTimes': 0,
              'taskList': [],
              'cumRewardList': [],
              'exchangeList': [
                {
                  'id': 'ex_qb50',
                  'point': 30000,
                  'totalLimit': 100,
                  'totalLimitReached': false,
                  'userLimit': 1,
                  'userPickedCount': 0,
                  'userLimitReached': false,
                  'canRedeem': false,
                  'rewardList': [
                    {'name': '50Q币', 'num': 1},
                  ],
                },
                {
                  'id': 'ex_equip',
                  'point': 10000,
                  'totalLimit': 0,
                  'totalLimitReached': false,
                  'userLimit': 2,
                  'userPickedCount': equipPicked,
                  'userLimitReached': equipPicked >= 2,
                  'canRedeem': stone >= 10000 && equipPicked < 2,
                  'rewardList': [
                    {'name': '装备提升礼盒', 'num': 1},
                  ],
                },
                {
                  'id': 'ex_contract',
                  'point': 5000,
                  'totalLimit': 0,
                  'totalLimitReached': false,
                  'userLimit': 5,
                  'userPickedCount': contractPicked,
                  'userLimitReached': contractPicked >= 5,
                  'canRedeem': stone >= 5000 && contractPicked < 5,
                  'rewardList': [
                    {'name': '王者契约礼包(1天)', 'num': 1},
                  ],
                },
              ],
            },
          };
        } else if (url.contains('r=treasure/exchange')) {
          final rid = params['rewardId'] ?? '';
          exchangedIds.add(rid);
          if (rid == 'ex_equip') {
            stone -= 10000;
            equipPicked++;
          } else if (rid == 'ex_contract') {
            stone -= 5000;
            contractPicked++;
          }
          resp = {'result': 0, 'returnCode': 0, 'data': {'rewardList': []}};
        } else {
          resp = {'result': 0, 'returnCode': 0, 'data': {}};
        }
        return HttpResponseData(
          statusCode: 200,
          headers: const {},
          bytes: Uint8List.fromList(utf8.encode(jsonEncode(resp))),
        );
      }

      // User disables qb_50, prioritizes equip_boost (2x10000) then contract_1d (5000)
      final account = _makeAccount(
        priorities: const {
          'live-dnf-sword-campaign': [
            ExchangePriorityPref(key: 'qb_50', enabled: false),
            ExchangePriorityPref(key: 'equip_boost', enabled: true),
            ExchangePriorityPref(key: 'contract_1d', enabled: true),
          ],
        },
      );

      final result = await runHelperActAutomation(
        account: account,
        activityId: 'live-dnf-sword-campaign',
        activityName: '登仙录·鉴宝',
        stepId: 's1',
        stepName: '全自动',
        config: _sampleConfig,
        fetcher: mockFetcher,
        sleep: (_) async {},
      );

      expect(result.outcome, StepOutcome.success);
      // Redeems equip_boost twice (2/2, -20000 -> 6000 left), then advances to contract_1d (-5000 -> 1000 left)
      expect(exchangedIds, ['ex_equip', 'ex_equip', 'ex_contract']);
      expect(stone, 1000);
    });

    test('runActivitiesBatch silently refreshes helper token for helper_act step', () async {
      var refreshCalls = 0;
      final initialAccount = _makeAccount().copyWith(
        helperAuth: const DnfHelperCredentials(
          userId: '372928448',
          token: 'stale-tok',
          uin: '100000001',
          openid: 'oid',
          accessToken: 'at',
        ),
      );
      const act = ActivityConfig(
        id: 'live-dnf-sword-campaign',
        name: '登仙录·鉴宝',
        createdAt: '2026-12-26T00:00:00Z',
        updatedAt: '2026-12-26T00:00:00Z',
        steps: [
          ActivityStep(
            id: 's1',
            name: '鉴宝',
            kind: StepKind.helperAct,
            helperAct: HelperActStepConfig(
              activityId: '1064',
              completeTasks: false,
              doLottery: false,
              claimCumRewards: false,
              autoExchange: false,
            ),
          ),
        ],
      );

      final summary = await runActivitiesBatch(
        account: initialAccount,
        activities: const [act],
        settings: const AppSettings(minDelayMs: 0, maxDelayMs: 0),
        cookieResolver: CookieJarResolver(CookieJarStore()),
        sleep: (_) async {},
        onRefreshHelperAuth: () async {
          refreshCalls++;
          return initialAccount.copyWith(
            helperAuth: initialAccount.helperAuth!.copyWith(token: 'fresh-tok'),
          );
        },
        fetcher: (url, {required method, required headers, body, followRedirects = true}) async {
          final isFresh = (body ?? '').contains('token=fresh-tok');
          final payload = isFresh
              ? {'result': 0, 'returnCode': 0, 'data': {'stone': 100, 'remainTimes': 0, 'usedTimes': 0}}
              : {'result': -30003, 'returnCode': -30003, 'returnMsg': 'token过期'};
          return HttpResponseData(
            statusCode: 200,
            headers: const {},
            bytes: Uint8List.fromList(utf8.encode(jsonEncode(payload))),
          );
        },
      );

      expect(refreshCalls, 1);
      expect(summary.authExpired, isFalse);
      expect(summary.errorCount, 0);
    });
  });

  testWidgets('ExchangePrioritySheet reorders, toggles, and returns saved preferences', (
    tester,
  ) async {
    List<ExchangePriorityPref>? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  saved = await ExchangePrioritySheet.show(
                    context,
                    activityName: '登仙录·鉴宝',
                    currencyName: '灵石',
                    catalog: _sampleCatalog,
                    truncateExchange: true,
                  );
                },
                child: const Text('打开优先级'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开优先级'));
    await tester.pumpAndSettle();

    expect(find.text('兑换优先级设置'), findsOneWidget);
    expect(find.text('50Q币×1'), findsOneWidget);
    expect(find.text('装备提升礼盒×1'), findsOneWidget);

    // Move second item (装备提升礼盒×1) up to first position
    final upButtons = find.byTooltip('上移');
    await tester.tap(upButtons.at(1));
    await tester.pumpAndSettle();

    // Disable 50Q币×1 (now at index 1)
    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存优先级'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.map((e) => e.key).toList(), ['equip_boost', 'qb_50', 'contract_1d']);
    expect(saved![0].enabled, isTrue);
    expect(saved![1].enabled, isFalse);
    expect(saved![2].enabled, isTrue);
  });
}

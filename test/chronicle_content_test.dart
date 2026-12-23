import 'dart:convert';
import 'dart:typed_data';

import 'package:dnf_helper/data/services/chronicle_engine.dart';
import 'package:dnf_helper/data/services/direct_http_client.dart';
import 'package:dnf_helper/domain/models/account_models.dart';
import 'package:dnf_helper/domain/models/activity_models.dart';
import 'package:dnf_helper/domain/models/run_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const articleId = '1234567890123';
  late List<({String path, Map<String, String> fields})> requests;
  late bool failFeed;
  late bool confirmTask;
  late bool readingReported;
  late bool actionReported;
  late int taskQueryCount;
  late int confirmationQuery;

  Future<HttpResponseData> fetch(
    String url, {
    required String method,
    required Map<String, String> headers,
    String? body,
    bool followRedirects = true,
  }) async {
    final path = Uri.parse(url).path;
    final fields = Uri.splitQueryString(body!);
    requests.add((path: path, fields: fields));
    if (!path.startsWith('/yoyo/')) {
      expect(fields['cDeviceId'], '44605d3448f36410c846f05d16785d01');
      expect(fields['cChannelId'], '2');
    }
    final Map<String, dynamic> response;
    switch (path) {
      case '/yoyo/dnf/getusertasklist':
        taskQueryCount++;
        response = {
          'returnCode': 0,
          'data': {
            'taskList': [
              {
                'name': '浏览1篇内容',
                'mActionId': '043',
                'mStatus':
                    confirmTask &&
                        readingReported &&
                        actionReported &&
                        taskQueryCount >= confirmationQuery
                    ? 2
                    : 0,
                'mExp': 4,
              },
            ],
          },
        };
      case '/game/setting':
        expect(fields['apiVersion'], '5');
        response = {
          'returnCode': 0,
          'data': {
            'games': [
              {
                'id': 1006,
                'menu': true,
                'menuInfo': jsonEncode([
                  {'type': 10002, 'buttonId': 19, 'btnGameId': 20014},
                  {'type': 10002, 'buttonId': 27, 'btnGameId': 10014},
                ]),
              },
            ],
          },
        };
      case '/game/newsconfig':
        expect(fields['gameId'], '1006');
        expect(fields['buttonId'], '27');
        response = {
          'returnCode': 0,
          'data': {
            'channels': [
              {'gameId': 20014, 'channelId': 101, 'type': 'text'},
              {
                'gameId': 10014,
                'channelId': 200,
                'subChannels': [
                  {'channelId': 201, 'type': 'video'},
                  {
                    'channelId': 202,
                    'type': 'text',
                    'protocolType': 0,
                    'additionalChan': 203,
                    'contentSourceGameId': 10014,
                    'isRecommendReport': 1,
                  },
                ],
              },
            ],
          },
        };
      case '/game/listinfov2':
        expect(fields['gameId'], '10014');
        expect(fields['type'], '202');
        expect(fields['chanType'], 'text');
        expect(fields['parentType'], '200');
        expect(fields['pos1'], '0');
        expect(fields['pos2'], '1');
        expect(fields['additionalChan'], '203');
        expect(fields['contentSourceGameId'], '10014');
        response = failFeed
            ? {'returnCode': -20011}
            : {
                'returnCode': 0,
                'data': {
                  'list': [
                    {'iInfoId': '1', 'sTitle': '视频', 'sIsVideo': 1},
                    {'iInfoId': '2', 'sTitle': '链接', 'sIsRedirect': '1'},
                    {
                      'iInfoId': articleId,
                      'sTitle': '模拟资讯',
                      'sIsVideo': 0,
                      'algoType': 'test-algo',
                      'recommendId': 'test-recommendation',
                      'taskId': 'test-task',
                    },
                  ],
                },
              };
      case '/report/reportexposure':
        expect(fields['infoIds'], articleId);
        expect(fields['channelId'], '202');
        expect(fields['mode'], anyOf('info_click', 'info_view'));
        expect(fields['position'], fields['mode'] == 'info_click' ? '2' : '');
        response = {'returnCode': 0};
      case '/game/detailinfov2':
        expect(fields['iInfoId'], articleId);
        expect(fields['gameId'], '10014');
        expect(fields['pos'], '3');
        expect(fields['apiVersion'], '1');
        expect(fields['algoType'], 'test-algo');
        expect(fields['recommendId'], 'test-recommendation');
        expect(fields['taskId'], 'test-task');
        expect(fields['type'], '202');
        expect(fields['pos2'], '1');
        response = {
          'returnCode': 0,
          'data': {'sTitle': '模拟资讯', 'sContent': '<p>一篇模拟内容</p>'},
        };
      case '/game/inforeportapp':
        expect(fields['iInfoIds'], articleId);
        final action = jsonDecode(fields['infoAction']!) as Map;
        expect(action['user_action'], 3);
        expect(action['sub_source'], 202);
        expect(action['time_long'], greaterThanOrEqualTo(0));
        expect(action['hasscrolled'], 0);
        readingReported = true;
        response = {'returnCode': 0};
      case '/yoyo/dnf/actionreport':
        expect(fields['actionId'], '043');
        expect(readingReported, isTrue);
        actionReported = true;
        response = {'returnCode': 0};
      case '/yoyo/dnf/doactionincrexp':
        expect(fields['actionId'], '043');
        expect(confirmTask && readingReported && actionReported, isTrue);
        response = {'result': 0};
      default:
        fail('Unexpected endpoint: $path');
    }
    return HttpResponseData(
      statusCode: 200,
      headers: const {},
      bytes: Uint8List.fromList(utf8.encode(jsonEncode(response))),
    );
  }

  Future<StepExecutionResult> run() => runChronicleAutomation(
    account: const AccountProfile(
      uin: '12345678',
      areaId: '1',
      roleId: 'mock-role',
      helperAuth: DnfHelperCredentials(
        userId: 'mock-helper',
        token: 'mock-token',
        uniqueRoleId: 'mock-unique-role',
      ),
    ),
    activityId: 'chronicle',
    activityName: '编年有礼',
    stepId: 'test',
    stepName: '浏览内容',
    config: const ChronicleStepConfig(
      reportBehaviors: true,
      claimTasks: true,
      claimSign: false,
      claimLevelRewards: false,
    ),
    fetcher: fetch,
    sleep: (_) async {},
  );

  setUp(() {
    requests = [];
    failFeed = false;
    confirmTask = true;
    readingReported = false;
    actionReported = false;
    taskQueryCount = 0;
    confirmationQuery = 2;
  });

  test(
    '043 loads the official text article and claims after confirmation',
    () async {
      final result = await run();
      expect(result.outcome, StepOutcome.success);
      expect(result.rewards.single, contains('浏览1篇内容'));
      expect(requests.map((item) => item.path), [
        '/yoyo/dnf/getusertasklist',
        '/game/setting',
        '/game/newsconfig',
        '/game/listinfov2',
        '/report/reportexposure',
        '/game/detailinfov2',
        '/report/reportexposure',
        '/game/inforeportapp',
        '/yoyo/dnf/actionreport',
        '/yoyo/dnf/getusertasklist',
        '/yoyo/dnf/doactionincrexp',
      ]);
    },
  );

  test(
    '043 with a failed content list does not report completion or claim',
    () async {
      failFeed = true;
      final result = await run();
      expect(result.outcome, StepOutcome.notQualified);
      expect(result.message, contains('浏览内容任务尚未完成'));
      expect(readingReported, isFalse);
      expect(actionReported, isFalse);
      expect(
        requests.any((item) => item.path == '/yoyo/dnf/doactionincrexp'),
        isFalse,
      );
    },
  );

  test(
    '043 waits for the official task status even after reporting success',
    () async {
      confirmTask = false;
      final result = await run();
      expect(readingReported && actionReported, isTrue);
      expect(result.outcome, StepOutcome.notQualified);
      expect(result.message, contains('浏览内容任务尚未完成'));
      expect(
        requests.any((item) => item.path == '/yoyo/dnf/doactionincrexp'),
        isFalse,
      );
      expect(taskQueryCount, 4);
    },
  );

  test('043 rechecks delayed completion without reading twice', () async {
    confirmationQuery = 3;
    final result = await run();
    expect(result.outcome, StepOutcome.success);
    expect(taskQueryCount, 3);
    expect(
      requests.where((item) => item.path == '/game/detailinfov2'),
      hasLength(1),
    );
    expect(
      requests.where((item) => item.path == '/yoyo/dnf/actionreport'),
      hasLength(1),
    );
  });
}

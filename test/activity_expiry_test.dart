import 'dart:convert';
import 'dart:io';

import 'package:dnf_helper/data/services/activity_runner.dart';
import 'package:dnf_helper/data/services/auth_service.dart';
import 'package:dnf_helper/data/services/builtin_activities.dart';
import 'package:dnf_helper/data/services/config_store.dart';
import 'package:dnf_helper/data/services/cookie_jar_store.dart';
import 'package:dnf_helper/data/services/direct_http_client.dart';
import 'package:dnf_helper/domain/models/account_models.dart';
import 'package:dnf_helper/domain/models/activity_models.dart';
import 'package:dnf_helper/domain/models/run_models.dart';
import 'package:dnf_helper/ui/app_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('activity expiration parsing', () {
    test('date-only expiresAt uses end of Beijing calendar day', () {
      expect(normalizeActivityExpiresAt('2026.12.7'), '2026-12-07');
      expect(normalizeActivityExpiresAt('2026/12/27'), '2026-12-27');
      expect(normalizeActivityExpiresAt('2026-02-30'), isNull);
      expect(normalizeActivityExpiresAt('  '), isNull);

      // 2026-12-27 23:59:59+08:00 == 2026-12-27T15:59:59Z
      expect(
        isActivityExpiredAt('2026-12-27', DateTime.utc(2026, 12, 27, 15, 59, 59)),
        isFalse,
      );
      // 2026-12-28 00:00:00+08:00 == 2026-12-27T16:00:00Z
      expect(
        isActivityExpiredAt('2026-12-27', DateTime.utc(2026, 12, 27, 16, 0, 0)),
        isTrue,
      );
    });

    test('datetime expiresAt defaults to Beijing time and honors explicit offset', () {
      expect(
        normalizeActivityExpiresAt('2026-12-27 06:00'),
        '2026-12-27T06:00:00+08:00',
      );
      // 05:59:59+08:00 == 2026-12-26T21:59:59Z
      expect(
        isActivityExpiredAt(
          '2026-12-27 06:00',
          DateTime.utc(2026, 12, 26, 21, 59, 59),
        ),
        isFalse,
      );
      // 06:00:00+08:00 == 2026-12-26T22:00:00Z
      expect(
        isActivityExpiredAt(
          '2026-12-27 06:00',
          DateTime.utc(2026, 12, 26, 22, 0, 0),
        ),
        isTrue,
      );
      expect(
        isActivityExpiredAt(
          '2026-12-27T10:00:00Z',
          DateTime.utc(2026, 12, 27, 10, 0, 0),
        ),
        isTrue,
      );
      expect(isActivityExpiredAt(null, DateTime.utc(2030, 1, 1)), isFalse);
    });

    test('infers legacy expiry from activity title and handles year wrap', () {
      expect(
        inferActivityExpiresAtFromName(
          'WeGame 嘉年华 (12.23止)',
          referenceIso: '2026-12-16T00:00:00Z',
        ),
        '2026-12-23',
      );
      expect(
        inferActivityExpiresAtFromName(
          '跨年活动 (1.05止)',
          referenceIso: '2026-12-20T00:00:00+08:00',
        ),
        '2027-01-05',
      );
      expect(
        inferActivityExpiresAtFromName(
          '旧活动 (12.25止)',
          fallbackNow: DateTime.utc(2027, 1, 2, 4),
        ),
        '2026-12-25',
      );
      expect(
        inferActivityExpiresAtFromName('心悦特权专区 (长期)'),
        isNull,
      );
      expect(stripExpiryTagFromTitle('井盖杯挑战来袭 (12.27止)'), '井盖杯挑战来袭');
    });

    test('formats badges and filters active preset portals', () {
      final now = DateTime.utc(2026, 12, 26, 4); // 2026-12-26 12:00+08:00
      final todayBadge = formatActivityExpiryBadge('2026-12-26', now);
      expect(todayBadge?.label, '今日截止');
      expect(todayBadge?.isUrgent, isTrue);

      final soonBadge = formatActivityExpiryBadge('2026-12-27', now);
      expect(soonBadge?.label, '12.27 止');
      expect(soonBadge?.isUrgent, isFalse);

      final portals = activePresetPortals(now);
      expect(portals.any((p) => p.name.contains('12.23止')), isFalse);
      expect(portals.any((p) => p.name.contains('12.25止')), isFalse);
      expect(portals.any((p) => p.name.contains('1.6止')), isTrue);
      expect(portals.any((p) => p.name.contains('12.27止')), isTrue);
      expect(portals.any((p) => p.name.contains('长期')), isTrue);
    });
  });

  group('ConfigStore & AppController auto cleanup', () {
    test('fresh ConfigStore excludes already-expired builtin activities', () async {
      final dir = await Directory.systemTemp.createTemp('dnf_exp_fresh_');
      addTearDown(() => dir.delete(recursive: true));

      final store = ConfigStore(
        filePath: '${dir.path}/data.json',
        now: () => DateTime.utc(2026, 12, 26, 4), // 2026-12-26 12:00+08:00
      );
      await store.init();
      final ids = store.getActivities().map((a) => a.id).toSet();

      expect(ids.contains('live-dnf-a20261102wegame'), isFalse);
      expect(ids.contains('live-dnf-celebration-2026'), isTrue);
      expect(ids.contains('live-dnf-a20261126covers'), isTrue);
      expect(ids.contains('live-dnf-gbot-30404'), isTrue);
      expect(ids.contains('live-dnf-helper-chronicle'), isTrue);
    });

    test('migrates v5 legacy data, backfills expiresAt, and purges expired activities from disk', () async {
      final dir = await Directory.systemTemp.createTemp('dnf_exp_migrate_');
      addTearDown(() => dir.delete(recursive: true));
      final dataFile = File('${dir.path}/data.json');
      await dataFile.writeAsString(
        jsonEncode({
          'version': 5,
          'activeAccountId': 'default',
          'accounts': [
            {'profile': const AccountProfile().toJson()},
          ],
          'settings': const AppSettings().toJson(),
          'activities': [
            {
              'id': 'live-dnf-a20261102wegame',
              'name': 'WeGame 嘉年华 · DNF福利嘉年华 (12.23止)',
              'enabled': true,
              'createdAt': '2026-12-16T00:00:00.000Z',
              'updatedAt': '2026-12-16T00:00:00.000Z',
              'steps': [],
            },
            {
              'id': 'custom-expired-legacy',
              'name': '自定义限时活动 (12.24止)',
              'enabled': true,
              'createdAt': '2026-12-10T00:00:00.000Z',
              'updatedAt': '2026-12-10T00:00:00.000Z',
              'steps': [],
            },
            {
              'id': 'live-dnf-a20261126covers',
              'name': '井盖杯挑战来袭 (12.27止)',
              'enabled': false,
              'createdAt': '2026-12-16T00:00:00.000Z',
              'updatedAt': '2026-12-16T00:00:00.000Z',
              'steps': [],
            },
            {
              'id': 'custom-permanent',
              'name': '自定义长期活动',
              'enabled': true,
              'createdAt': '2026-12-10T00:00:00.000Z',
              'updatedAt': '2026-12-10T00:00:00.000Z',
              'steps': [],
            },
          ],
        }),
      );

      final store = ConfigStore(
        filePath: dataFile.path,
        now: () => DateTime.utc(2026, 12, 26, 4), // 2026-12-26 12:00+08:00
      );
      await store.init();
      final activities = store.getActivities();
      expect(activities.map((a) => a.id).toList(), [
        'live-dnf-a20261126covers',
        'custom-permanent',
      ]);
      expect(activities.first.expiresAt, '2026-12-27');
      expect(activities.first.enabled, isFalse);

      // Verify cleaned result was persisted to disk
      final persisted = jsonDecode(await dataFile.readAsString()) as Map<String, dynamic>;
      expect(persisted['version'], kDataVersion);
      final savedIds = (persisted['activities'] as List)
          .map((e) => (e as Map<String, dynamic>)['id'])
          .toList();
      expect(savedIds, ['live-dnf-a20261126covers', 'custom-permanent']);
    });

    test('applyCloudActivities and importActivitiesJson drop expired entries', () async {
      final dir = await Directory.systemTemp.createTemp('dnf_exp_sync_');
      addTearDown(() => dir.delete(recursive: true));

      final now = DateTime.utc(2026, 12, 26, 4);
      final controller = AppController(now: () => now);
      addTearDown(controller.dispose);
      await controller.init(supportDirectory: dir, refreshRemote: false);

      await controller.upsertActivity(
        const ActivityConfig(
          id: 'captured-old',
          name: '本地采集旧活动',
          expiresAt: '2026-12-26',
          createdAt: '2026-12-20T00:00:00Z',
          updatedAt: '2026-12-20T00:00:00Z',
          steps: [],
        ),
      );

      final importRes = await controller.importActivitiesJson(
        jsonEncode([
          {
            'id': 'imp-expired',
            'name': '过期活动',
            'expiresAt': '2026-12-25',
            'steps': [],
          },
          {
            'id': 'imp-active',
            'name': '有效活动',
            'expiresAt': '2026-12-30',
            'steps': [],
          },
        ]),
      );
      expect(importRes.ok, isTrue);
      expect(importRes.message, contains('已自动跳过 1 个过期活动'));
      expect(controller.activities.any((a) => a.id == 'imp-expired'), isFalse);
      expect(controller.activities.any((a) => a.id == 'imp-active'), isTrue);

      final allExpiredRes = await controller.importActivitiesJson(
        jsonEncode([
          {
            'id': 'imp-dead',
            'name': '彻底过期',
            'expiresAt': '2026-12-01',
            'steps': [],
          },
        ]),
      );
      expect(allExpiredRes.ok, isFalse);

      final afterCloud = await controller.configStore.applyCloudActivities(const [
        ActivityConfig(
          id: 'cloud-expired',
          name: '云端过期',
          expiresAt: '2026-12-25',
          createdAt: '2026-12-10T00:00:00Z',
          updatedAt: '2026-12-10T00:00:00Z',
          steps: [],
        ),
        ActivityConfig(
          id: 'cloud-valid',
          name: '云端有效',
          expiresAt: '2026-12-29',
          createdAt: '2026-12-10T00:00:00Z',
          updatedAt: '2026-12-10T00:00:00Z',
          steps: [],
        ),
      ]);
      expect(afterCloud.any((a) => a.id == 'cloud-expired'), isFalse);
      expect(afterCloud.any((a) => a.id == 'cloud-valid'), isTrue);
      expect(afterCloud.any((a) => a.id == 'captured-old'), isTrue);
    });

    test('AppController purges newly expired activities before execution and skips them in runner', () async {
      final dir = await Directory.systemTemp.createTemp('dnf_exp_runtime_');
      addTearDown(() => dir.delete(recursive: true));

      var now = DateTime.utc(2026, 12, 27, 15, 0); // 2026-12-27 23:00+08:00
      final controller = AppController(now: () => now);
      addTearDown(controller.dispose);
      await controller.init(supportDirectory: dir, refreshRemote: false);

      expect(
        controller.activities.any((a) => a.id == 'live-dnf-a20261126covers'),
        isTrue,
      );

      // Advance past Beijing midnight 2026-12-28 00:00:05+08:00
      now = DateTime.utc(2026, 12, 27, 16, 0, 5);
      final removed = await controller.purgeExpiredActivities();
      expect(removed.map((a) => a.id), contains('live-dnf-a20261126covers'));
      expect(
        controller.activities.any((a) => a.id == 'live-dnf-a20261126covers'),
        isFalse,
      );

      // Direct runActivitiesBatch safeguard also skips expired activities
      var fetchCalled = 0;
      final summary = await runActivitiesBatch(
        account: const AccountProfile(uin: '10001'),
        activities: const [
          ActivityConfig(
            id: 'expired-direct',
            name: '已过期活动',
            expiresAt: '2026-12-27',
            createdAt: '2026-12-01T00:00:00Z',
            updatedAt: '2026-12-01T00:00:00Z',
            steps: [
              ActivityStep(
                id: 's1',
                name: '步骤1',
                kind: StepKind.http,
                http: HttpStepConfig(url: 'https://example.com', method: 'GET'),
              ),
            ],
          ),
        ],
        settings: const AppSettings(minDelayMs: 0, maxDelayMs: 0),
        cookieResolver: CookieJarResolver(CookieJarStore()),
        now: now,
        sleep: (_) async {},
        fetcher: (url, {required method, required headers, body, followRedirects = true}) async {
          fetchCalled++;
          return HttpResponseData(statusCode: 200, bytes: utf8.encode('{}'), headers: const {});
        },
      );
      expect(fetchCalled, 0);
      expect(summary.totalSteps, 0);
    });
  });
}

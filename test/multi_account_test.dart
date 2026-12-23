import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dnf_helper/data/services/cookie_jar_store.dart';
import 'package:dnf_helper/domain/models/account_models.dart';
import 'package:dnf_helper/domain/models/activity_models.dart';
import 'package:dnf_helper/ui/app_controller.dart';
import 'package:dnf_helper/ui/core/theme/app_theme.dart';
import 'package:dnf_helper/ui/features/shell/app_shell.dart';
import 'package:dnf_helper/ui/features/account/account_picker.dart';
import 'package:dnf_helper/ui/features/account/chronicle_partner_details.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _LocalHttpOverrides extends HttpOverrides {
  _LocalHttpOverrides(this.port);
  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _MockAuthClient(super.createHttpClient(context), port);
}

class _MockAuthClient extends Fake implements HttpClient {
  _MockAuthClient(this.delegate, this.port);
  final HttpClient delegate;
  final int port;

  @override
  set connectionTimeout(Duration? value) => delegate.connectionTimeout = value;
  @override
  set idleTimeout(Duration value) => delegate.idleTimeout = value;
  @override
  set autoUncompress(bool value) => delegate.autoUncompress = value;
  @override
  set findProxy(String Function(Uri)? value) => delegate.findProxy = value;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (url.host == '127.0.0.1') return delegate.openUrl(method, url);
    if ((url.host == 'ams.game.qq.com' && url.path == '/ams/userLoginSvr') ||
        (url.host == 'api.dnfhelper.qq.com' && url.path == '/user/login') ||
        (url.host == 'dzhu.qq.com' &&
            const [
              '/yoyo/dnf/getusertasklist',
              '/yoyo/dnf/getcheatguardbinding',
              '/yoyo/dnf/binduserpartner',
            ].contains(url.path))) {
      return delegate.openUrl(method, Uri.http('127.0.0.1:$port', url.path));
    }
    throw StateError('Unexpected mock HTTP endpoint: ${url.host}${url.path}');
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);
}

Future<void> _legacyAccount(Directory directory) async {
  await File.fromUri(
    directory.uri.resolve('dnf-helper-data.json'),
  ).writeAsString(
    jsonEncode({
      'version': 4,
      'account': const AccountProfile(
        uin: '12345678',
        nickname: '测试账号甲',
        areaName: '跨一',
        roleName: '角色甲',
        lastLoginAt: '2026-12-01',
      ).toJson(),
      'settings': {
        'themeMode': 'dark',
        'cloudServerUrl': '',
        'cloudIyuuToken': 'account-a',
        'cloudHosted': true,
      },
      'activities': [
        const ActivityConfig(
          id: 'old',
          name: '旧活动',
          enabled: false,
          createdAt: '',
          updatedAt: '',
          steps: [],
        ).toJson(),
      ],
      'history': [
        {'runId': 'migrated', 'accountUin': '12345678'},
      ],
    }),
  );
  final jar = CookieJarStore(
    filePath: directory.uri.resolve('cookies.json').toFilePath(),
  );
  _loginCookies(jar, '12345678', 'session-a');
  await jar.save();
}

void _loginCookies(CookieJarStore jar, String qq, String session) {
  jar.setCookies([
    StoredCookie(name: 'uin', value: qq, domain: '.qq.com'),
    StoredCookie(name: 'skey', value: session, domain: '.qq.com'),
  ]);
}

Future<({bool ok, String message})> _login(
  AppController controller,
  String qq, {
  required bool add,
}) async {
  final attempt = controller.beginLogin(addAccount: add, webPortal: !add)!;
  _loginCookies(attempt.cookieJar, qq, 'session-$qq');
  try {
    return await controller.finishLogin(attempt);
  } finally {
    controller.endLogin(attempt);
  }
}

void main() {
  late Directory directory;
  late AppController controller;
  late DateTime now;
  late _LocalHttpOverrides network;
  late Future<void> Function(HttpRequest) handleHelperLogin;
  late Future<void> Function(HttpRequest) handleChronicle;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('dnf-account-test-');
    addTearDown(() => directory.delete(recursive: true));
    await _legacyAccount(directory);
    final authServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    network = _LocalHttpOverrides(authServer.port);
    handleHelperLogin = (request) async {
      request.response.write('{"returnCode":401}');
      await request.response.close();
    };
    handleChronicle = (request) async {
      final fields = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      request.response.write(
        jsonEncode({'returnCode': fields['token'] == 'refreshed-a' ? 0 : 401}),
      );
      await request.response.close();
    };
    authServer.listen((request) async {
      request.response.persistentConnection = false;
      if (request.uri.path == '/user/login') {
        await handleHelperLogin(request);
        return;
      }
      if (request.uri.path.startsWith('/yoyo/dnf/')) {
        await handleChronicle(request);
        return;
      }
      final valid =
          request.cookies.any((cookie) => cookie.name == 'uin') &&
          request.cookies.any((cookie) => cookie.name == 'skey');
      request.response.write(jsonEncode({'isLogin': valid ? '1' : '0'}));
      await request.response.close();
    });
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = network;
    addTearDown(() async {
      HttpOverrides.global = previousOverrides;
      await authServer.close(force: true);
    });
    now = DateTime.utc(2026, 12, 17, 14, 59);
    controller = AppController(now: () => now);
    addTearDown(controller.dispose);
    await HttpOverrides.runWithHttpOverrides(
      () => controller.init(supportDirectory: directory, refreshRemote: false),
      network,
    );
  });

  test(
    'migrates existing account, preserves its rules and isolates new login',
    () async {
      expect(controller.currentAccount.roleName, '角色甲');
      expect(controller.settings.themeMode, 'dark');
      expect(controller.settings.cloudHosted, isTrue);
      expect(controller.history.single.runId, 'migrated');
      expect(controller.activities.single.enabled, isFalse);
      expect(
        controller.cookieJar.getCookiesMapForUrl('https://dnf.qq.com/')['skey'],
        'session-a',
      );

      final originalId = controller.activeAccountId;
      expect((await _login(controller, '87654321', add: false)).ok, isFalse);
      expect(controller.activeAccountId, originalId);
      expect((await _login(controller, '87654321', add: true)).ok, isTrue);
      final newId = controller.activeAccountId;
      expect(newId, isNot(originalId));
      expect(controller.settings.cloudIyuuToken, isEmpty);
      expect(controller.settings.cloudHosted, isFalse);
      expect(controller.history, isEmpty);
      expect(controller.currentAccount.roleName, isEmpty);
      expect((await _login(controller, '87654321', add: true)).ok, isTrue);
      expect(controller.accounts.length, 2);
      expect(controller.activeAccountId, newId);

      await controller.selectAccount(originalId);
      expect(
        controller.cookieJar.getCookiesMapForUrl('https://dnf.qq.com/')['skey'],
        'session-a',
      );
      expect(controller.settings.cloudIyuuToken, 'account-a');
      expect(controller.history.single.runId, 'migrated');
      final reloaded = AppController();
      addTearDown(reloaded.dispose);
      await reloaded.init(supportDirectory: directory, refreshRemote: false);
      expect(reloaded.activeAccountId, originalId);
      expect(reloaded.accounts, hasLength(2));
      await reloaded.selectAccount(newId);
      expect(
        reloaded.cookieJar.getCookiesMapForUrl('https://dnf.qq.com/')['skey'],
        'session-87654321',
      );
      expect(await reloaded.removeAccount(newId), isTrue);
      expect(reloaded.accounts.single.id, originalId);
    },
  );

  test(
    'switching accounts during a run keeps cookies, logs and history with the original account',
    () async {
      final originalId = controller.activeAccountId;
      expect((await _login(controller, '87654321', add: true)).ok, isTrue);
      final otherId = controller.activeAccountId;
      await controller.selectAccount(originalId);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final incoming = Completer<HttpRequest>();
      server.listen((request) => incoming.complete(request));
      controller.cookieJar.setCookie(
        const StoredCookie(
          name: 'mock_session',
          value: 'account-a',
          domain: '127.0.0.1',
        ),
      );
      await controller.upsertActivity(
        ActivityConfig(
          id: 'loopback',
          name: '隔离验证',
          createdAt: '',
          updatedAt: '',
          steps: [
            ActivityStep(
              id: 'step',
              name: '模拟执行',
              kind: StepKind.http,
              http: HttpStepConfig(
                url: 'http://127.0.0.1:${server.port}/',
                method: 'GET',
              ),
            ),
          ],
        ),
      );

      final run = controller.runSingle('loopback');
      final request = await incoming.future.timeout(const Duration(seconds: 5));
      expect(
        request.cookies.singleWhere((c) => c.name == 'mock_session').value,
        'account-a',
      );
      await controller.selectAccount(otherId);
      expect(controller.isRunning, isFalse);
      expect(controller.runInProgress, isTrue);
      expect(controller.logs, isEmpty);
      request.response.write('{"iRet":0,"sMsg":"ok"}');
      await request.response.close();
      await run;

      expect(controller.history, isEmpty);
      expect(controller.logs, isEmpty);
      await controller.selectAccount(originalId);
      expect(controller.history.first.accountUin, '12345678');
      expect(controller.history.first.totalSteps, 1);
      expect(controller.logs, isNotEmpty);
    },
  );

  test(
    'silent helper refresh stays with its original account and rejects another QQ',
    () async {
      final original = controller.currentAccount;
      expect((await _login(controller, '87654321', add: true)).ok, isTrue);
      final otherId = controller.activeAccountId;
      const expiredHelper = DnfHelperCredentials(
        userId: 'helper-a',
        token: 'expired-a',
        uin: '12345678',
        openid: 'mock-openid-a',
        accessToken: 'mock-access-a',
      );
      await controller.configStore.updateAccount(
        original.copyWith(helperAuth: expiredHelper),
      );

      final refreshing = Completer<HttpRequest>();
      handleHelperLogin = (request) async {
        refreshing.complete(request);
      };
      await controller.selectAccount(original.id);
      final refresh = controller.refreshAuth();
      final request = await refreshing.future.timeout(
        const Duration(seconds: 5),
      );
      final form = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      expect(form['openid'], 'mock-openid-a');
      await controller.selectAccount(otherId);
      request.response.write(
        jsonEncode({
          'returnCode': 0,
          'data': {
            'userId': 'helper-a',
            'token': 'refreshed-a',
            'uin': '12345678',
          },
        }),
      );
      await request.response.close();
      await refresh;
      expect(controller.activeAccountId, otherId);
      expect(controller.currentAccount.helperAuth, isNull);
      expect(controller.accountAuth(original.id)?.hasHelperAuth, isTrue);
      expect(
        controller.configStore.getAccount(original.id).helperAuth?.token,
        'refreshed-a',
      );

      await controller.configStore.updateAccount(
        original.copyWith(helperAuth: expiredHelper),
      );
      handleHelperLogin = (request) async {
        await request.drain<void>();
        request.response.write(
          jsonEncode({
            'returnCode': 0,
            'data': {
              'userId': 'helper-b',
              'token': 'wrong-account',
              'uin': '87654321',
            },
          }),
        );
        await request.response.close();
      };
      await controller.selectAccount(original.id);
      await controller.refreshAuth();
      expect(controller.auth?.isHelperExpired, isTrue);
      expect(controller.currentAccount.helperAuth?.token, 'expired-a');
      expect(controller.configStore.getAccount(otherId).helperAuth, isNull);
    },
  );

  test(
    'local schedule runs each signed-in account once at 23:00 Beijing time',
    () async {
      final originalId = controller.activeAccountId;
      controller.cookieJar.setCookie(
        const StoredCookie(
          name: 'mock_session',
          value: 'account-a',
          domain: '127.0.0.1',
        ),
      );
      await controller.cookieJar.save();
      await HttpOverrides.runWithHttpOverrides(() async {
        expect((await _login(controller, '87654321', add: true)).ok, isTrue);
        controller.cookieJar.setCookie(
          const StoredCookie(
            name: 'mock_session',
            value: 'account-b',
            domain: '127.0.0.1',
          ),
        );
        await controller.cookieJar.save();
        final secondId = controller.activeAccountId;
        expect((await _login(controller, '12349876', add: true)).ok, isTrue);
        await controller.logout();
        await controller.selectAccount(secondId);
      }, network);
      final selectedId = controller.activeAccountId;

      final received = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        received.add(
          request.cookies
                  .where((cookie) => cookie.name == 'mock_session')
                  .firstOrNull
                  ?.value ??
              'missing',
        );
        request.response.write('{"iRet":0,"sMsg":"ok"}');
        await request.response.close();
      });
      await controller.upsertActivity(
        ActivityConfig(
          id: 'scheduled-loopback',
          name: '模拟定时领取',
          createdAt: '',
          updatedAt: '',
          steps: [
            ActivityStep(
              id: 'request',
              name: '模拟请求',
              kind: StepKind.http,
              http: HttpStepConfig(
                url: 'http://127.0.0.1:${server.port}/',
                method: 'GET',
              ),
            ),
          ],
        ),
      );
      await controller.updateSettings(
        (settings) => settings.copyWith(dailyClaimEnabled: true),
      );
      await controller.checkDailyClaims();
      expect(received, isEmpty);

      now = DateTime.utc(2026, 12, 17, 15);
      await controller.checkDailyClaims();
      expect(received, ['account-a', 'account-b']);
      expect(controller.activeAccountId, selectedId);
      expect(
        controller.configStore.getHistory(originalId).first.accountUin,
        '12345678',
      );
      expect(controller.history.single.accountUin, '87654321');

      await controller.checkDailyClaims();
      now = DateTime.utc(2026, 12, 17, 14, 59);
      final reloaded = AppController(now: () => now);
      addTearDown(reloaded.dispose);
      await reloaded.init(supportDirectory: directory, refreshRemote: false);
      now = DateTime.utc(2026, 12, 17, 15);
      await reloaded.checkDailyClaims();
      expect(received, ['account-a', 'account-b']);
      expect(reloaded.settings.dailyClaimEnabled, isTrue);
      expect(
        reloaded.configStore.dailyClaimPending(originalId, '2026-12-17'),
        isFalse,
      );
      expect(
        reloaded.configStore.dailyClaimPending(originalId, '2026-12-18'),
        isTrue,
      );
      // Editing the time on a day already reserved must not execute twice.
      await reloaded.updateSettings(
        (settings) => settings.copyWith(dailyClaimTimeSeconds: 23 * 3600 + 1),
      );
      now = DateTime.utc(2026, 12, 17, 15, 0, 1);
      await reloaded.checkDailyClaims();
      expect(received, ['account-a', 'account-b']);
      expect(reloaded.settings.dailyClaimTimeLabel, '23:00:01');

      now = DateTime.utc(2026, 12, 18, 15);
      await reloaded.checkDailyClaims();
      expect(received, ['account-a', 'account-b']);
      now = DateTime.utc(2026, 12, 18, 15, 0, 1);
      await reloaded.checkDailyClaims();
      expect(received, ['account-a', 'account-b', 'account-a', 'account-b']);
    },
  );

  test(
    'binding uses both saved account sessions and preserves the selected account',
    () async {
      final firstId = controller.activeAccountId;
      expect((await _login(controller, '87654321', add: true)).ok, isTrue);
      final secondId = controller.activeAccountId;
      for (final account in controller.accounts) {
        final qq = account.uin!;
        await controller.configStore.updateAccount(
          account.copyWith(
            roleId: 'role-$qq',
            helperAuth: DnfHelperCredentials(
              userId: 'helper-$qq',
              token: 'token-$qq',
              uin: qq,
              uniqueRoleId: 'unique-$qq',
            ),
          ),
        );
      }
      var bound = false;
      final mutations = <String>[];
      Completer<void>? holdFirstQuery;
      final firstQueryReceived = Completer<void>();
      handleChronicle = (request) async {
        final fields = Uri.splitQueryString(
          await utf8.decoder.bind(request).join(),
        );
        final qq = fields['uin']!;
        final other = qq == '12345678' ? '87654321' : '12345678';
        expect(fields['token'], 'token-$qq');
        expect(fields['userId'], 'helper-$qq');
        if (qq == '12345678' &&
            request.uri.path == '/yoyo/dnf/getusertasklist' &&
            holdFirstQuery != null) {
          final gate = holdFirstQuery!;
          holdFirstQuery = null;
          firstQueryReceived.complete();
          await gate.future;
        }
        final Map<String, dynamic> response;
        switch (request.uri.path) {
          case '/yoyo/dnf/getcheatguardbinding':
            response = {
              'returnCode': 0,
              'data': {'is_allow_enter': true, 'encodeUserId': 'invite-$qq'},
            };
          case '/yoyo/dnf/binduserpartner':
            expect(fields['pEncodeUserId'], 'invite-87654321');
            expect(qq, '12345678');
            expect(controller.accountBusy, isTrue);
            mutations.add(qq);
            bound = true;
            response = {'result': 0};
          default:
            response = {
              'returnCode': 0,
              'data': {
                'hasPartner': bound,
                if (bound) 'pEncodeUserId': 'invite-$other',
                if (bound) 'pUserId': 'helper-$other',
                if (bound) 'pNickname': '搭档-$other',
              },
            };
        }
        request.response.write(jsonEncode(response));
        await request.response.close();
      };
      final before = await Future.wait([
        controller.loadSavedChroniclePartner(firstId),
        controller.loadSavedChroniclePartner(secondId),
      ]);
      expect(before.length, 2);
      expect(before.every((row) => row.info?.hasPartner == false), isTrue);
      expect(mutations, isEmpty);
      final queryGate = Completer<void>();
      holdFirstQuery = queryGate;
      await controller.selectAccount(firstId);
      final firstQuery = controller.loadSavedChroniclePartner(firstId);
      try {
        await firstQueryReceived.future.timeout(const Duration(seconds: 5));
        await controller.selectAccount(secondId);
        expect(controller.activeAccountId, secondId);
      } finally {
        queryGate.complete();
      }
      final delayed = await firstQuery;
      expect(delayed.account.id, firstId);
      expect(delayed.info?.hasPartner, isFalse);
      expect(controller.activeAccountId, secondId);
      final previousRevision = controller.chroniclePartnerRevision;
      final result = await controller.bindSavedChroniclePartners(
        firstId,
        secondId,
      );
      expect(result.ok, isTrue, reason: result.message);
      expect(controller.activeAccountId, secondId);
      expect(controller.accountBusy, isFalse);
      expect(mutations, ['12345678']);
      expect(
        controller.chroniclePartnerRevision,
        greaterThan(previousRevision),
      );
      final after = await Future.wait([
        controller.loadSavedChroniclePartner(firstId),
        controller.loadSavedChroniclePartner(secondId),
      ]);
      expect(after.length, 2);
      expect(after.every((row) => row.info?.hasPartner == true), isTrue);
      expect(
        after
            .firstWhere((row) => row.account.id == firstId)
            .info
            ?.partnerUserId,
        'helper-87654321',
      );
      expect(
        after
            .firstWhere((row) => row.account.id == secondId)
            .info
            ?.partnerNickname,
        '搭档-12345678',
      );
      expect(controller.activeAccountId, secondId);
      expect(mutations, ['12345678']);
      await controller.logout();
      final afterLogout = await Future.wait([
        controller.loadSavedChroniclePartner(firstId),
        controller.loadSavedChroniclePartner(secondId),
      ]);
      final loggedOut = afterLogout.firstWhere(
        (row) => row.account.id == secondId,
      );
      expect(loggedOut.info, isNull);
      expect(loggedOut.message, contains('尚未登录'));
      expect(
        afterLogout
            .firstWhere((row) => row.account.id == firstId)
            .info
            ?.hasPartner,
        isTrue,
      );
    },
  );

  testWidgets('account picker is reachable on desktop and mobile', (
    tester,
  ) async {
    await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        expect((await _login(controller, '87654321', add: true)).ok, isTrue);
        await controller.selectAccount(controller.accounts.first.id);
        for (final account in controller.accounts) {
          await controller.configStore.updateAccount(
            account.copyWith(
              helperAuth: DnfHelperCredentials(
                userId: 'helper-${account.uin}',
                token: 'mock-token',
                uniqueRoleId: 'unique-${account.uin}',
              ),
            ),
          );
        }
      }, network),
    );
    var secondBound = false;
    handleChronicle = (request) async {
      final fields = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      final first = fields['userId'] == 'helper-12345678';
      request.response.write(
        jsonEncode({
          'returnCode': 0,
          'data': {
            'hasPartner': first || secondBound,
            'pUserId': first ? 'helper-87654321' : 'third-party',
            'pNickname': first ? '本地搭档' : '外部搭档',
          },
        }),
      );
      await request.response.close();
    };
    final partnerSection = find.byType(ChroniclePartnerDetails);
    Finder partnerText(String text) =>
        find.descendant(of: partnerSection, matching: find.text(text));
    Finder accountText(String text) => find.descendant(
      of: find.byType(AccountListPanel),
      matching: find.text(text),
    );
    Future<void> waitForPartner(String text) async {
      await tester.pump();
      for (var i = 0; i < 100 && partnerText(text).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(partnerText(text), findsOneWidget);
      await tester.pumpAndSettle();
    }

    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1180, 800);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AppShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试账号甲').first);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('QQ 87654321'), findsOneWidget);
    expect(find.text('添加账号'), findsOneWidget);
    await tester.tap(find.text('管理账号'));
    await waitForPartner('QQ 87654321');
    expect(partnerText('我的搭档'), findsOneWidget);
    expect(find.text('搭档列表'), findsNothing);
    expect(find.text('我的与设置'), findsOneWidget);
    await tester.tap(accountText('QQ 87654321'));
    await waitForPartner('尚未绑定搭档');
    expect(partnerText('未绑定'), findsOneWidget);
    secondBound = true;
    await tester.tap(find.byTooltip('刷新搭档').hitTestable());
    await waitForPartner('外部搭档');
    expect(partnerText('已绑定'), findsOneWidget);
    await tester.tap(accountText('测试账号甲'));
    await waitForPartner('QQ 87654321');
    expect(partnerText('外部搭档'), findsNothing);
    expect(find.text('移除账号'), findsOneWidget);
    final dailyClaim = find.text('每天自动领取').hitTestable();
    expect(dailyClaim, findsOneWidget);
    expect(tester.getTopLeft(dailyClaim).dy, lessThan(160));
    tester.view.physicalSize = const Size(390, 780);
    await waitForPartner('QQ 87654321');
    expect(dailyClaim, findsOneWidget);
    expect(tester.getTopLeft(dailyClaim).dy, lessThan(160));
    await tester.tap(find.text('23:00:00').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('设置定时领取时间'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<int>), findsNWidgets(3));
    await tester.tap(find.byType(DropdownButtonFormField<int>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('01').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .state<FormFieldState<int>>(
            find.byType(DropdownButtonFormField<int>).last,
          )
          .value,
      1,
    );
    await tester.tap(find.text('保存时间'));
    await tester.pumpAndSettle();
    // The dialog saves through actual file I/O. Flush the fake event loop
    // between real asynchronous file operations.
    for (
      var i = 0;
      i < 40 && controller.settings.dailyClaimTimeLabel != '23:00:01';
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
    expect(controller.settings.dailyClaimTimeLabel, '23:00:01');
    await tester.ensureVisible(find.text('切换账号（2）'));

    await tester.tap(find.text('切换账号（2）'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('QQ 87654321'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('编年搭档互绑'));
    await tester.pumpAndSettle();
    expect(find.text('编年有礼搭档互绑'), findsOneWidget);
    final partnerFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(DropdownButtonFormField<String>),
    );
    expect(partnerFields, findsNWidgets(2));
    await tester.tap(partnerFields.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('QQ 87654321').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '确认绑定'))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });
}

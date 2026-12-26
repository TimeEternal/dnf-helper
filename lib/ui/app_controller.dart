import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/services/activity_runner.dart';
import '../data/services/auth_service.dart';
import '../data/services/builtin_activities.dart';
import '../data/services/cloud_sync_service.dart';
import '../data/services/config_store.dart';
import '../data/services/cookie_jar_store.dart';
import '../data/services/direct_http_client.dart';
import '../data/services/file_logger.dart';
import '../data/services/gtk_utils.dart';
import '../data/services/request_analyzer.dart';
import '../data/services/server_role_service.dart';
import '../domain/models/account_models.dart';
import '../domain/models/activity_models.dart';
import '../domain/models/run_models.dart';

const _uuid = Uuid();

class _AccountSession {
  _AccountSession({
    required this.id,
    required this.cookieJar,
    required this.logger,
    required ConfigStore store,
  }) {
    client = DirectHttpClient(cookieJar: cookieJar);
    authService = AuthService(
      readAccount: () => store.getAccount(id),
      writeAccount: store.updateAccount,
      cookieJar: cookieJar,
      httpClient: client,
      logger: logger,
    );
    gameData = DnfGameDataService(httpClient: client, cookieJar: cookieJar);
  }

  final String id;
  final CookieJarStore cookieJar;
  final FileLogger logger;
  late final DirectHttpClient client;
  late final AuthService authService;
  late final DnfGameDataService gameData;
  AuthSnapshot? auth;
  Future<void>? refreshingAuth;
  final logs = <RunLogEvent>[];
  int completedSteps = 0;
  int totalSteps = 0;
  String currentActivityName = '';
  String? cloudStatusMessage;
}

class AccountLogin {
  AccountLogin({
    required this.original,
    required this.addAccount,
    required this.webPortal,
  }) {
    account = _blankAccount;
    client = DirectHttpClient(cookieJar: cookieJar);
    auth = AuthService(
      readAccount: () => account,
      writeAccount: (profile) async => account = profile,
      cookieJar: cookieJar,
      httpClient: client,
    );
  }

  final AccountProfile original;
  final bool addAccount;
  final bool webPortal;
  final CookieJarStore cookieJar = CookieJarStore();
  late AccountProfile account;
  late final DirectHttpClient client;
  late final AuthService auth;

  AccountProfile get _blankAccount => AccountProfile(
    id: original.id,
    label: original.label,
    partition: original.partition,
  );

  Future<void> reset() async {
    account = _blankAccount;
    await cookieJar.clear();
  }
}

class AppController extends ChangeNotifier {
  AppController({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  late final ConfigStore configStore;
  late final CloudSyncService cloudSyncService;
  late final String _supportPath;
  final _sessions = <String, _AccountSession>{};
  late _AccountSession _active;
  AccountLogin? _login;
  bool _changingAccount = false;
  int _roleRequest = 0;
  int _scanRequest = 0;
  bool _disposed = false;
  bool _refreshRemote = true;
  bool get accountBusy => _changingAccount || _login != null;

  String get activeAccountId => _active.id;
  AccountProfile get currentAccount => configStore.getAccount(activeAccountId);
  List<AccountProfile> get accounts => configStore.accounts;
  AuthSnapshot? accountAuth(String id) => _sessions[id]?.auth;
  AuthSnapshot? get auth => _active.auth;
  CookieJarStore get cookieJar => _active.cookieJar;

  bool _initialized = false;
  bool get initialized => _initialized;

  String dataPath = '';
  List<ActivityConfig> activities = const [];
  AppSettings get settings => configStore.getSettings(activeAccountId);
  List<RunSummary> get history => configStore.getHistory(activeAccountId);

  // Execution state
  _AccountSession? _running;
  bool get isRunning => identical(_running, _active);
  bool get runInProgress => _running != null || _checkingDailyClaims;
  String? get runningAccountName => _running == null
      ? null
      : configStore.getAccount(_running!.id).displayName;
  int get completedSteps => _active.completedSteps;
  int get totalSteps => _active.totalSteps;
  String get currentActivityName => _active.currentActivityName;
  List<RunLogEvent> get logs => _active.logs;
  RunSummary? get latestSummary => history.firstOrNull;
  CancelToken? _cancelToken;

  Timer? _dailyClaimTimer;
  Timer? _expiryTimer;
  bool _checkingDailyClaims = false;
  String? _dailyClaimAccountId;
  String? _checkedDate;
  final _checkedAccounts = <String>{};

  bool _accountInUse(String id) =>
      _running?.id == id || _dailyClaimAccountId == id;
  DateTime get currentTime => _now();
  DateTime get _beijingTime => _now().toUtc().add(const Duration(hours: 8));

  // Cloud hosting state
  final _cloudBusy = <String>{};
  bool get cloudHostingBusy => _cloudBusy.contains(activeAccountId);
  String? get cloudStatusMessage => _active.cloudStatusMessage;
  final List<CapturedRequest> capturedRequests = [];

  // Server & role selection state
  List<DnfRegionGroup> regions = const [];
  bool loadingServers = false;
  String? serverError;
  List<DnfRoleInfo> roles = const [];
  bool loadingRoles = false;
  String? roleMessage;
  String? roleRawPreview;
  bool scanningServers = false;
  int scanDone = 0;
  int scanTotal = 0;
  String? scanMessage;
  List<DnfDiscoveredAreaRoles> discoveredAreas = const [];

  ThemeMode get themeMode =>
      switch (_initialized ? settings.themeMode : 'light') {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };

  Future<void> init({
    Directory? supportDirectory,
    bool refreshRemote = true,
  }) async {
    if (_initialized) return;
    _refreshRemote = refreshRemote;
    final dir = supportDirectory ?? await getApplicationSupportDirectory();
    final sep = Platform.pathSeparator;
    _supportPath = dir.path;
    dataPath = '${dir.path}${sep}dnf-helper-data.json';

    configStore = ConfigStore(filePath: dataPath, now: _now);
    await configStore.init();
    _active = await _sessionFor(configStore.activeAccountId);
    cloudSyncService = CloudSyncService();

    activities = configStore.getActivities();

    _initialized = true;
    _armExpiryTimer();
    _updateDailyClaimSchedule();
    notifyListeners();

    // Non-blocking background checks & automatic server activity distribution
    if (_refreshRemote) unawaited(_refreshActivitiesFromServerSilently());
    await refreshAuth();
    if (_refreshRemote) await loadServers();
  }

  Future<_AccountSession> _sessionFor(String id) async {
    final cached = _sessions[id];
    if (cached != null) return cached;
    final sep = Platform.pathSeparator;
    final dir = id == configStore.legacyCookieAccountId
        ? _supportPath
        : '$_supportPath${sep}accounts$sep$id';
    final session = _AccountSession(
      id: id,
      store: configStore,
      cookieJar: CookieJarStore(filePath: '$dir${sep}cookies.json'),
      logger: FileLogger(logDirPath: '$dir${sep}logs'),
    );
    await session.cookieJar.load();
    final opened = _sessions[id];
    if (opened != null) {
      session.client.close();
      return opened;
    }
    return _sessions[id] = session;
  }

  Future<void> _refreshActivitiesFromServerSilently() async {
    final session = _active;
    final url = settings.cloudServerUrl.trim();
    if (url.isEmpty) return;
    final res = await cloudSyncService.fetchCloudActivities(
      url,
      apiKey: settings.cloudApiKey,
    );
    if (identical(session, _active) && res.ok && res.activities.isNotEmpty) {
      activities = await configStore.applyCloudActivities(res.activities);
      _armExpiryTimer();
      notifyListeners();
    }
  }

  Future<void> selectAccount(String id) async {
    if (accountBusy ||
        activeAccountId == id ||
        !accounts.any((a) => a.id == id)) {
      return;
    }
    _changingAccount = true;
    notifyListeners();
    try {
      final session = await _sessionFor(id);
      await configStore.selectAccount(id);
      _activate(session);
    } finally {
      _changingAccount = false;
      notifyListeners();
    }
    unawaited(refreshAuth());
    if (_refreshRemote) unawaited(_refreshActivitiesFromServerSilently());
  }

  void _activate(_AccountSession session) {
    if (!identical(session, _active)) capturedRequests.clear();
    _active = session;
    _resetRoles();
  }

  void _resetRoles() {
    _roleRequest++;
    _scanRequest++;
    roles = const [];
    loadingRoles = false;
    roleMessage = null;
    roleRawPreview = null;
    scanningServers = false;
    scanDone = 0;
    scanTotal = 0;
    scanMessage = null;
    discoveredAreas = const [];
  }

  AccountProfile _newProfile() {
    final id = _uuid.v4();
    return AccountProfile(
      id: id,
      label: '未登录 QQ',
      partition: 'persist:dnf-account-$id',
    );
  }

  Future<bool> removeAccount(String id) async {
    if (accountBusy ||
        _accountInUse(id) ||
        _cloudBusy.contains(id) ||
        !accounts.any((a) => a.id == id)) {
      return false;
    }
    _changingAccount = true;
    notifyListeners();
    try {
      final previous = await _sessionFor(id);
      await previous.refreshingAuth;
      final savedCookies = previous.cookieJar.getAllCookies();
      await previous.cookieJar.clear();
      try {
        await configStore.removeAccount(id, replacement: _newProfile());
      } catch (_) {
        await previous.cookieJar.replaceCookies(savedCookies);
        rethrow;
      }
      final next = await _sessionFor(configStore.activeAccountId);
      _activate(next);
      _sessions.remove(id)?.client.close();
      await previous.logger.clear();
    } finally {
      _changingAccount = false;
      notifyListeners();
    }
    unawaited(refreshAuth());
    return true;
  }

  AccountLogin? beginLogin({
    required bool addAccount,
    required bool webPortal,
  }) {
    if (accountBusy ||
        (_accountInUse(activeAccountId) && !addAccount) ||
        cloudHostingBusy) {
      return null;
    }
    final attempt = AccountLogin(
      original: addAccount ? _newProfile() : currentAccount,
      addAccount: addAccount,
      webPortal: webPortal,
    );
    _login = attempt;
    notifyListeners();
    return attempt;
  }

  void endLogin(AccountLogin attempt) {
    if (!identical(_login, attempt)) return;
    _login = null;
    attempt.client.close();
    notifyListeners();
  }

  static String? _qq(AccountProfile account) =>
      normalizeUin(account.helperAuth?.uin) ?? normalizeUin(account.uin);

  static String? _helperId(AccountProfile account) =>
      account.helperAuth?.userId ?? account.helperIdentity;

  static bool _sameIdentity(AccountProfile left, AccountProfile right) {
    final leftQq = _qq(left);
    final rightQq = _qq(right);
    if (leftQq != null && rightQq != null) return leftQq == rightQq;
    final helperId = _helperId(left);
    return helperId?.isNotEmpty == true && helperId == _helperId(right);
  }

  static Set<String> _cookieIdentities(CookieJarStore jar) => {
    for (final cookie in jar.getAllCookies())
      if (const {'p_uin', 'uin', 'pt2gguin'}.contains(cookie.name) &&
          (cookie.domain == 'qq.com' || cookie.domain.endsWith('.qq.com')))
        if (normalizeUin(cookie.value) case final String qq) qq,
  };

  Future<({bool ok, String message})> finishLogin(
    AccountLogin attempt, {
    OAuthTokenFragment? fragment,
  }) async {
    if (!identical(_login, attempt)) return (ok: false, message: '请重新打开登录页');
    if (fragment != null) {
      final result = await attempt.auth.exchangeForHelperCredentials(fragment);
      if (!result.ok) return (ok: false, message: result.message);
    }
    final snapshot = await attempt.auth.getAuthSnapshot();
    final incoming = snapshot.account;
    final observed = _cookieIdentities(attempt.cookieJar);
    if (_qq(incoming) case final String qq) observed.add(qq);
    if (observed.length > 1) {
      return (ok: false, message: '检测到多个 QQ 的登录信息，请重新扫码确认账号');
    }
    if (!snapshot.loggedIn &&
        (fragment == null ||
            !snapshot.hasStoredHelperCreds ||
            snapshot.isHelperExpired)) {
      return (ok: false, message: '请先在页面中完成 QQ 登录，再同步');
    }

    final expected = attempt.original;
    final existingOpenId = _active.authService.getQcCredentials()?.openid;
    final browserOpenId = attempt.auth.getQcCredentials()?.openid;
    final browserMatches =
        existingOpenId != null && browserOpenId == existingOpenId;
    final knownAccount =
        _qq(expected) != null ||
        _helperId(expected) != null ||
        existingOpenId != null;
    if (!attempt.addAccount &&
        knownAccount &&
        !_sameIdentity(expected, incoming) &&
        !(attempt.webPortal &&
            browserMatches &&
            (_qq(expected) == null || observed.isEmpty))) {
      return (ok: false, message: '请登录当前账号对应的 QQ。另一个 QQ 可通过「添加账号」登录');
    }
    if (attempt.addAccount &&
        _qq(incoming) == null &&
        _helperId(incoming) == null) {
      return (ok: false, message: '未能确认 QQ 账号，请使用「QQ 一码双登」重试');
    }

    final duplicate = accounts
        .where((account) => _sameIdentity(account, incoming))
        .firstOrNull;
    final blank =
        accounts.length == 1 &&
        currentAccount.lastLoginAt == null &&
        _qq(currentAccount) == null &&
        _helperId(currentAccount) == null &&
        cookieJar.count == 0;
    final target =
        duplicate ?? (attempt.addAccount && blank ? currentAccount : expected);
    if (_accountInUse(target.id) || _cloudBusy.contains(target.id)) {
      return (ok: false, message: '该账号正在执行，请完成后再更新登录');
    }
    final session = await _sessionFor(target.id);
    await session.refreshingAuth;
    final previousHelper = target.helperAuth;
    var helper = incoming.helperAuth ?? previousHelper;
    if (target.roleId.isNotEmpty &&
        previousHelper?.uniqueRoleId.isNotEmpty == true) {
      helper = helper?.copyWith(uniqueRoleId: previousHelper!.uniqueRoleId);
    }
    final updated = target.copyWith(
      uin: _qq(incoming) ?? target.uin ?? incoming.uin,
      nickname: incoming.nickname ?? target.nickname,
      avatarUrl: incoming.avatarUrl ?? target.avatarUrl,
      lastLoginAt: incoming.lastLoginAt ?? DateTime.now().toIso8601String(),
      helperIdentity: _helperId(incoming) ?? _helperId(target),
      helperAuth: helper,
    );
    final previousCookies = session.cookieJar.getAllCookies();
    final cookies = attempt.cookieJar.getAllCookies();
    final merged = attempt.webPortal
        ? [...previousCookies, ...cookies]
        : cookies;
    await session.cookieJar.replaceCookies(merged);
    try {
      await configStore.saveLogin(updated);
    } catch (_) {
      await session.cookieJar.replaceCookies(previousCookies);
      rethrow;
    }
    session.auth = snapshot.withAccount(
      updated,
      cookieCount: session.cookieJar.count,
    );
    _checkedAccounts.remove(session.id);
    _activate(session);
    notifyListeners();
    return (
      ok: true,
      message: attempt.addAccount
          ? (duplicate == null
                ? '已添加并切换到 ${updated.displayName}'
                : '已更新 ${updated.displayName} 的登录状态')
          : (snapshot.loggedIn
                ? '已更新 ${updated.displayName} 的登录状态'
                : '已保存助手登录凭据，请在线检测登录状态'),
    );
  }

  Future<void> refreshAuth() {
    final session = _active;
    if (accountBusy || _accountInUse(session.id)) return Future.value();
    return session.refreshingAuth ??= _refreshSessionAuth(session);
  }

  Future<void> _refreshSessionAuth(_AccountSession session) async {
    try {
      session.auth = await session.authService.getAuthSnapshot();
    } catch (_) {
      // Retain the last known snapshot if the connection is interrupted.
    } finally {
      session.refreshingAuth = null;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    final session = _active;
    if (accountBusy || _accountInUse(session.id) || cloudHostingBusy) return;
    _changingAccount = true;
    notifyListeners();
    try {
      await session.refreshingAuth;
      session.auth = await session.authService.logout();
      _resetRoles();
    } finally {
      _changingAccount = false;
      notifyListeners();
    }
  }

  Future<bool> updateAccount(
    AccountProfile Function(AccountProfile) update,
  ) async {
    if (accountBusy || _accountInUse(activeAccountId)) return false;
    final session = _active;
    _changingAccount = true;
    try {
      await session.refreshingAuth;
      final previous = configStore.getAccount(session.id);
      final saved = await configStore.updateAccount(update(previous));
      if (saved.helperAuth?.token != previous.helperAuth?.token ||
          saved.helperAuth?.userId != previous.helperAuth?.userId) {
        await (session.refreshingAuth ??= _refreshSessionAuth(session));
      } else {
        session.auth = session.auth?.withAccount(saved);
      }
      return true;
    } finally {
      _changingAccount = false;
      notifyListeners();
    }
  }

  Future<void> syncBrowserCookies(String id, CookieJarStore observedJar) async {
    if (id != activeAccountId || accountBusy || _accountInUse(id)) return;
    final session = _active;
    final observed = _cookieIdentities(observedJar);
    final expected = _qq(currentAccount);
    if (expected == null ||
        observed.length != 1 ||
        !observed.contains(expected)) {
      return;
    }
    final knownOpenIds = session.cookieJar
        .getAllCookies()
        .where((cookie) => cookie.name == 'openid')
        .map((cookie) => cookie.value)
        .toSet();
    final cookies = observedJar
        .getAllCookies()
        .where(
          (cookie) =>
              cookie.domain == 'qq.com' || cookie.domain.endsWith('.qq.com'),
        )
        .toList();
    if (cookies.any(
      (cookie) =>
          cookie.name == 'openid' && !knownOpenIds.contains(cookie.value),
    )) {
      return;
    }
    session.cookieJar.setCookies(cookies);
    await session.cookieJar.save();
  }

  Future<void> updateSettings(AppSettings Function(AppSettings) change) async {
    final wasScheduled = settings.dailyClaimEnabled;
    await configStore.updateSettings(change);
    if (wasScheduled != settings.dailyClaimEnabled) _updateDailyClaimSchedule();
    notifyListeners();
  }

  Future<void> toggleThemeMode() => updateSettings(
    (settings) => settings.copyWith(
      themeMode: switch (settings.themeMode) {
        'light' => 'dark',
        'dark' => 'system',
        _ => 'light',
      },
    ),
  );

  // ---- Cloud Hosting ----

  Future<({bool ok, String message})> saveCloudServerConfig({
    required String serverUrl,
    required String apiKey,
    required String iyuuToken,
  }) => _withCloudAction(serverUrl, apiKey, (
    session,
    cleanUrl,
    cleanKey,
  ) async {
    await configStore.updateCloudSettings(
      session.id,
      (current) => current.copyWith(
        cloudServerUrl: cleanUrl,
        cloudApiKey: cleanKey,
        cloudIyuuToken: iyuuToken.trim(),
        cloudHosted:
            current.cloudServerUrl == cleanUrl &&
            current.cloudApiKey == cleanKey &&
            current.cloudHosted,
      ),
    );
    final result = await cloudSyncService.fetchCloudActivities(
      cleanUrl,
      apiKey: cleanKey,
    );
    if (identical(session, _active) &&
        result.ok &&
        result.activities.isNotEmpty) {
      activities = await configStore.applyCloudActivities(result.activities);
      _armExpiryTimer();
      return (
        ok: true,
        message: '服务器设置已保存，并已拉取最新 ${activities.length} 项活动规则',
      );
    }
    return (ok: true, message: '服务器设置已保存（活动规则暂用本地缓存）');
  });

  Future<({bool ok, String message})> startCloudHosting({
    String? serverUrl,
    String? apiKey,
    String? iyuuToken,
  }) {
    final config = settings;
    return _withCloudAction(serverUrl, apiKey, (session, url, key) async {
      final token = (iyuuToken ?? config.cloudIyuuToken).trim();
      session.cloudStatusMessage = '正在在线检测本地登录态并准备同步...';
      notifyListeners();
      await (session.refreshingAuth ??= _refreshSessionAuth(session));
      final snapshot = session.auth;
      if (snapshot?.hasAnyExpired == true) {
        final which = snapshot!.isWebExpired && snapshot.isHelperExpired
            ? '官网/心悦与 DNF 助手'
            : (snapshot.isWebExpired ? '官网/心悦' : 'DNF 助手');
        return (ok: false, message: '检测到$which登录态已过期，请先重新「QQ 一码双登」后再同步到云端');
      }
      if (snapshot?.loggedIn != true && snapshot?.hasHelperAuth != true) {
        return (ok: false, message: '请先点击「QQ 一码双登」登录后再启动云端托管');
      }
      final account = configStore.getAccount(session.id);
      final cookies = session.cookieJar.exportCookiesJson();
      session.cloudStatusMessage = '正在上传凭据并启动云端定时托管...';
      notifyListeners();
      await configStore.updateCloudSettings(
        session.id,
        (current) => current.copyWith(
          cloudServerUrl: url,
          cloudApiKey: key,
          cloudIyuuToken: token,
          cloudHosted:
              current.cloudServerUrl == url &&
              current.cloudApiKey == key &&
              current.cloudHosted,
        ),
      );
      final rules = await cloudSyncService.fetchCloudActivities(
        url,
        apiKey: key,
      );
      if (identical(session, _active) &&
          rules.ok &&
          rules.activities.isNotEmpty) {
        activities = await configStore.applyCloudActivities(rules.activities);
        _armExpiryTimer();
      }
      final result = await cloudSyncService.syncHostingAccount(
        serverUrl: url,
        apiKey: key,
        account: account,
        cookies: cookies,
        iyuuToken: token,
      );
      if (result.ok) {
        await configStore.updateCloudSettings(
          session.id,
          (current) => current.copyWith(cloudHosted: true),
        );
      }
      return (ok: result.ok, message: result.message);
    });
  }

  Future<({bool ok, String message})> stopCloudHosting({
    String? serverUrl,
    String? apiKey,
  }) => _withCloudAction(serverUrl, apiKey, (session, url, key) async {
    final account = configStore.getAccount(session.id);
    final uin = _qq(account);
    if (uin == null) {
      await configStore.updateCloudSettings(
        session.id,
        (current) => current.copyWith(cloudHosted: false),
      );
      return (ok: false, message: '当前账号缺少 QQ 号，已重置本地托管状态');
    }
    final result = await cloudSyncService.cancelHostingAccount(
      serverUrl: url,
      apiKey: key,
      uin: uin,
    );
    if (result.ok) {
      await configStore.updateCloudSettings(
        session.id,
        (current) => current.copyWith(cloudHosted: false),
      );
    }
    return result;
  });

  Future<({bool ok, String message})> triggerCloudRun({
    String? serverUrl,
    String? apiKey,
  }) => _withCloudAction(serverUrl, apiKey, (session, url, key) {
    final uin = _qq(configStore.getAccount(session.id));
    if (uin == null) {
      return Future.value((ok: false, message: '请先确认当前账号的 QQ 号'));
    }
    return cloudSyncService.triggerCloudRun(
      serverUrl: url,
      apiKey: key,
      uin: uin,
    );
  });

  Future<({bool ok, String message})> _withCloudAction(
    String? serverUrl,
    String? apiKey,
    Future<({bool ok, String message})> Function(
      _AccountSession,
      String,
      String,
    )
    action,
  ) async {
    final session = _active;
    final cleanUrl = CloudSyncService.normalizeServerBaseUrl(
      serverUrl ?? settings.cloudServerUrl,
    );
    final cleanKey = (apiKey ?? settings.cloudApiKey).trim();
    if (cleanUrl.isEmpty || cleanKey.isEmpty) {
      return (ok: false, message: '请先填写服务器地址与 API Key');
    }
    if (accountBusy ||
        _accountInUse(session.id) ||
        !_cloudBusy.add(session.id)) {
      return (ok: false, message: '请等待当前账号操作完成');
    }
    notifyListeners();
    try {
      final result = await action(session, cleanUrl, cleanKey);
      session.cloudStatusMessage = result.message;
      return result;
    } finally {
      _cloudBusy.remove(session.id);
      notifyListeners();
    }
  }

  // ---- Activities ----

  void _armExpiryTimer() {
    _expiryTimer?.cancel();
    if (_disposed || !_initialized) return;
    DateTime? earliest;
    for (final activity in activities) {
      final expiry = activity.expiryUtc;
      if (expiry == null) continue;
      if (earliest == null || expiry.isBefore(earliest)) {
        earliest = expiry;
      }
    }
    if (earliest == null) return;
    final nowUtc = _now().toUtc();
    const maxTick = Duration(minutes: 15);
    final remaining = earliest.difference(nowUtc);
    final delay = remaining <= Duration.zero
        ? Duration.zero
        : (remaining < maxTick ? remaining : maxTick);
    _expiryTimer = Timer(delay, () => unawaited(purgeExpiredActivities()));
  }

  Future<List<ActivityConfig>> purgeExpiredActivities() async {
    if (_disposed || !_initialized) return const [];
    final res = await configStore.purgeExpiredActivities(now: _now());
    if (_disposed) return const [];
    final changed =
        res.removed.isNotEmpty || res.activities.length != activities.length;
    activities = res.activities;
    _armExpiryTimer();
    if (res.removed.isNotEmpty) {
      await _active.logger.logApp(
        'ACTIVITY_EXPIRY',
        '自动清理 ${res.removed.length} 个到期活动：${res.removed.map((a) => a.name).join('、')}',
      );
    }
    if (changed) notifyListeners();
    return res.removed;
  }

  Future<void> onAppResumed() async {
    await purgeExpiredActivities();
    await checkDailyClaims();
  }

  Future<({bool ok, String message})> saveExchangePriorities(
    String activityId,
    List<ExchangePriorityPref> prefs,
  ) async {
    final saved = await updateAccount(
      (acc) => acc.copyWith(
        exchangePriorities: {
          ...acc.exchangePriorities,
          activityId: prefs,
        },
      ),
    );
    if (!saved) {
      return (ok: false, message: '当前账号正在执行，请稍后再保存');
    }

    final cfg = settings;
    final cleanUrl = CloudSyncService.normalizeServerBaseUrl(cfg.cloudServerUrl);
    final cleanKey = cfg.cloudApiKey.trim();
    final uin = _qq(currentAccount);
    if (cfg.cloudHosted &&
        cleanUrl.isNotEmpty &&
        cleanKey.isNotEmpty &&
        uin != null) {
      final syncRes = await cloudSyncService.syncAccountExchangePriorities(
        serverUrl: cleanUrl,
        apiKey: cleanKey,
        uin: uin,
        exchangePriorities: currentAccount.exchangePriorities,
      );
      if (syncRes.ok) {
        return (ok: true, message: '已保存兑换优先级，并已自动同步到云服务器');
      }
      return (
        ok: true,
        message: '已保存到本地，但云端同步未成功（${syncRes.message}），稍后可在「我的」重新同步',
      );
    }
    return (ok: true, message: '已保存当前账号的截断式兑换优先级');
  }

  Future<void> toggleActivity(String id, bool enabled) async {
    activities = await configStore.toggleActivity(id, enabled);
    _armExpiryTimer();
    notifyListeners();
  }

  Future<void> upsertActivity(ActivityConfig activity) async {
    activities = await configStore.upsertActivity(activity);
    _armExpiryTimer();
    notifyListeners();
  }

  Future<void> deleteActivity(String id) async {
    activities = await configStore.deleteActivity(id);
    _armExpiryTimer();
    notifyListeners();
  }

  String exportActivitiesJson() => configStore.exportActivitiesJson();

  Future<({bool ok, String message})> importActivitiesJson(String raw) async {
    try {
      final decoded = jsonDecode(raw);
      final list = decoded is List
          ? decoded
          : (decoded is Map<String, dynamic> && decoded['activities'] is List
                ? decoded['activities'] as List
                : null);
      if (list == null) {
        return (ok: false, message: 'JSON 格式无效：需要活动数组或包含 activities 字段的对象');
      }
      final parsed = list
          .whereType<Map<String, dynamic>>()
          .map(ActivityConfig.fromJson)
          .where((a) => a.id.isNotEmpty && a.name.isNotEmpty)
          .toList();
      if (parsed.isEmpty) {
        return (ok: false, message: '未解析到有效活动配置');
      }
      final currentNow = _now();
      final builtinExpiries = {
        for (final b in createBuiltinActivities(currentNow.toIso8601String()))
          b.id: b.expiresAt,
      };
      var activeCount = 0;
      var expiredCount = 0;
      for (final item in parsed) {
        final effectiveExpiry =
            normalizeActivityExpiresAt(item.expiresAt) ??
            builtinExpiries[item.id] ??
            inferActivityExpiresAtFromName(
              item.name,
              referenceIso: item.createdAt.isNotEmpty
                  ? item.createdAt
                  : item.updatedAt,
              fallbackNow: currentNow,
            );
        if (isActivityExpiredAt(effectiveExpiry, currentNow)) {
          expiredCount++;
        } else {
          activeCount++;
        }
      }
      activities = await configStore.importActivities(parsed);
      _armExpiryTimer();
      notifyListeners();
      if (activeCount == 0) {
        return (ok: false, message: '导入的 $expiredCount 个活动均已过期，未保留');
      }
      final suffix = expiredCount > 0 ? '（已自动跳过 $expiredCount 个过期活动）' : '';
      return (ok: true, message: '成功导入 $activeCount 个活动$suffix');
    } catch (e) {
      return (ok: false, message: '导入解析失败：$e');
    }
  }

  // ---- Execution ----

  void _updateDailyClaimSchedule() {
    _armDailyClaimTimer();
    unawaited(checkDailyClaims());
  }

  void _armDailyClaimTimer() {
    _dailyClaimTimer?.cancel();
    if (_disposed || !_initialized || !settings.dailyClaimEnabled) return;
    const checkInterval = Duration(minutes: 1);
    final now = _beijingTime;
    final scheduledTime = DateTime.utc(now.year, now.month, now.day, 23);
    final untilStart = scheduledTime.difference(now);
    final delay = untilStart > Duration.zero && untilStart < checkInterval
        ? untilStart
        : checkInterval;
    _dailyClaimTimer = Timer(delay, _updateDailyClaimSchedule);
  }

  String? get _dueDailyClaimDate {
    final now = _beijingTime;
    return now.hour == 23 ? now.toIso8601String().substring(0, 10) : null;
  }

  Future<void> checkDailyClaims() async {
    if (_disposed ||
        !_initialized ||
        !settings.dailyClaimEnabled ||
        runInProgress ||
        accountBusy) {
      return;
    }
    final date = _dueDailyClaimDate;
    if (date == null) return;
    await purgeExpiredActivities();
    if (_disposed || runInProgress || accountBusy) return;
    final targets = activities;
    if (!targets.any(
      (activity) => activity.enabled && activity.enabledStepCount > 0,
    )) {
      return;
    }
    if (_checkedDate != date) {
      _checkedDate = date;
      _checkedAccounts.clear();
    }
    final pending = accounts
        .where(
          (account) =>
              !_checkedAccounts.contains(account.id) &&
              configStore.dailyClaimPending(account.id, date) &&
              !_cloudBusy.contains(account.id),
        )
        .toList();
    if (pending.isEmpty) return;

    _checkingDailyClaims = true;
    notifyListeners();
    try {
      for (final account in pending) {
        if (_disposed ||
            accountBusy ||
            !settings.dailyClaimEnabled ||
            _dueDailyClaimDate != date) {
          break;
        }
        if (!configStore.dailyClaimPending(account.id, date) ||
            _cloudBusy.contains(account.id)) {
          continue;
        }
        _dailyClaimAccountId = account.id;
        _AccountSession? session;
        try {
          session = await _sessionFor(account.id);
          if (_disposed) return;
          if (session.cookieJar.count == 0 &&
              configStore.getAccount(account.id).helperAuth?.isValid != true) {
            _checkedAccounts.add(account.id);
            continue;
          }
          await (session.refreshingAuth ??= _refreshSessionAuth(session));
          if (_disposed || accountBusy || _dueDailyClaimDate != date) break;
          if (session.auth?.loggedIn != true &&
              session.auth?.hasHelperAuth != true) {
            if (session.auth?.webState != ChannelAuthState.unknown &&
                session.auth?.helperState != ChannelAuthState.unknown &&
                session.auth != null) {
              _checkedAccounts.add(account.id);
            }
            continue;
          }
          if (!await configStore.reserveDailyClaim(account.id, date) ||
              _disposed) {
            continue;
          }
          await _runTargets(session, targets, scheduled: true);
        } catch (error) {
          await session?.logger.logApp(
            'DAILY_CLAIM',
            '23:00 定时领取失败（${error.runtimeType}）',
          );
        } finally {
          _dailyClaimAccountId = null;
        }
      }
    } finally {
      _checkingDailyClaims = false;
      notifyListeners();
    }
  }

  Future<void> runAll() async {
    if (runInProgress || accountBusy) return;
    await purgeExpiredActivities();
    if (_disposed || runInProgress || accountBusy) return;
    await _runTargets(_active, activities);
  }

  Future<void> runSingle(String activityId) async {
    if (runInProgress || accountBusy) return;
    await purgeExpiredActivities();
    if (_disposed || runInProgress || accountBusy) return;
    final target = activities.where((a) => a.id == activityId).toList();
    if (target.isEmpty) return;
    await _runTargets(_active, [target.first.copyWith(enabled: true)]);
  }

  Future<void> _runTargets(
    _AccountSession session,
    List<ActivityConfig> targets, {
    bool scheduled = false,
  }) async {
    final runSettings = configStore.getSettings(session.id);
    _running = session;
    session.completedSteps = 0;
    session.totalSteps = targets
        .where((a) => a.enabled)
        .fold(0, (acc, a) => acc + a.enabledStepCount);
    session.currentActivityName = '';
    session.logs.clear();
    _cancelToken = CancelToken();
    notifyListeners();

    var helperRefreshed = false;
    try {
      await session.refreshingAuth;
      final account = configStore.getAccount(session.id);
      await session.logger.startRunLog(
        scheduled ? '23:00 本地定时领取' : 'DNF Helper Run',
      );
      final summary = await runActivitiesBatch(
        account: account,
        activities: targets,
        settings: runSettings,
        fetcher: session.client.fetch,
        cookieResolver: CookieJarResolver(session.cookieJar),
        roleProvider: session.gameData.getRoles,
        now: _now(),
        onRefreshHelperAuth: () async {
          final refreshed = await session.authService
              .refreshHelperSessionSilently(configStore.getAccount(session.id));
          if (refreshed.ok) {
            helperRefreshed = true;
            return refreshed.account;
          }
          return null;
        },
        cancelToken: _cancelToken,
        onProgress: (done, total, actName) {
          session.completedSteps = done;
          session.totalSteps = total;
          session.currentActivityName = actName;
          if (identical(_active, session)) notifyListeners();
        },
        onLog: (event) {
          session.logs.add(event);
          if (session.logs.length > 600) {
            session.logs.removeRange(0, session.logs.length - 600);
          }
          session.logger.appendRunEvent(event);
          if (identical(_active, session)) notifyListeners();
        },
      );
      await configStore.appendHistory(summary, accountId: session.id);
      await session.logger.flush();
      if (summary.authExpired || helperRefreshed) {
        await (session.refreshingAuth ??= _refreshSessionAuth(session));
      }
    } finally {
      _running = null;
      _cancelToken = null;
      notifyListeners();
      if (!scheduled) unawaited(checkDailyClaims());
    }
  }

  void stopRun() {
    if (isRunning) _cancelToken?.cancel();
    notifyListeners();
  }

  void clearLogs() {
    logs.clear();
    notifyListeners();
  }

  // ---- Sniffer ----

  bool ingestRawCapture(Map<String, dynamic> payload) {
    final headers = <String, String>{};
    if (payload['headers'] is Map) {
      for (final e in (payload['headers'] as Map).entries) {
        headers[e.key.toString()] = e.value?.toString() ?? '';
      }
    }
    final captured = analyzeNetworkRequest(
      url: (payload['url'] ?? '').toString(),
      method: (payload['method'] ?? 'GET').toString(),
      headers: headers,
      postData: payload['postData']?.toString(),
      resourceType: payload['resourceType']?.toString(),
      statusCode: payload['statusCode'] is num
          ? (payload['statusCode'] as num).toInt()
          : null,
      responsePreview: (payload['responsePreview'] ?? '').toString(),
    );
    if (captured == null) return false;

    // Deduplicate identical recent captures
    final exists = capturedRequests.any((c) => c.summary == captured.summary);
    if (!exists) {
      capturedRequests.insert(0, captured);
      if (capturedRequests.length > 100) {
        capturedRequests.removeLast();
      }
      notifyListeners();
      return true;
    }
    return false;
  }

  void clearCapturedRequests() {
    capturedRequests.clear();
    notifyListeners();
  }

  Future<void> saveCapturedAsActivity({
    required String name,
    required String category,
    required String url,
    required List<CapturedRequest> selected,
    String? expiresAt,
  }) async {
    final now = _now().toIso8601String();
    final activity = ActivityConfig(
      id: 'captured-${_uuid.v4().substring(0, 8)}',
      name: name.trim().isEmpty ? '新采集活动' : name.trim(),
      description: '由内置活动采集器捕获生成（共 ${selected.length} 个步骤）',
      category: category,
      url: url,
      enabled: true,
      expiresAt: normalizeActivityExpiresAt(expiresAt),
      createdAt: now,
      updatedAt: now,
      steps: selected.map((c) => c.stepDraft).toList(),
    );
    await upsertActivity(activity);
  }

  Future<void> appendCapturedToActivity(
    String activityId,
    List<CapturedRequest> selected,
  ) async {
    final idx = activities.indexWhere((a) => a.id == activityId);
    if (idx < 0) return;
    final current = activities[idx];
    final next = current.copyWith(
      steps: [...current.steps, ...selected.map((c) => c.stepDraft)],
    );
    await upsertActivity(next);
  }

  // ---- Servers & Roles ----

  Future<void> loadServers({bool force = false}) async {
    loadingServers = true;
    serverError = null;
    notifyListeners();
    try {
      regions = await _active.gameData.getServers(forceRefresh: force);
      if (regions.isEmpty) {
        serverError = '拉取 DNF 官方区服列表为空，请点击刷新重试';
      }
    } catch (e) {
      serverError = '拉取区服列表失败：$e';
    } finally {
      loadingServers = false;
      notifyListeners();
    }
  }

  Future<void> loadRoles(String areaId) async {
    if (accountBusy) return;
    final session = _active;
    final request = ++_roleRequest;
    if (areaId.isEmpty) {
      roles = const [];
      loadingRoles = false;
      roleMessage = null;
      notifyListeners();
      return;
    }
    if (auth?.loggedIn != true) {
      roles = const [];
      loadingRoles = false;
      roleMessage = '请先完成 QQ 一码双登后再查询角色';
      notifyListeners();
      return;
    }
    loadingRoles = true;
    roleMessage = '正在查询该大区角色...';
    roleRawPreview = null;
    notifyListeners();
    try {
      final res = await session.gameData.getRoles(areaId);
      if (request != _roleRequest) return;
      roles = res.roles;
      roleMessage = res.message;
      roleRawPreview = res.roles.isEmpty ? res.rawPreview : null;
    } catch (e) {
      if (request == _roleRequest) {
        roles = const [];
        roleMessage = '查询角色失败：$e';
      }
    } finally {
      if (request == _roleRequest) {
        loadingRoles = false;
        notifyListeners();
      }
    }
  }

  Future<DnfRoleScanResult?> scanAllServers() async {
    if (accountBusy || auth?.loggedIn != true || scanningServers) return null;
    final session = _active;
    final request = ++_scanRequest;
    scanningServers = true;
    scanDone = 0;
    scanTotal = regions.fold(0, (acc, g) => acc + g.servers.length);
    scanMessage = '正在扫描全部 $scanTotal 个 DNF 端游区服...';
    discoveredAreas = const [];
    notifyListeners();
    try {
      final res = await session.gameData.scanServersForRoles(
        onProgress: (done, total) {
          if (request != _scanRequest || !identical(_active, session)) return;
          scanDone = done;
          scanTotal = total;
          notifyListeners();
        },
      );
      if (request != _scanRequest || !identical(_active, session)) return null;
      scanMessage = res.message;
      discoveredAreas = res.found;
      return res;
    } catch (e) {
      if (request == _scanRequest) scanMessage = '扫描失败：$e';
      return null;
    } finally {
      if (request == _scanRequest && identical(_active, session)) {
        scanningServers = false;
        notifyListeners();
      }
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _dailyClaimTimer?.cancel();
    _expiryTimer?.cancel();
    _cancelToken?.cancel();
    if (_initialized) {
      for (final session in _sessions.values) {
        session.client.close();
      }
      _login?.client.close();
      cloudSyncService.close();
    }
    super.dispose();
  }
}

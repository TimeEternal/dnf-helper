import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/services/activity_runner.dart';
import '../data/services/auth_service.dart';
import '../data/services/chronicle_engine.dart';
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

typedef SavedChroniclePartner = ({
  AccountProfile account,
  ChroniclePartnerInfo? info,
  String? message,
});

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
  Future<SavedChroniclePartner>? queryingPartner;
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
  int _chroniclePartnerRevision = 0;
  int get chroniclePartnerRevision => _chroniclePartnerRevision;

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
  bool _checkingDailyClaims = false;
  String? _dailyClaimAccountId;
  String? _checkedDate;
  final _checkedAccounts = <String>{};

  bool _accountInUse(String id) =>
      _running?.id == id || _dailyClaimAccountId == id;
  DateTime get _beijingTime => _now().toUtc().add(const Duration(hours: 8));

  DateTime _dailyClaimTime(DateTime beijingDay) => DateTime.utc(
    beijingDay.year,
    beijingDay.month,
    beijingDay.day,
  ).add(Duration(seconds: settings.dailyClaimTimeSeconds));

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

    configStore = ConfigStore(filePath: dataPath);
    await configStore.init();
    _active = await _sessionFor(configStore.activeAccountId);
    cloudSyncService = CloudSyncService();

    activities = configStore.getActivities();

    _initialized = true;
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
      await previous.queryingPartner;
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
    await session.queryingPartner;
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
    _chroniclePartnerRevision++;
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

  Future<ChroniclePartnerSession?> _prepareChroniclePartnerSession(
    String id,
  ) async {
    final session = await _sessionFor(id);
    await (session.refreshingAuth ??= _refreshSessionAuth(session));
    final account = configStore.getAccount(id);
    if (session.auth?.hasHelperAuth != true) return null;
    final dzhu = session.cookieJar.getCookiesMapForUrl('https://dzhu.qq.com/');
    final dnf = session.cookieJar.getCookiesMapForUrl('https://dnf.qq.com/');
    return ChroniclePartnerSession(
      account: account,
      fetcher: session.client.fetch,
      sessionOpenid: dzhu['appOpenid'] ?? dzhu['openid'] ?? dnf['openid'],
      sessionAccessToken:
          dzhu['accessToken'] ?? dzhu['access_token'] ?? dnf['access_token'],
    );
  }

  Future<SavedChroniclePartner> loadSavedChroniclePartner(String id) async {
    final account = configStore.getAccount(id);
    if (account.helperAuth?.isValid != true) {
      return (account: account, info: null, message: '尚未登录 DNF 助手');
    }
    if (accountBusy || _accountInUse(id) || _cloudBusy.contains(id)) {
      return (account: account, info: null, message: '当前账号有任务执行中，请稍后刷新');
    }
    final session = await _sessionFor(id);
    if (_disposed ||
        accountBusy ||
        _accountInUse(id) ||
        _cloudBusy.contains(id) ||
        !accounts.any((item) => item.id == id)) {
      return (account: account, info: null, message: '当前账号暂时无法查询，请稍后刷新');
    }
    return session.queryingPartner ??= _querySavedChroniclePartner(
      session,
      account,
    );
  }

  Future<SavedChroniclePartner> _querySavedChroniclePartner(
    _AccountSession session,
    AccountProfile account,
  ) async {
    try {
      final prepared = await _prepareChroniclePartnerSession(session.id);
      if (prepared == null) {
        return (
          account: configStore.getAccount(session.id),
          info: null,
          message: '请先刷新助手登录状态',
        );
      }
      final result = await prepared.queryPartner();
      return (
        account: prepared.account,
        info: result.info,
        message: result.message,
      );
    } catch (_) {
      return (account: account, info: null, message: '暂时无法查询，请稍后刷新');
    } finally {
      session.queryingPartner = null;
    }
  }

  Future<({bool ok, String message})> bindSavedChroniclePartners(
    String firstId,
    String secondId,
  ) async {
    if (accountBusy ||
        runInProgress ||
        _cloudBusy.contains(firstId) ||
        _cloudBusy.contains(secondId)) {
      return (ok: false, message: '请等待当前任务结束后再绑定');
    }
    if (firstId == secondId ||
        !accounts.any((account) => account.id == firstId) ||
        !accounts.any((account) => account.id == secondId)) {
      return (ok: false, message: '请选择两个已保存的不同 QQ 账号');
    }
    _changingAccount = true;
    notifyListeners();
    try {
      await _sessions[firstId]?.queryingPartner;
      await _sessions[secondId]?.queryingPartner;
      final first = await _prepareChroniclePartnerSession(firstId);
      if (first == null) {
        return (
          ok: false,
          message: '${configStore.getAccount(firstId).displayName} 请先刷新助手登录状态',
        );
      }
      final second = await _prepareChroniclePartnerSession(secondId);
      if (second == null) {
        return (
          ok: false,
          message: '${configStore.getAccount(secondId).displayName} 请先刷新助手登录状态',
        );
      }
      return await bindChroniclePartners(first: first, second: second);
    } catch (_) {
      return (ok: false, message: '搭档绑定暂时失败，请稍后重试');
    } finally {
      _changingAccount = false;
      _chroniclePartnerRevision++;
      notifyListeners();
    }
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
      await session.queryingPartner;
      await session.refreshingAuth;
      session.auth = await session.authService.logout();
      _chroniclePartnerRevision++;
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
      await session.queryingPartner;
      await session.refreshingAuth;
      final previous = configStore.getAccount(session.id);
      final saved = await configStore.updateAccount(update(previous));
      if (saved.helperAuth?.token != previous.helperAuth?.token ||
          saved.helperAuth?.userId != previous.helperAuth?.userId) {
        await (session.refreshingAuth ??= _refreshSessionAuth(session));
        _chroniclePartnerRevision++;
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
    final previous = settings;
    await configStore.updateSettings(change);
    if (previous.dailyClaimEnabled != settings.dailyClaimEnabled ||
        previous.dailyClaimTimeSeconds != settings.dailyClaimTimeSeconds) {
      _checkedAccounts.clear();
      _updateDailyClaimSchedule();
    }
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
      return (
        ok: true,
        message: '服务器设置已保存，并已拉取最新 ${result.activities.length} 项活动规则',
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

  Future<void> toggleActivity(String id, bool enabled) async {
    activities = await configStore.toggleActivity(id, enabled);
    notifyListeners();
  }

  Future<void> upsertActivity(ActivityConfig activity) async {
    activities = await configStore.upsertActivity(activity);
    notifyListeners();
  }

  Future<void> deleteActivity(String id) async {
    activities = await configStore.deleteActivity(id);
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
      activities = await configStore.importActivities(parsed);
      notifyListeners();
      return (ok: true, message: '成功导入 ${parsed.length} 个活动');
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
    final scheduledTime = _dailyClaimTime(now);
    final nextStart = now.isBefore(scheduledTime)
        ? scheduledTime
        : scheduledTime.add(const Duration(days: 1));
    final untilStart = nextStart.difference(now);
    final delay = untilStart < checkInterval ? untilStart : checkInterval;
    _dailyClaimTimer = Timer(delay, _updateDailyClaimSchedule);
  }

  String? get _dueDailyClaimDate {
    final now = _beijingTime;
    return now.isBefore(_dailyClaimTime(now))
        ? null
        : now.toIso8601String().substring(0, 10);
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
    final scheduledTimeSeconds = settings.dailyClaimTimeSeconds;
    final scheduledTimeLabel = settings.dailyClaimTimeLabel;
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
            settings.dailyClaimTimeSeconds != scheduledTimeSeconds ||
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
          if (_disposed ||
              accountBusy ||
              !settings.dailyClaimEnabled ||
              settings.dailyClaimTimeSeconds != scheduledTimeSeconds ||
              _dueDailyClaimDate != date) {
            break;
          }
          if (session.auth?.loggedIn != true &&
              session.auth?.hasHelperAuth != true) {
            if (session.auth?.webState != ChannelAuthState.unknown &&
                session.auth?.helperState != ChannelAuthState.unknown &&
                session.auth != null) {
              _checkedAccounts.add(account.id);
            }
            continue;
          }
          if (!await configStore.reserveDailyClaim(
                account.id,
                date,
                scheduledTimeSeconds: scheduledTimeSeconds,
              ) ||
              _disposed) {
            continue;
          }
          await _runTargets(
            session,
            targets,
            scheduledTimeLabel: scheduledTimeLabel,
          );
        } catch (error) {
          await session?.logger.logApp(
            'DAILY_CLAIM',
            '$scheduledTimeLabel 定时领取失败（${error.runtimeType}）',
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
    await _runTargets(_active, activities);
  }

  Future<void> runSingle(String activityId) async {
    if (runInProgress || accountBusy) return;
    final target = activities.where((a) => a.id == activityId).toList();
    if (target.isEmpty) return;
    await _runTargets(_active, [target.first.copyWith(enabled: true)]);
  }

  Future<void> _runTargets(
    _AccountSession session,
    List<ActivityConfig> targets, {
    String? scheduledTimeLabel,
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
        scheduledTimeLabel == null
            ? 'DNF Helper Run'
            : '$scheduledTimeLabel 本地定时领取',
      );
      final summary = await runActivitiesBatch(
        account: account,
        activities: targets,
        settings: runSettings,
        fetcher: session.client.fetch,
        cookieResolver: CookieJarResolver(session.cookieJar),
        roleProvider: session.gameData.getRoles,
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
      if (scheduledTimeLabel == null) unawaited(checkDailyClaims());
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
  }) async {
    final now = DateTime.now().toIso8601String();
    final activity = ActivityConfig(
      id: 'captured-${_uuid.v4().substring(0, 8)}',
      name: name.trim().isEmpty ? '新采集活动' : name.trim(),
      description: '由内置活动采集器捕获生成（共 ${selected.length} 个步骤）',
      category: category,
      url: url,
      enabled: true,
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

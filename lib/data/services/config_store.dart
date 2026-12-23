import 'dart:convert';
import 'dart:io';

import '../../domain/models/account_models.dart';
import '../../domain/models/activity_models.dart';
import '../../domain/models/run_models.dart';
import 'builtin_activities.dart';

const int kDataVersion = 5;
const int _builtinRulesVersion = 4;

class ConfigStore {
  ConfigStore({required this.filePath});

  final String filePath;
  late PersistedData _data;
  Future<void>? _initializing;
  Future<void> _writes = Future.value();

  static final _accountId = RegExp(r'^[a-zA-Z0-9_-]+$');

  String get activeAccountId => _data.activeAccountId;
  String? get legacyCookieAccountId => _data.legacyCookieAccountId;
  List<AccountProfile> get accounts =>
      List.unmodifiable(_data.accounts.values.map((a) => a.profile));

  Future<void> init() => _initializing ??= _init();

  Future<void> _init() async {
    final builtins = createBuiltinActivities(DateTime.now().toIso8601String());
    final file = File(filePath);
    if (!await file.exists()) {
      _data = PersistedData(
        version: kDataVersion,
        activeAccountId: 'default',
        legacyCookieAccountId: 'default',
        accounts: const {'default': SavedAccount(profile: AccountProfile())},
        settings: const AppSettings(),
        activities: builtins,
      );
      await _persist(_data);
      return;
    }

    final contents = await file.readAsString();
    try {
      await _load(contents, builtins);
    } on FormatException {
      _data = PersistedData(
        version: kDataVersion,
        activeAccountId: 'default',
        legacyCookieAccountId: 'default',
        accounts: const {'default': SavedAccount(profile: AccountProfile())},
        settings: const AppSettings(),
        activities: builtins,
      );
    }
  }

  Future<void> _load(String contents, List<ActivityConfig> builtins) async {
    final decoded = jsonDecode(contents);
    if (decoded is! Map<String, dynamic>) throw const FormatException('配置格式错误');
    final rawVersion = decoded['version'];
    final version = rawVersion is num ? rawVersion.toInt() : 1;
    final rawActivities = decoded['activities'];
    var activities = rawActivities is List
        ? rawActivities
              .whereType<Map<String, dynamic>>()
              .map(ActivityConfig.fromJson)
              .toList()
        : builtins;
    if (version < _builtinRulesVersion) {
      final builtinIds = builtins.map((a) => a.id).toSet();
      activities = [
        ...builtins,
        ...activities.where((a) => !a.isTemplate && !builtinIds.contains(a.id)),
      ];
    }

    final global = _readSettings(decoded['settings']);
    final accounts = <String, SavedAccount>{};
    String? legacyCookieId;
    final rawAccounts = decoded['accounts'];
    if (rawAccounts is List) {
      final savedLegacyId = decoded['legacyCookieAccountId'];
      legacyCookieId = savedLegacyId is String ? savedLegacyId : null;
      for (final raw in rawAccounts.whereType<Map<String, dynamic>>()) {
        final profile = _readProfile(raw['profile']);
        accounts[profile.id] = SavedAccount(
          profile: profile,
          history: _readHistory(raw['history']),
          cloud: _readSettings(raw['cloud']),
          lastDailyClaimDate: raw['lastDailyClaimDate']?.toString(),
        );
      }
    } else {
      final profile = _readProfile(decoded['account']);
      legacyCookieId = profile.id;
      accounts[profile.id] = SavedAccount(
        profile: profile,
        history: _readHistory(decoded['history']),
        cloud: global,
      );
    }
    if (accounts.isEmpty) {
      throw const FormatException('账号配置为空');
    }
    final active = decoded['activeAccountId'];
    _data = PersistedData(
      version: kDataVersion,
      activeAccountId: active is String && accounts.containsKey(active)
          ? active
          : accounts.keys.first,
      legacyCookieAccountId: legacyCookieId,
      accounts: accounts,
      settings: _globalSettings(global),
      activities: activities,
    );
    if (version < kDataVersion) await _persist(_data);
  }

  static AccountProfile _readProfile(Object? value) {
    final profile = value is Map<String, dynamic>
        ? AccountProfile.fromJson(value)
        : const AccountProfile();
    if (!_accountId.hasMatch(profile.id)) {
      throw const FormatException('账号标识无效');
    }
    return profile;
  }

  static AppSettings _readSettings(Object? value) =>
      value is Map<String, dynamic>
      ? AppSettings.fromJson(value)
      : const AppSettings();

  static List<RunSummary> _readHistory(Object? value) => value is List
      ? value
            .whereType<Map<String, dynamic>>()
            .map(RunSummary.fromJson)
            .take(30)
            .toList()
      : const [];

  static AppSettings _globalSettings(AppSettings settings) => settings.copyWith(
    cloudServerUrl: '',
    cloudApiKey: '',
    cloudIyuuToken: '',
    cloudHosted: false,
  );

  Future<void> _persist(PersistedData data) async {
    final file = File(filePath);
    await file.parent.create(recursive: true);
    final temp = File('$filePath.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data.toJson()),
      flush: true,
    );
    await temp.rename(filePath);
  }

  Future<void> _commit(PersistedData Function(PersistedData) change) {
    final write = _writes.then((_) async {
      final next = change(_data);
      if (identical(next, _data)) return;
      await _persist(next);
      _data = next;
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  AccountProfile getAccount([String? id]) =>
      _data.accounts[id ?? activeAccountId]!.profile;

  Future<void> selectAccount(String id) => _commit(
    (data) => data.accounts.containsKey(id)
        ? data.copyWith(activeAccountId: id)
        : data,
  );

  Future<void> saveLogin(AccountProfile profile) => _commit((data) {
    final account = data.accounts[profile.id];
    return data.copyWith(
      activeAccountId: profile.id,
      accounts: {
        ...data.accounts,
        profile.id:
            account?.copyWith(profile: profile) ??
            SavedAccount(profile: profile),
      },
    );
  });

  Future<void> removeAccount(
    String id, {
    required AccountProfile replacement,
  }) => _commit((data) {
    if (!data.accounts.containsKey(id)) return data;
    final accounts = {...data.accounts}..remove(id);
    if (accounts.isEmpty) {
      accounts[replacement.id] = SavedAccount(profile: replacement);
    }
    return data.copyWith(
      accounts: accounts,
      activeAccountId: data.activeAccountId == id
          ? accounts.keys.first
          : data.activeAccountId,
    );
  });

  Future<AccountProfile> updateAccount(AccountProfile next) async {
    await _commit((data) {
      final saved = data.accounts[next.id];
      if (saved == null) return data;
      return data.copyWith(
        accounts: {
          ...data.accounts,
          next.id: saved.copyWith(profile: next),
        },
      );
    });
    return _data.accounts[next.id]?.profile ?? next;
  }

  AppSettings getSettings([String? id]) =>
      _data.accounts[id ?? activeAccountId]!.applyCloudSettings(_data.settings);

  Future<void> updateSettings(AppSettings Function(AppSettings) change) =>
      _commit(
        (data) =>
            data.copyWith(settings: _globalSettings(change(data.settings))),
      );

  bool dailyClaimPending(String id, String date) {
    final saved = _data.accounts[id];
    final lastDate = saved?.lastDailyClaimDate;
    return _data.settings.dailyClaimEnabled &&
        saved != null &&
        (lastDate == null || lastDate.compareTo(date) < 0);
  }

  Future<bool> reserveDailyClaim(
    String id,
    String date, {
    required int scheduledTimeSeconds,
  }) async {
    var reserved = false;
    await _commit((data) {
      if (!dailyClaimPending(id, date) ||
          data.settings.dailyClaimTimeSeconds != scheduledTimeSeconds) {
        return data;
      }
      reserved = true;
      return data.copyWith(
        accounts: {
          ...data.accounts,
          id: data.accounts[id]!.copyWith(lastDailyClaimDate: date),
        },
      );
    });
    return reserved;
  }

  Future<void> updateCloudSettings(
    String id,
    AppSettings Function(AppSettings) change,
  ) => _commit((data) {
    final saved = data.accounts[id];
    if (saved == null) return data;
    return data.copyWith(
      accounts: {
        ...data.accounts,
        id: saved.copyWith(cloud: change(saved.cloud)),
      },
    );
  });

  List<ActivityConfig> getActivities() => List.unmodifiable(_data.activities);

  Future<List<ActivityConfig>> _changeActivities(
    List<ActivityConfig> Function(List<ActivityConfig>) change,
  ) async {
    await _commit((data) => data.copyWith(activities: change(data.activities)));
    return getActivities();
  }

  Future<List<ActivityConfig>> upsertActivity(ActivityConfig activity) =>
      _changeActivities((activities) {
        final now = DateTime.now().toIso8601String();
        final normalized = activity.copyWith(
          createdAt: activity.createdAt.isEmpty ? now : activity.createdAt,
          updatedAt: now,
        );
        final list = [...activities];
        final idx = list.indexWhere((a) => a.id == normalized.id);
        if (idx >= 0) {
          list[idx] = normalized;
        } else {
          list.insert(0, normalized);
        }
        return list;
      });

  Future<List<ActivityConfig>> deleteActivity(String id) => _changeActivities(
    (activities) => activities.where((a) => a.id != id).toList(),
  );

  Future<List<ActivityConfig>> toggleActivity(String id, bool enabled) =>
      _changeActivities((activities) {
        final now = DateTime.now().toIso8601String();
        return [
          for (final a in activities)
            a.id == id ? a.copyWith(enabled: enabled, updatedAt: now) : a,
        ];
      });

  Future<List<ActivityConfig>> importActivities(
    List<ActivityConfig> incoming,
  ) => _changeActivities((activities) {
    final now = DateTime.now().toIso8601String();
    final list = [...activities];
    for (final item in incoming) {
      if (item.id.isEmpty || item.name.isEmpty) continue;
      final sanitized = item.copyWith(
        createdAt: item.createdAt.isEmpty ? now : item.createdAt,
        updatedAt: now,
      );
      final idx = list.indexWhere((a) => a.id == sanitized.id);
      if (idx >= 0) {
        list[idx] = sanitized;
      } else {
        list.insert(0, sanitized);
      }
    }
    return list;
  });

  Future<List<ActivityConfig>> applyCloudActivities(
    List<ActivityConfig> cloudActivities,
  ) {
    final valid = cloudActivities
        .where((a) => a.id.isNotEmpty && a.name.isNotEmpty)
        .toList();
    if (valid.isEmpty) return Future.value(getActivities());
    return _changeActivities((activities) {
      final enabled = {for (final a in activities) a.id: a.enabled};
      final cloudIds = valid.map((a) => a.id).toSet();
      return [
        for (final a in valid) a.copyWith(enabled: enabled[a.id] ?? a.enabled),
        for (final a in activities)
          if (a.id.startsWith('captured-') && !cloudIds.contains(a.id)) a,
      ];
    });
  }

  String exportActivitiesJson() =>
      const JsonEncoder.withIndent('  ')
          .convert(_data.activities.map((a) => a.toJson()).toList());

  List<RunSummary> getHistory([String? id]) => List.unmodifiable(
    _data.accounts[id ?? activeAccountId]?.history ?? const [],
  );

  Future<List<RunSummary>> appendHistory(
    RunSummary summary, {
    String? accountId,
  }) async {
    final id = accountId ?? activeAccountId;
    await _commit((data) {
      final saved = data.accounts[id];
      if (saved == null) return data;
      final history = [summary, ...saved.history].take(30).toList();
      return data.copyWith(
        accounts: {
          ...data.accounts,
          id: saved.copyWith(history: history),
        },
      );
    });
    return getHistory(id);
  }
}

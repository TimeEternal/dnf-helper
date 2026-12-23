import 'account_models.dart';
import 'activity_models.dart';

enum StepOutcome {
  success,
  alreadyClaimed,
  notQualified,
  authExpired,
  rateLimited,
  error,
  skipped;

  String get wireValue => switch (this) {
        StepOutcome.success => 'success',
        StepOutcome.alreadyClaimed => 'already_claimed',
        StepOutcome.notQualified => 'not_qualified',
        StepOutcome.authExpired => 'auth_expired',
        StepOutcome.rateLimited => 'rate_limited',
        StepOutcome.error => 'error',
        StepOutcome.skipped => 'skipped',
      };

  static StepOutcome fromWire(String raw) => switch (raw) {
        'success' => StepOutcome.success,
        'already_claimed' => StepOutcome.alreadyClaimed,
        'not_qualified' => StepOutcome.notQualified,
        'auth_expired' => StepOutcome.authExpired,
        'rate_limited' => StepOutcome.rateLimited,
        'skipped' => StepOutcome.skipped,
        _ => StepOutcome.error,
      };
}

class StepExecutionResult {
  const StepExecutionResult({
    required this.stepId,
    required this.stepName,
    required this.activityId,
    required this.activityName,
    required this.outcome,
    required this.retCode,
    required this.message,
    required this.rewards,
    required this.rawPreview,
    required this.durationMs,
    required this.timestamp,
  });

  final String stepId;
  final String stepName;
  final String activityId;
  final String activityName;
  final StepOutcome outcome;
  final String? retCode;
  final String message;
  final List<String> rewards;
  final String rawPreview;
  final int durationMs;
  final String timestamp;

  Map<String, dynamic> toJson() => {
        'stepId': stepId,
        'stepName': stepName,
        'activityId': activityId,
        'activityName': activityName,
        'outcome': outcome.wireValue,
        'retCode': retCode,
        'message': message,
        'rewards': rewards,
        'rawPreview': rawPreview,
        'durationMs': durationMs,
        'timestamp': timestamp,
      };

  factory StepExecutionResult.fromJson(Map<String, dynamic> json) =>
      StepExecutionResult(
        stepId: (json['stepId'] ?? '').toString(),
        stepName: (json['stepName'] ?? '').toString(),
        activityId: (json['activityId'] ?? '').toString(),
        activityName: (json['activityName'] ?? '').toString(),
        outcome: StepOutcome.fromWire((json['outcome'] ?? 'error').toString()),
        retCode: json['retCode']?.toString(),
        message: (json['message'] ?? '').toString(),
        rewards: (json['rewards'] is List)
            ? (json['rewards'] as List).map((e) => e.toString()).toList()
            : const [],
        rawPreview: (json['rawPreview'] ?? '').toString(),
        durationMs:
            json['durationMs'] is num ? (json['durationMs'] as num).toInt() : 0,
        timestamp: (json['timestamp'] ?? '').toString(),
      );
}

class RunSummary {
  const RunSummary({
    required this.runId,
    required this.startedAt,
    required this.finishedAt,
    required this.accountUin,
    required this.totalSteps,
    required this.successCount,
    required this.alreadyClaimedCount,
    required this.notQualifiedCount,
    required this.errorCount,
    required this.authExpired,
    required this.rewards,
    required this.results,
  });

  final String runId;
  final String startedAt;
  final String finishedAt;
  final String? accountUin;
  final int totalSteps;
  final int successCount;
  final int alreadyClaimedCount;
  final int notQualifiedCount;
  final int errorCount;
  final bool authExpired;
  final List<String> rewards;
  final List<StepExecutionResult> results;

  Map<String, dynamic> toJson() => {
        'runId': runId,
        'startedAt': startedAt,
        'finishedAt': finishedAt,
        'accountUin': accountUin,
        'totalSteps': totalSteps,
        'successCount': successCount,
        'alreadyClaimedCount': alreadyClaimedCount,
        'notQualifiedCount': notQualifiedCount,
        'errorCount': errorCount,
        'authExpired': authExpired,
        'rewards': rewards,
        'results': results.map((r) => r.toJson()).toList(),
      };

  factory RunSummary.fromJson(Map<String, dynamic> json) => RunSummary(
        runId: (json['runId'] ?? '').toString(),
        startedAt: (json['startedAt'] ?? '').toString(),
        finishedAt: (json['finishedAt'] ?? '').toString(),
        accountUin: json['accountUin']?.toString(),
        totalSteps:
            json['totalSteps'] is num ? (json['totalSteps'] as num).toInt() : 0,
        successCount: json['successCount'] is num
            ? (json['successCount'] as num).toInt()
            : 0,
        alreadyClaimedCount: json['alreadyClaimedCount'] is num
            ? (json['alreadyClaimedCount'] as num).toInt()
            : 0,
        notQualifiedCount: json['notQualifiedCount'] is num
            ? (json['notQualifiedCount'] as num).toInt()
            : 0,
        errorCount:
            json['errorCount'] is num ? (json['errorCount'] as num).toInt() : 0,
        authExpired: json['authExpired'] == true,
        rewards: json['rewards'] is List
            ? (json['rewards'] as List).map((e) => e.toString()).toList()
            : const [],
        results: json['results'] is List
            ? (json['results'] as List)
                .whereType<Map<String, dynamic>>()
                .map(StepExecutionResult.fromJson)
                .toList()
            : const [],
      );
}

enum RunLogLevel { info, success, warn, error }

class RunLogEvent {
  const RunLogEvent({
    required this.runId,
    required this.level,
    required this.timestamp,
    this.activityName,
    this.stepName,
    required this.message,
    this.result,
  });

  final String runId;
  final RunLogLevel level;
  final String timestamp;
  final String? activityName;
  final String? stepName;
  final String message;
  final StepExecutionResult? result;
}

class AppSettings {
  static const int defaultDailyClaimTimeSeconds = 23 * 60 * 60;

  const AppSettings({
    this.minDelayMs = 900,
    this.maxDelayMs = 1600,
    this.defaultMaxRetries = 2,
    this.stopOnAuthExpired = true,
    this.dailyClaimEnabled = false,
    this.dailyClaimTimeSeconds = defaultDailyClaimTimeSeconds,
    this.themeMode = 'light',
    this.cloudServerUrl = 'https://sun.timeeternal.cn/dnf',
    this.cloudApiKey = '',
    this.cloudIyuuToken = '',
    this.cloudHosted = false,
  }) : assert(dailyClaimTimeSeconds >= 0 && dailyClaimTimeSeconds < 86400);

  final int minDelayMs;
  final int maxDelayMs;
  final int defaultMaxRetries;
  final bool stopOnAuthExpired;
  final bool dailyClaimEnabled;
  final int dailyClaimTimeSeconds;
  final String themeMode; // 'dark' | 'light' | 'system'
  final String cloudServerUrl;
  final String cloudApiKey;
  final String cloudIyuuToken;
  final bool cloudHosted;

  String get dailyClaimTimeLabel => [
    dailyClaimTimeSeconds ~/ 3600,
    dailyClaimTimeSeconds ~/ 60 % 60,
    dailyClaimTimeSeconds % 60,
  ].map((value) => value.toString().padLeft(2, '0')).join(':');

  AppSettings copyWith({
    int? minDelayMs,
    int? maxDelayMs,
    int? defaultMaxRetries,
    bool? stopOnAuthExpired,
    bool? dailyClaimEnabled,
    int? dailyClaimTimeSeconds,
    String? themeMode,
    String? cloudServerUrl,
    String? cloudApiKey,
    String? cloudIyuuToken,
    bool? cloudHosted,
  }) {
    return AppSettings(
      minDelayMs: minDelayMs ?? this.minDelayMs,
      maxDelayMs: maxDelayMs ?? this.maxDelayMs,
      defaultMaxRetries: defaultMaxRetries ?? this.defaultMaxRetries,
      stopOnAuthExpired: stopOnAuthExpired ?? this.stopOnAuthExpired,
      dailyClaimEnabled: dailyClaimEnabled ?? this.dailyClaimEnabled,
      dailyClaimTimeSeconds:
          dailyClaimTimeSeconds ?? this.dailyClaimTimeSeconds,
      themeMode: themeMode ?? this.themeMode,
      cloudServerUrl: cloudServerUrl ?? this.cloudServerUrl,
      cloudApiKey: cloudApiKey ?? this.cloudApiKey,
      cloudIyuuToken: cloudIyuuToken ?? this.cloudIyuuToken,
      cloudHosted: cloudHosted ?? this.cloudHosted,
    );
  }

  Map<String, dynamic> toJson() => {
    'minDelayMs': minDelayMs,
    'maxDelayMs': maxDelayMs,
    'defaultMaxRetries': defaultMaxRetries,
    'stopOnAuthExpired': stopOnAuthExpired,
    'dailyClaimEnabled': dailyClaimEnabled,
    'dailyClaimTimeSeconds': dailyClaimTimeSeconds,
    'themeMode': themeMode,
    'cloudServerUrl': cloudServerUrl,
    'cloudApiKey': cloudApiKey,
    'cloudIyuuToken': cloudIyuuToken,
    'cloudHosted': cloudHosted,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    minDelayMs: json['minDelayMs'] is num
        ? (json['minDelayMs'] as num).toInt()
        : 900,
    maxDelayMs: json['maxDelayMs'] is num
        ? (json['maxDelayMs'] as num).toInt()
        : 1600,
    defaultMaxRetries: json['defaultMaxRetries'] is num
        ? (json['defaultMaxRetries'] as num).toInt()
        : 2,
    stopOnAuthExpired: json['stopOnAuthExpired'] != false,
    dailyClaimEnabled: json['dailyClaimEnabled'] == true,
    dailyClaimTimeSeconds: switch (json['dailyClaimTimeSeconds']) {
      final int value when value >= 0 && value < 86400 => value,
      _ => defaultDailyClaimTimeSeconds,
    },
    themeMode: (json['themeMode'] ?? 'light').toString(),
    cloudServerUrl: (json['cloudServerUrl'] ?? 'https://sun.timeeternal.cn/dnf')
        .toString()
        .trim(),
    cloudApiKey: (json['cloudApiKey'] ?? '').toString(),
    cloudIyuuToken: (json['cloudIyuuToken'] ?? '').toString(),
    cloudHosted: json['cloudHosted'] == true,
  );
}

class PersistedData {
  const PersistedData({
    required this.version,
    required this.activeAccountId,
    required this.legacyCookieAccountId,
    required this.accounts,
    required this.settings,
    required this.activities,
  });

  final int version;
  final String activeAccountId;
  final String? legacyCookieAccountId;
  final Map<String, SavedAccount> accounts;
  final AppSettings settings;
  final List<ActivityConfig> activities;

  PersistedData copyWith({
    String? activeAccountId,
    Map<String, SavedAccount>? accounts,
    AppSettings? settings,
    List<ActivityConfig>? activities,
  }) =>
      PersistedData(
        version: version,
        activeAccountId: activeAccountId ?? this.activeAccountId,
        legacyCookieAccountId: legacyCookieAccountId,
        accounts: accounts ?? this.accounts,
        settings: settings ?? this.settings,
        activities: activities ?? this.activities,
      );

  Map<String, dynamic> toJson() => {
        'version': version,
        'activeAccountId': activeAccountId,
        'legacyCookieAccountId': legacyCookieAccountId,
        'accounts': accounts.values.map((a) => a.toJson()).toList(),
        'settings': settings.toJson(),
        'activities': activities.map((a) => a.toJson()).toList(),
      };
}

class SavedAccount {
  const SavedAccount({
    required this.profile,
    this.history = const [],
    this.cloud = const AppSettings(),
    this.lastDailyClaimDate,
  });

  final AccountProfile profile;
  final List<RunSummary> history;
  final AppSettings cloud;
  final String? lastDailyClaimDate;

  AppSettings applyCloudSettings(AppSettings settings) => settings.copyWith(
        cloudServerUrl: cloud.cloudServerUrl,
        cloudApiKey: cloud.cloudApiKey,
        cloudIyuuToken: cloud.cloudIyuuToken,
        cloudHosted: cloud.cloudHosted,
      );

  SavedAccount copyWith({
    AccountProfile? profile,
    List<RunSummary>? history,
    AppSettings? cloud,
    String? lastDailyClaimDate,
  }) =>
      SavedAccount(
        profile: profile ?? this.profile,
        history: history ?? this.history,
        cloud: cloud ?? this.cloud,
        lastDailyClaimDate: lastDailyClaimDate ?? this.lastDailyClaimDate,
      );

  Map<String, dynamic> toJson() => {
        'profile': profile.toJson(),
        'history': history.map((h) => h.toJson()).toList(),
        if (lastDailyClaimDate != null) 'lastDailyClaimDate': lastDailyClaimDate,
        'cloud': {
          'cloudServerUrl': cloud.cloudServerUrl,
          'cloudApiKey': cloud.cloudApiKey,
          'cloudIyuuToken': cloud.cloudIyuuToken,
          'cloudHosted': cloud.cloudHosted,
        },
      };
}

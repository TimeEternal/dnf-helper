enum StepKind {
  ams,
  ide,
  ideBind,
  ceiba,
  chronicle,
  helperAct,
  http;

  String get wireValue => switch (this) {
        StepKind.ams => 'ams',
        StepKind.ide => 'ide',
        StepKind.ideBind => 'ide_bind',
        StepKind.ceiba => 'ceiba',
        StepKind.chronicle => 'chronicle',
        StepKind.helperAct => 'helper_act',
        StepKind.http => 'http',
      };

  String get displayLabel => switch (this) {
        StepKind.ams => 'AMS',
        StepKind.ide => 'IDE',
        StepKind.ideBind => '自动绑角',
        StepKind.ceiba => '心悦',
        StepKind.chronicle => '编年4.0',
        StepKind.helperAct => '助手活动',
        StepKind.http => 'HTTP',
      };

  static StepKind fromWire(String raw) => switch (raw.toLowerCase()) {
        'ams' => StepKind.ams,
        'ide' => StepKind.ide,
        'ide_bind' => StepKind.ideBind,
        'ceiba' => StepKind.ceiba,
        'chronicle' => StepKind.chronicle,
        'helper_act' => StepKind.helperAct,
        _ => StepKind.http,
      };
}

Map<String, String>? _readStringMap(dynamic raw) {
  if (raw is! Map) return null;
  final out = <String, String>{};
  for (final entry in raw.entries) {
    out[entry.key.toString()] = entry.value?.toString() ?? '';
  }
  return out.isEmpty ? null : out;
}

class AmsStepConfig {
  const AmsStepConfig({
    this.endpoint,
    required this.sServiceType,
    required this.iActivityId,
    required this.iFlowId,
    this.referer,
    this.queryParams,
    this.extraParams,
  });

  final String? endpoint;
  final String sServiceType;
  final String iActivityId;
  final String iFlowId;
  final String? referer;
  final Map<String, String>? queryParams;
  final Map<String, String>? extraParams;

  Map<String, dynamic> toJson() => {
        if (endpoint != null && endpoint!.isNotEmpty) 'endpoint': endpoint,
        'sServiceType': sServiceType,
        'iActivityId': iActivityId,
        'iFlowId': iFlowId,
        if (referer != null && referer!.isNotEmpty) 'referer': referer,
        if (queryParams != null && queryParams!.isNotEmpty)
          'queryParams': queryParams,
        if (extraParams != null && extraParams!.isNotEmpty)
          'extraParams': extraParams,
      };

  factory AmsStepConfig.fromJson(Map<String, dynamic> json) => AmsStepConfig(
        endpoint: json['endpoint']?.toString(),
        sServiceType: (json['sServiceType'] ?? 'dnf').toString(),
        iActivityId: (json['iActivityId'] ?? '').toString(),
        iFlowId: (json['iFlowId'] ?? '').toString(),
        referer: json['referer']?.toString(),
        queryParams: _readStringMap(json['queryParams']),
        extraParams: _readStringMap(json['extraParams']),
      );
}

class IdeStepConfig {
  const IdeStepConfig({
    this.endpoint,
    required this.iChartId,
    this.iSubChartId,
    required this.sIdeToken,
    this.referer,
    this.easUrl,
    this.queryParams,
    this.extraParams,
  });

  final String? endpoint;
  final String iChartId;
  final String? iSubChartId;
  final String sIdeToken;
  final String? referer;
  final String? easUrl;
  final Map<String, String>? queryParams;
  final Map<String, String>? extraParams;

  Map<String, dynamic> toJson() => {
        if (endpoint != null && endpoint!.isNotEmpty) 'endpoint': endpoint,
        'iChartId': iChartId,
        if (iSubChartId != null && iSubChartId!.isNotEmpty)
          'iSubChartId': iSubChartId,
        'sIdeToken': sIdeToken,
        if (referer != null && referer!.isNotEmpty) 'referer': referer,
        if (easUrl != null && easUrl!.isNotEmpty) 'easUrl': easUrl,
        if (queryParams != null && queryParams!.isNotEmpty)
          'queryParams': queryParams,
        if (extraParams != null && extraParams!.isNotEmpty)
          'extraParams': extraParams,
      };

  factory IdeStepConfig.fromJson(Map<String, dynamic> json) => IdeStepConfig(
        endpoint: json['endpoint']?.toString(),
        iChartId: (json['iChartId'] ?? '').toString(),
        iSubChartId: json['iSubChartId']?.toString(),
        sIdeToken: (json['sIdeToken'] ?? '').toString(),
        referer: json['referer']?.toString(),
        easUrl: json['easUrl']?.toString(),
        queryParams: _readStringMap(json['queryParams']),
        extraParams: _readStringMap(json['extraParams']),
      );
}

class IdeBindStepConfig {
  const IdeBindStepConfig({
    this.endpoint,
    required this.queryChartId,
    required this.queryToken,
    required this.commitChartId,
    required this.commitToken,
    this.referer,
  });

  final String? endpoint;
  final String queryChartId;
  final String queryToken;
  final String commitChartId;
  final String commitToken;
  final String? referer;

  Map<String, dynamic> toJson() => {
        if (endpoint != null && endpoint!.isNotEmpty) 'endpoint': endpoint,
        'queryChartId': queryChartId,
        'queryToken': queryToken,
        'commitChartId': commitChartId,
        'commitToken': commitToken,
        if (referer != null && referer!.isNotEmpty) 'referer': referer,
      };

  factory IdeBindStepConfig.fromJson(Map<String, dynamic> json) =>
      IdeBindStepConfig(
        endpoint: json['endpoint']?.toString(),
        queryChartId: (json['queryChartId'] ?? '').toString(),
        queryToken: (json['queryToken'] ?? '').toString(),
        commitChartId: (json['commitChartId'] ?? '').toString(),
        commitToken: (json['commitToken'] ?? '').toString(),
        referer: json['referer']?.toString(),
      );
}

class CeibaStepConfig {
  const CeibaStepConfig({
    this.endpoint,
    required this.bizId,
    required this.actId,
    required this.flowId,
    this.referer,
    this.extraData,
  });

  final String? endpoint;
  final String bizId;
  final String actId;
  final String flowId;
  final String? referer;
  final Map<String, dynamic>? extraData;

  Map<String, dynamic> toJson() => {
        if (endpoint != null && endpoint!.isNotEmpty) 'endpoint': endpoint,
        'bizId': bizId,
        'actId': actId,
        'flowId': flowId,
        if (referer != null && referer!.isNotEmpty) 'referer': referer,
        if (extraData != null && extraData!.isNotEmpty) 'extraData': extraData,
      };

  factory CeibaStepConfig.fromJson(Map<String, dynamic> json) => CeibaStepConfig(
        endpoint: json['endpoint']?.toString(),
        bizId: (json['bizId'] ?? 'tgclub').toString(),
        actId: (json['actId'] ?? '').toString(),
        flowId: (json['flowId'] ?? '').toString(),
        referer: json['referer']?.toString(),
        extraData: json['extraData'] is Map<String, dynamic>
            ? json['extraData'] as Map<String, dynamic>
            : null,
      );
}

class ChronicleStepConfig {
  const ChronicleStepConfig({
    this.reportBehaviors = true,
    this.claimTasks = true,
    this.claimSign = true,
    this.claimLevelRewards = true,
  });

  final bool reportBehaviors;
  final bool claimTasks;
  final bool claimSign;
  final bool claimLevelRewards;

  Map<String, dynamic> toJson() => {
        'reportBehaviors': reportBehaviors,
        'claimTasks': claimTasks,
        'claimSign': claimSign,
        'claimLevelRewards': claimLevelRewards,
      };

  factory ChronicleStepConfig.fromJson(Map<String, dynamic> json) =>
      ChronicleStepConfig(
        reportBehaviors: json['reportBehaviors'] != false,
        claimTasks: json['claimTasks'] != false,
        claimSign: json['claimSign'] != false,
        claimLevelRewards: json['claimLevelRewards'] != false,
      );
}

class ExchangePriorityPref {
  const ExchangePriorityPref({
    required this.key,
    this.enabled = true,
  });

  final String key;
  final bool enabled;

  ExchangePriorityPref copyWith({String? key, bool? enabled}) =>
      ExchangePriorityPref(
        key: key ?? this.key,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'enabled': enabled,
      };

  factory ExchangePriorityPref.fromJson(Map<String, dynamic> json) =>
      ExchangePriorityPref(
        key: (json['key'] ?? '').toString(),
        enabled: json['enabled'] != false,
      );
}

class ExchangePriorityItem {
  const ExchangePriorityItem({
    required this.key,
    required this.label,
    this.matchKeyword = '',
    this.rewardId,
    this.cost,
    this.userLimit,
    this.enabled = true,
  });

  final String key;
  final String label;
  final String matchKeyword;
  final String? rewardId;
  final int? cost;
  final int? userLimit;
  final bool enabled;

  ExchangePriorityItem copyWith({
    String? key,
    String? label,
    String? matchKeyword,
    String? rewardId,
    int? cost,
    int? userLimit,
    bool? enabled,
  }) =>
      ExchangePriorityItem(
        key: key ?? this.key,
        label: label ?? this.label,
        matchKeyword: matchKeyword ?? this.matchKeyword,
        rewardId: rewardId ?? this.rewardId,
        cost: cost ?? this.cost,
        userLimit: userLimit ?? this.userLimit,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        if (matchKeyword.isNotEmpty) 'matchKeyword': matchKeyword,
        if (rewardId != null && rewardId!.isNotEmpty) 'rewardId': rewardId,
        if (cost != null) 'cost': cost,
        if (userLimit != null) 'userLimit': userLimit,
        'enabled': enabled,
      };

  factory ExchangePriorityItem.fromJson(Map<String, dynamic> json) =>
      ExchangePriorityItem(
        key: (json['key'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        matchKeyword: (json['matchKeyword'] ?? '').toString(),
        rewardId: json['rewardId']?.toString(),
        cost: json['cost'] is num ? (json['cost'] as num).toInt() : null,
        userLimit:
            json['userLimit'] is num ? (json['userLimit'] as num).toInt() : null,
        enabled: json['enabled'] != false,
      );
}

List<ExchangePriorityItem> resolveOrderedExchangeCatalog(
  List<ExchangePriorityItem> catalog,
  List<ExchangePriorityPref>? prefs,
) {
  if (catalog.isEmpty) return const [];
  if (prefs == null || prefs.isEmpty) return List.unmodifiable(catalog);
  final byKey = {for (final item in catalog) item.key: item};
  final seen = <String>{};
  final ordered = <ExchangePriorityItem>[];
  for (final pref in prefs) {
    final item = byKey[pref.key];
    if (item == null || !seen.add(pref.key)) continue;
    ordered.add(item.copyWith(enabled: pref.enabled));
  }
  for (final item in catalog) {
    if (seen.add(item.key)) ordered.add(item);
  }
  return List.unmodifiable(ordered);
}

class HelperActStepConfig {
  const HelperActStepConfig({
    this.baseUrl = 'https://dzhu.qq.com/zangyi/activity/act',
    this.routePrefix = 'treasure',
    required this.activityId,
    this.source = 'dz',
    this.gameId = '10014',
    this.cGameId = '1006',
    this.referer,
    this.topicId,
    this.shareTaskFallbackId,
    this.completeTasks = true,
    this.doLottery = true,
    this.maxLotteryDraws = 50,
    this.claimCumRewards = true,
    this.autoExchange = true,
    this.truncateExchange = true,
    this.currencyName = '灵石',
    this.exchangeCatalog = const [],
  });

  final String baseUrl;
  final String routePrefix;
  final String activityId;
  final String source;
  final String gameId;
  final String cGameId;
  final String? referer;
  final String? topicId;
  final String? shareTaskFallbackId;
  final bool completeTasks;
  final bool doLottery;
  final int maxLotteryDraws;
  final bool claimCumRewards;
  final bool autoExchange;
  final bool truncateExchange;
  final String currencyName;
  final List<ExchangePriorityItem> exchangeCatalog;

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'routePrefix': routePrefix,
        'activityId': activityId,
        'source': source,
        'gameId': gameId,
        'cGameId': cGameId,
        if (referer != null && referer!.isNotEmpty) 'referer': referer,
        if (topicId != null && topicId!.isNotEmpty) 'topicId': topicId,
        if (shareTaskFallbackId != null && shareTaskFallbackId!.isNotEmpty)
          'shareTaskFallbackId': shareTaskFallbackId,
        'completeTasks': completeTasks,
        'doLottery': doLottery,
        'maxLotteryDraws': maxLotteryDraws,
        'claimCumRewards': claimCumRewards,
        'autoExchange': autoExchange,
        'truncateExchange': truncateExchange,
        'currencyName': currencyName,
        if (exchangeCatalog.isNotEmpty)
          'exchangeCatalog': exchangeCatalog.map((e) => e.toJson()).toList(),
      };

  factory HelperActStepConfig.fromJson(Map<String, dynamic> json) {
    final rawCatalog = json['exchangeCatalog'];
    return HelperActStepConfig(
      baseUrl: (json['baseUrl'] ?? 'https://dzhu.qq.com/zangyi/activity/act')
          .toString(),
      routePrefix: (json['routePrefix'] ?? 'treasure').toString(),
      activityId: (json['activityId'] ?? '').toString(),
      source: (json['source'] ?? 'dz').toString(),
      gameId: (json['gameId'] ?? '10014').toString(),
      cGameId: (json['cGameId'] ?? '1006').toString(),
      referer: json['referer']?.toString(),
      topicId: json['topicId']?.toString(),
      shareTaskFallbackId: json['shareTaskFallbackId']?.toString(),
      completeTasks: json['completeTasks'] != false,
      doLottery: json['doLottery'] != false,
      maxLotteryDraws: json['maxLotteryDraws'] is num
          ? (json['maxLotteryDraws'] as num).toInt()
          : 50,
      claimCumRewards: json['claimCumRewards'] != false,
      autoExchange: json['autoExchange'] != false,
      truncateExchange: json['truncateExchange'] != false,
      currencyName: (json['currencyName'] ?? '灵石').toString(),
      exchangeCatalog: rawCatalog is List
          ? rawCatalog
              .whereType<Map<String, dynamic>>()
              .map(ExchangePriorityItem.fromJson)
              .where((e) => e.key.isNotEmpty && e.label.isNotEmpty)
              .toList()
          : const [],
    );
  }
}

class HttpStepConfig {
  const HttpStepConfig({
    required this.url,
    this.method = 'POST',
    this.headers,
    this.bodyType = 'none',
    this.bodyMap,
    this.bodyRaw,
    this.referer,
  });

  final String url;
  final String method;
  final Map<String, String>? headers;
  final String bodyType;
  final Map<String, String>? bodyMap;
  final String? bodyRaw;
  final String? referer;

  Map<String, dynamic> toJson() => {
        'url': url,
        'method': method,
        if (headers != null && headers!.isNotEmpty) 'headers': headers,
        'bodyType': bodyType,
        if (bodyMap != null) 'body': bodyMap else if (bodyRaw != null) 'body': bodyRaw,
        if (referer != null && referer!.isNotEmpty) 'referer': referer,
      };

  factory HttpStepConfig.fromJson(Map<String, dynamic> json) {
    final rawBody = json['body'];
    return HttpStepConfig(
      url: (json['url'] ?? '').toString(),
      method: (json['method'] ?? 'POST').toString().toUpperCase(),
      headers: _readStringMap(json['headers']),
      bodyType: (json['bodyType'] ?? 'none').toString(),
      bodyMap: rawBody is Map ? _readStringMap(rawBody) : null,
      bodyRaw: rawBody is String ? rawBody : null,
      referer: json['referer']?.toString(),
    );
  }
}

class ActivityStep {
  const ActivityStep({
    required this.id,
    required this.name,
    this.enabled = true,
    required this.kind,
    this.delayMs,
    this.maxRetries,
    this.ams,
    this.ide,
    this.ideBind,
    this.ceiba,
    this.chronicle,
    this.helperAct,
    this.http,
  });

  final String id;
  final String name;
  final bool enabled;
  final StepKind kind;
  final int? delayMs;
  final int? maxRetries;
  final AmsStepConfig? ams;
  final IdeStepConfig? ide;
  final IdeBindStepConfig? ideBind;
  final CeibaStepConfig? ceiba;
  final ChronicleStepConfig? chronicle;
  final HelperActStepConfig? helperAct;
  final HttpStepConfig? http;

  ActivityStep copyWith({
    String? id,
    String? name,
    bool? enabled,
    StepKind? kind,
    int? delayMs,
    int? maxRetries,
    AmsStepConfig? ams,
    IdeStepConfig? ide,
    IdeBindStepConfig? ideBind,
    CeibaStepConfig? ceiba,
    ChronicleStepConfig? chronicle,
    HelperActStepConfig? helperAct,
    HttpStepConfig? http,
  }) {
    return ActivityStep(
      id: id ?? this.id,
      name: name ?? this.name,
      enabled: enabled ?? this.enabled,
      kind: kind ?? this.kind,
      delayMs: delayMs ?? this.delayMs,
      maxRetries: maxRetries ?? this.maxRetries,
      ams: ams ?? this.ams,
      ide: ide ?? this.ide,
      ideBind: ideBind ?? this.ideBind,
      ceiba: ceiba ?? this.ceiba,
      chronicle: chronicle ?? this.chronicle,
      helperAct: helperAct ?? this.helperAct,
      http: http ?? this.http,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'enabled': enabled,
        'kind': kind.wireValue,
        if (delayMs != null) 'delayMs': delayMs,
        if (maxRetries != null) 'maxRetries': maxRetries,
        if (ams != null) 'ams': ams!.toJson(),
        if (ide != null) 'ide': ide!.toJson(),
        if (ideBind != null) 'ideBind': ideBind!.toJson(),
        if (ceiba != null) 'ceiba': ceiba!.toJson(),
        if (chronicle != null) 'chronicle': chronicle!.toJson(),
        if (helperAct != null) 'helperAct': helperAct!.toJson(),
        if (http != null) 'http': http!.toJson(),
      };

  factory ActivityStep.fromJson(Map<String, dynamic> json) {
    return ActivityStep(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      enabled: json['enabled'] != false,
      kind: StepKind.fromWire((json['kind'] ?? 'http').toString()),
      delayMs: json['delayMs'] is num ? (json['delayMs'] as num).toInt() : null,
      maxRetries:
          json['maxRetries'] is num ? (json['maxRetries'] as num).toInt() : null,
      ams: json['ams'] is Map<String, dynamic>
          ? AmsStepConfig.fromJson(json['ams'] as Map<String, dynamic>)
          : null,
      ide: json['ide'] is Map<String, dynamic>
          ? IdeStepConfig.fromJson(json['ide'] as Map<String, dynamic>)
          : null,
      ideBind: json['ideBind'] is Map<String, dynamic>
          ? IdeBindStepConfig.fromJson(json['ideBind'] as Map<String, dynamic>)
          : null,
      ceiba: json['ceiba'] is Map<String, dynamic>
          ? CeibaStepConfig.fromJson(json['ceiba'] as Map<String, dynamic>)
          : null,
      chronicle: json['chronicle'] is Map<String, dynamic>
          ? ChronicleStepConfig.fromJson(
              json['chronicle'] as Map<String, dynamic>,
            )
          : null,
      helperAct: json['helperAct'] is Map<String, dynamic>
          ? HelperActStepConfig.fromJson(
              json['helperAct'] as Map<String, dynamic>,
            )
          : null,
      http: json['http'] is Map<String, dynamic>
          ? HttpStepConfig.fromJson(json['http'] as Map<String, dynamic>)
          : null,
    );
  }
}

const Duration _beijingOffset = Duration(hours: 8);

final RegExp _dateOnlyRe = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$');
final RegExp _dateTimeRe = RegExp(
  r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})[T ](\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d{1,6}))?)?(Z|[+-]\d{2}:?\d{2})?$',
  caseSensitive: false,
);
final RegExp _legacyNameExpiryRe = RegExp(
  r'[（(]\s*(?:(\d{4})\s*[-/.年]\s*)?(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?\s*(?:止|截止|结束)\s*[）)]\s*$',
);

String _twoDigits(int n) => n.toString().padLeft(2, '0');

bool _isValidCalendarDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return false;
  final probe = DateTime.utc(year, month, day);
  return probe.year == year && probe.month == month && probe.day == day;
}

/// Normalizes an activity expiration string (`YYYY-MM-DD` or ISO-8601 datetime).
/// Returns `null` when empty, or `null` when unparseable.
String? normalizeActivityExpiresAt(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;

  final dateMatch = _dateOnlyRe.firstMatch(text);
  if (dateMatch != null) {
    final year = int.parse(dateMatch.group(1)!);
    final month = int.parse(dateMatch.group(2)!);
    final day = int.parse(dateMatch.group(3)!);
    if (!_isValidCalendarDate(year, month, day)) return null;
    return '$year-${_twoDigits(month)}-${_twoDigits(day)}';
  }

  final dtMatch = _dateTimeRe.firstMatch(text);
  if (dtMatch != null) {
    final year = int.parse(dtMatch.group(1)!);
    final month = int.parse(dtMatch.group(2)!);
    final day = int.parse(dtMatch.group(3)!);
    final hour = int.parse(dtMatch.group(4)!);
    final minute = int.parse(dtMatch.group(5)!);
    final second = dtMatch.group(6) != null ? int.parse(dtMatch.group(6)!) : 0;
    if (!_isValidCalendarDate(year, month, day) ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        second < 0 ||
        second > 59) {
      return null;
    }
    var tz = dtMatch.group(8);
    if (tz == null || tz.isEmpty) {
      tz = '+08:00';
    } else if (tz.toUpperCase() == 'Z') {
      tz = 'Z';
    } else if (!tz.contains(':')) {
      tz = '${tz.substring(0, 3)}:${tz.substring(3)}';
    }
    final frac = dtMatch.group(7);
    final fracPart = frac != null && frac.isNotEmpty ? '.$frac' : '';
    final normalized =
        '$year-${_twoDigits(month)}-${_twoDigits(day)}T${_twoDigits(hour)}:${_twoDigits(minute)}:${_twoDigits(second)}$fracPart$tz';
    if (DateTime.tryParse(normalized) == null) return null;
    return normalized;
  }

  return null;
}

/// Parses [raw] into the exact UTC instant at which the activity expires.
///
/// Date-only values (`YYYY-MM-DD`) are valid through the end of that Beijing
/// calendar day (`23:59:59.999+08:00`), expiring at `00:00:00+08:00` the next day.
/// Datetime values without timezone offset are interpreted in Beijing time (`UTC+8`).
DateTime? parseActivityExpiryUtc(String? raw) {
  final normalized = normalizeActivityExpiresAt(raw);
  if (normalized == null) return null;

  final dateMatch = _dateOnlyRe.firstMatch(normalized);
  if (dateMatch != null) {
    final year = int.parse(dateMatch.group(1)!);
    final month = int.parse(dateMatch.group(2)!);
    final day = int.parse(dateMatch.group(3)!);
    return DateTime.utc(year, month, day + 1).subtract(_beijingOffset);
  }

  return DateTime.tryParse(normalized)?.toUtc();
}

/// Returns `true` when [expiresAt] represents a valid deadline that has been reached.
bool isActivityExpiredAt(String? expiresAt, DateTime now) {
  final expiry = parseActivityExpiryUtc(expiresAt);
  if (expiry == null) return false;
  return !now.toUtc().isBefore(expiry);
}

/// Infers `YYYY-MM-DD` from legacy activity names such as `活动名 (12.23止)`.
String? inferActivityExpiresAtFromName(
  String name, {
  String? referenceIso,
  DateTime? fallbackNow,
}) {
  final match = _legacyNameExpiryRe.firstMatch(name.trim());
  if (match == null) return null;

  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  int year;
  if (match.group(1) != null) {
    year = int.parse(match.group(1)!);
  } else {
    final ref =
        (referenceIso != null && referenceIso.trim().isNotEmpty
            ? DateTime.tryParse(referenceIso.trim())?.toUtc()
            : null) ??
        (fallbackNow ?? DateTime.now()).toUtc();
    final refBeijing = ref.add(_beijingOffset);
    year = refBeijing.year;
    if (refBeijing.month >= 11 && month <= 2) {
      year += 1;
    } else if (refBeijing.month <= 2 && month >= 11) {
      year -= 1;
    }
  }
  if (!_isValidCalendarDate(year, month, day)) return null;
  return '$year-${_twoDigits(month)}-${_twoDigits(day)}';
}

/// Strips a trailing legacy `(12.23止)` / `(2026.12.23止)` tag from a display title.
String stripExpiryTagFromTitle(String raw) {
  final cleaned = raw.trim().replaceFirst(_legacyNameExpiryRe, '').trim();
  return cleaned.isEmpty ? raw.trim() : cleaned;
}

/// Formats a concise expiry badge (e.g. `今日截止`, `12.27 止`, `12.27 06:00 止`).
({String label, bool isUrgent})? formatActivityExpiryBadge(
  String? expiresAt,
  DateTime now,
) {
  final normalized = normalizeActivityExpiresAt(expiresAt);
  if (normalized == null) return null;

  final beijingNow = now.toUtc().add(_beijingOffset);
  final dateMatch = _dateOnlyRe.firstMatch(normalized);
  if (dateMatch != null) {
    final year = int.parse(dateMatch.group(1)!);
    final month = int.parse(dateMatch.group(2)!);
    final day = int.parse(dateMatch.group(3)!);
    final isToday =
        year == beijingNow.year &&
        month == beijingNow.month &&
        day == beijingNow.day;
    if (isToday) return (label: '今日截止', isUrgent: true);
    final label = year == beijingNow.year
        ? '$month.${_twoDigits(day)} 止'
        : '$year.$month.${_twoDigits(day)} 止';
    return (label: label, isUrgent: false);
  }

  final expiryUtc = parseActivityExpiryUtc(normalized);
  if (expiryUtc == null) return null;
  final expiryBj = expiryUtc.add(_beijingOffset);
  final isToday =
      expiryBj.year == beijingNow.year &&
      expiryBj.month == beijingNow.month &&
      expiryBj.day == beijingNow.day;
  final hhmm = '${_twoDigits(expiryBj.hour)}:${_twoDigits(expiryBj.minute)}';
  if (isToday) return (label: '今日 $hhmm 止', isUrgent: true);
  final prefix = expiryBj.year == beijingNow.year
      ? '${expiryBj.month}.${_twoDigits(expiryBj.day)}'
      : '${expiryBj.year}.${expiryBj.month}.${_twoDigits(expiryBj.day)}';
  return (label: '$prefix $hhmm 止', isUrgent: false);
}

/// Formats a human-readable expiry description for detail sheets and editors.
String formatActivityExpiryDescription(String? expiresAt) {
  final normalized = normalizeActivityExpiresAt(expiresAt);
  if (normalized == null) return '长期有效（不会自动清理）';
  if (_dateOnlyRe.hasMatch(normalized)) {
    return '截止至 $normalized（北京时间当日结束自动清理）';
  }
  final expiryUtc = parseActivityExpiryUtc(normalized);
  if (expiryUtc == null) return '长期有效（不会自动清理）';
  final bj = expiryUtc.add(_beijingOffset);
  final date = '${bj.year}-${_twoDigits(bj.month)}-${_twoDigits(bj.day)}';
  final time = '${_twoDigits(bj.hour)}:${_twoDigits(bj.minute)}';
  return '截止至 $date $time（北京时间到期自动清理）';
}

class ActivityConfig {
  const ActivityConfig({
    required this.id,
    required this.name,
    this.description = '',
    this.category = '官网活动',
    this.url = '',
    this.enabled = true,
    this.isTemplate = false,
    this.expiresAt,
    required this.createdAt,
    required this.updatedAt,
    required this.steps,
  });

  final String id;
  final String name;
  final String description;
  final String category;
  final String url;
  final bool enabled;
  final bool isTemplate;
  final String? expiresAt;
  final String createdAt;
  final String updatedAt;
  final List<ActivityStep> steps;

  int get enabledStepCount => steps.where((s) => s.enabled).length;
  DateTime? get expiryUtc => parseActivityExpiryUtc(expiresAt);
  bool isExpiredAt(DateTime now) => isActivityExpiredAt(expiresAt, now);

  ActivityConfig copyWith({
    String? id,
    String? name,
    String? description,
    String? category,
    String? url,
    bool? enabled,
    bool? isTemplate,
    String? expiresAt,
    bool clearExpiresAt = false,
    String? createdAt,
    String? updatedAt,
    List<ActivityStep>? steps,
  }) {
    return ActivityConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      category: category ?? this.category,
      url: url ?? this.url,
      enabled: enabled ?? this.enabled,
      isTemplate: isTemplate ?? this.isTemplate,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      steps: steps ?? this.steps,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'category': category,
        'url': url,
        'enabled': enabled,
        if (isTemplate) 'isTemplate': isTemplate,
        if (expiresAt != null && expiresAt!.isNotEmpty) 'expiresAt': expiresAt,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'steps': steps.map((s) => s.toJson()).toList(),
      };

  factory ActivityConfig.fromJson(Map<String, dynamic> json) {
    final rawSteps = json['steps'];
    return ActivityConfig(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      category: (json['category'] ?? '官网活动').toString(),
      url: (json['url'] ?? '').toString(),
      enabled: json['enabled'] != false,
      isTemplate: json['isTemplate'] == true,
      expiresAt: normalizeActivityExpiresAt(json['expiresAt']?.toString()),
      createdAt: (json['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
      updatedAt: (json['updatedAt'] ?? DateTime.now().toIso8601String()).toString(),
      steps: rawSteps is List
          ? rawSteps
              .whereType<Map<String, dynamic>>()
              .map(ActivityStep.fromJson)
              .toList()
          : const [],
    );
  }
}

class DnfPresetPortal {
  const DnfPresetPortal({
    required this.name,
    required this.description,
    required this.url,
    required this.category,
    this.expiresAt,
  });

  final String name;
  final String description;
  final String url;
  final String category;
  final String? expiresAt;

  bool isExpiredAt(DateTime now) => isActivityExpiredAt(expiresAt, now);
}

class CapturedRequest {
  const CapturedRequest({
    required this.id,
    required this.timestamp,
    required this.kind,
    required this.method,
    required this.url,
    required this.referer,
    required this.suggestedName,
    required this.summary,
    this.statusCode,
    this.responsePreview = '',
    required this.stepDraft,
  });

  final String id;
  final String timestamp;
  final StepKind kind;
  final String method;
  final String url;
  final String referer;
  final String suggestedName;
  final String summary;
  final int? statusCode;
  final String responsePreview;
  final ActivityStep stepDraft;
}

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../domain/models/account_models.dart';
import '../../domain/models/activity_models.dart';
import '../../domain/models/run_models.dart';
import 'chronicle_content.dart';
import 'direct_http_client.dart';

const String kChronicleTghAppId = '1000045';
const String kChronicleHmacSecret = 'nKJH89hh@8yoHJ98y&IOhIUt9hbOh98ht';
const String kChronicleAppIdTask = '1000042';
const String kChronicleGameId = '1006';
const String kChronicleSubGameId = '10014';
const String kChronicleAppId = '1105742785';
const String kChronicleVersionCode = '2104150001';
const String kChronicleVersionName = '4.15.0';

const String _yoyoBase = 'https://dzhu.qq.com/yoyo';
const String _peakBase = 'https://dzhu.qq.com/peak';
const String _nativeApiBase = 'https://api.dnfhelper.qq.com';

const String kChronicleWebViewUa =
    'Mozilla/5.0 (Linux; Android 13; 23113RKC6C Build/TKQ1.220829.002; wv) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/134.0.0.0 Mobile Safari/537.36 '
    'GH_QQConnect GameHelper_$kChronicleSubGameId/$kChronicleVersionCode';

String _rfc3986Encode(String input) {
  return Uri.encodeComponent(input)
      .replaceAll('(', '%28')
      .replaceAll(')', '%29')
      .replaceAll('~', '%7E')
      .replaceAll('!', '%21')
      .replaceAll('*', '%2A')
      .replaceAll("'", '%27');
}

/// Exact Chronicle 4.0 HMAC-SHA1 signature algorithm (`umi.5ddee7ce.js`).
String signChronicleRequest(
  String method,
  String path,
  Map<String, String> params,
) {
  final keys = params.keys.toList()..sort();
  final sortedQuery = keys.map((k) => '$k=${params[k]}').join('&');
  final baseStr =
      '${method.toUpperCase()}&${_rfc3986Encode(path)}&${_rfc3986Encode(sortedQuery)}';
  final hmac = Hmac(sha1, utf8.encode(kChronicleHmacSecret));
  final digest = hmac.convert(utf8.encode(baseStr));
  return base64Encode(digest.bytes);
}

String buildClsqVerifyHeader(String token, String uin, String userId) {
  return base64Encode(utf8.encode('$token;$uin;$userId'));
}

/// Extract a valid circle ID (`cleId` / `cirId`) from `/circle/getrecocirclelist` or `/circle/getgamecircle`.
/// Official API returns `data` as a JSON array directly (with `cleId`), while older mocks may nest `data.list`.
String? extractCircleIdFromPayload(dynamic payload) {
  if (payload is! Map) return null;
  final data = payload['data'];
  final candidates = <dynamic>[
    if (data is List) data,
    if (data is Map) ...[data['list'], data['circles'], data['items']],
    payload['list'],
  ];
  for (final arr in candidates) {
    if (arr is! List) continue;
    for (final item in arr) {
      if (item is! Map) continue;
      final raw =
          item['cleId'] ?? item['cirId'] ?? item['circleId'] ?? item['id'];
      final str = raw?.toString().trim() ?? '';
      if (str.isNotEmpty && str != '0') return str;
    }
  }
  return null;
}

/// Extract the real 10-digit DNF Assistant `uniqueRoleId` from `/game/mainroles` or `/game/allrolelistv2`.
String? extractUniqueRoleIdFromPayload(
  dynamic payload, {
  String? targetRoleId,
}) {
  final matches = <({String uniqueRoleId, String roleId, bool isMain})>[];
  final seen = <Object>{};

  void walk(dynamic node) {
    if (node == null || (node is! Map && node is! List)) return;
    if (seen.contains(node)) return;
    seen.add(node);

    if (node is List) {
      for (final item in node) {
        walk(item);
      }
      return;
    }

    final obj = node as Map;
    final rawUnique =
        obj['uniqueRoleId'] ?? obj['unique_role_id'] ?? obj['sUniqueRoleId'];
    if (rawUnique != null && rawUnique.toString().trim().isNotEmpty) {
      final uniqueStr = rawUnique.toString().trim();
      final roleStr = (obj['roleId'] ?? obj['sRoleId'] ?? obj['role_id'] ?? '')
          .toString()
          .trim();
      final mainVal =
          obj['isMainRole'] ?? obj['is_main_role'] ?? obj['mainRole'] ?? 0;
      final isMain = int.tryParse(mainVal.toString()) == 1;
      matches.add((uniqueRoleId: uniqueStr, roleId: roleStr, isMain: isMain));
    }
    for (final val in obj.values) {
      if (val is Map || val is List) walk(val);
    }
  }

  walk(payload);
  if (matches.isEmpty) return null;

  final cleanTarget = (targetRoleId ?? '').trim();
  if (cleanTarget.isNotEmpty) {
    for (final m in matches) {
      if (m.roleId == cleanTarget) return m.uniqueRoleId;
    }
  }
  for (final m in matches) {
    if (m.isMain) return m.uniqueRoleId;
  }
  return matches.first.uniqueRoleId;
}

String _formatLocalDateYmd([DateTime? date]) {
  final d = date ?? DateTime.now();
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

String _encodeForm(Map<String, String> params) {
  return params.entries
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
      )
      .join('&');
}

int? _asInt(dynamic v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

typedef SubLogCallback = void Function(RunLogLevel level, String message);
typedef SleepFn = Future<void> Function(Duration duration);

class _ChronicleRequest {
  _ChronicleRequest({
    required AccountProfile account,
    required DnfHelperCredentials helper,
    required this.fetcher,
    String? sessionOpenid,
    String? sessionAccessToken,
  }) {
    final rawUin = helper.uin ?? account.uin ?? '';
    uin = RegExp(r'^\d{5,15}$').hasMatch(rawUin)
        ? rawUin
        : rawUin.replaceFirst(RegExp(r'^QC:', caseSensitive: false), '');
    userId = helper.userId.trim();
    token = helper.token.trim();
    // The native API requires a client identifier. Use the stable account ID
    // to generate one without collecting device hardware identifiers.
    nativeClientId = sha256
        .convert(utf8.encode('dnf-helper-native:${account.id}:$userId'))
        .toString()
        .substring(0, 32);
    sPartition = account.areaId.trim();
    sRoleId = account.roleId.trim();
    uniqueRoleId =
        (helper.uniqueRoleId.isNotEmpty ? helper.uniqueRoleId : sRoleId).trim();
    appOpenid = (helper.openid ?? sessionOpenid ?? '').trim();
    accessToken = (helper.accessToken ?? sessionAccessToken ?? '').trim();

    final kcCookieParts = <String>['acctype=qc'];
    if (uin.isNotEmpty) kcCookieParts.add('uin=o0$uin');
    if (appOpenid.isNotEmpty) {
      kcCookieParts.addAll([
        'openid=$appOpenid',
        'openId=$appOpenid',
        'appOpenid=$appOpenid',
        'appOpenId=$appOpenid',
      ]);
    }
    if (accessToken.isNotEmpty) {
      kcCookieParts.addAll([
        'access_token=$accessToken',
        'accessToken=$accessToken',
      ]);
    }
    kcCookieParts.addAll(['appid=$kChronicleAppId', 'appId=$kChronicleAppId']);
    final kcCookieHeader = appOpenid.isNotEmpty && accessToken.isNotEmpty
        ? kcCookieParts.join('; ')
        : '';

    baseHeaders = <String, String>{
      'Clsq-Verify': buildClsqVerifyHeader(token, uin, userId),
      'Referer': 'https://dzhu.qq.com/fe/dnf/calculation4.0/',
      'Origin': 'https://dzhu.qq.com',
      'User-Agent': kChronicleWebViewUa,
      if (kcCookieHeader.isNotEmpty) 'Cookie': kcCookieHeader,
    };

    subGameId = helper.cGameId.isNotEmpty
        ? helper.cGameId
        : kChronicleSubGameId;
  }

  final FetcherFn fetcher;
  late final String uin,
      userId,
      token,
      sPartition,
      sRoleId,
      appOpenid,
      accessToken,
      subGameId;
  late String uniqueRoleId;
  late final Map<String, String> baseHeaders;
  late final String nativeClientId;

  Future<Map<String, dynamic>> nativePost(
    String subPath, [
    Map<String, String> extra = const {},
  ]) async {
    final payload = <String, String>{
      'userId': userId,
      'token': token,
      'cGameId': kChronicleGameId,
      'cCurrentGameId': subGameId,
      'cDeviceId': nativeClientId,
      'cChannelId': '2',
      'gameId': kChronicleGameId,
      'cLoginType': '1',
      'cSystem': 'android',
      'cClientVersionCode': kChronicleVersionCode,
      'cClientVersionName': kChronicleVersionName,
      'cRand': DateTime.now().millisecondsSinceEpoch.toString(),
      'uin': uin,
      ...extra,
    };
    final res = await fetcher(
      '$_nativeApiBase$subPath',
      method: 'POST',
      headers: {
        'Clsq-Verify': buildClsqVerifyHeader(token, uin, userId),
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'User-Agent': 'GameHelper/$kChronicleVersionName Android',
      },
      body: _encodeForm(payload),
      followRedirects: true,
    );
    final text = res.textUtf8();
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {
      'returnCode': -1,
      'returnMsg': text.length > 200 ? text.substring(0, 200) : text,
    };
  }

  Future<void> resolveRole([SubLogCallback? onSubLog]) async {
    if (uniqueRoleId.isEmpty || uniqueRoleId == sRoleId) {
      final probes = <({String ep, Map<String, String> ex})>[
        (ep: '/game/mainroles', ex: const {}),
        (ep: '/game/allrolelistv2', ex: {'targetUserId': userId}),
        (ep: '/game/allrolelist', ex: {'targetUserId': userId}),
      ];
      for (final p in probes) {
        try {
          final roleRes = await nativePost(p.ep, p.ex);
          final resolved = extractUniqueRoleIdFromPayload(
            roleRes,
            targetRoleId: sRoleId,
          );
          if (resolved != null && resolved != sRoleId) {
            uniqueRoleId = resolved;
            onSubLog?.call(
              RunLogLevel.info,
              '编年有礼 4.0：已自动解析助手 uniqueRoleId=$uniqueRoleId',
            );
            break;
          }
        } catch (_) {}
      }
    }
  }

  Map<String, String> buildPeakFo() => {
    'userId': userId,
    'gameId': kChronicleGameId,
    'sPartition': sPartition,
    'sRoleId': sRoleId,
    'game_code': 'dnf',
    'token': token,
    'uin': uin,
    'uniqueRoleId': uniqueRoleId,
    'openid': '',
    if (appOpenid.isNotEmpty) 'appOpenid': appOpenid,
    if (accessToken.isNotEmpty) 'accessToken': accessToken,
  };

  Map<String, String> buildBaseFo() => {
    ...buildPeakFo(),
    'cGameId': subGameId,
    'cCurrentGameId': subGameId,
    'cSystem': 'android',
    'cClientVersionCode': kChronicleVersionCode,
    'cClientVersionName': kChronicleVersionName,
  };

  Future<Map<String, dynamic>> yoyoPost(
    String subPath, [
    Map<String, String> extra = const {},
  ]) async {
    final path = '/yoyo$subPath';
    final payload = <String, String>{
      ...buildBaseFo(),
      ...extra,
      'cRand': DateTime.now().millisecondsSinceEpoch.toString(),
      'tghappid': kChronicleTghAppId,
    };
    final sig = signChronicleRequest('POST', path, payload);
    final body = _encodeForm({...payload, 'sig': sig});
    final res = await fetcher(
      '$_yoyoBase$subPath',
      method: 'POST',
      headers: {
        ...baseHeaders,
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      },
      body: body,
      followRedirects: true,
    );
    final text = res.textUtf8();
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {
      'returnCode': -1,
      'returnMsg': text.length > 200 ? text.substring(0, 200) : text,
    };
  }
}

class ChroniclePartnerSession {
  const ChroniclePartnerSession({
    required this.account,
    required this.fetcher,
    this.sessionOpenid,
    this.sessionAccessToken,
  });

  final AccountProfile account;
  final FetcherFn fetcher;
  final String? sessionOpenid;
  final String? sessionAccessToken;

  Future<_ChronicleRequest> _request() async {
    final helper = account.helperAuth;
    if (helper == null || !helper.isValid) {
      throw _PartnerException('${account.displayName} 请先登录 DNF 助手');
    }
    final request = _ChronicleRequest(
      account: account,
      helper: helper,
      fetcher: fetcher,
      sessionOpenid: sessionOpenid,
      sessionAccessToken: sessionAccessToken,
    );
    await request.resolveRole();
    return request;
  }

  Future<({ChroniclePartnerInfo? info, String? message})> queryPartner() async {
    try {
      final request = await _request();
      final info = await _getPartnerStatus(request, account.displayName);
      return (info: info, message: null);
    } on _PartnerException catch (error) {
      return (info: null, message: error.message);
    } catch (_) {
      return (info: null, message: '暂时无法连接编年有礼服务');
    }
  }
}

class _PartnerException implements Exception {
  const _PartnerException(this.message);
  final String message;
}

typedef ChroniclePartnerInfo = ({
  bool hasPartner,
  String partnerUserId,
  String partnerEncodeUserId,
  String partnerNickname,
});

bool? _partnerFlag(dynamic value) {
  if (value is bool) return value;
  return switch (_asInt(value)) {
    0 => false,
    1 => true,
    _ => null,
  };
}

Future<String> _getPartnerEncodeId(
  _ChronicleRequest request,
  String name,
) async {
  final response = await request.yoyoPost('/dnf/getcheatguardbinding');
  final data = response['data'];
  if (_asInt(response['returnCode']) != 0 ||
      data is! Map ||
      _partnerFlag(data['is_allow_enter']) != true ||
      _partnerFlag(data['is_need_transfer']) == true) {
    throw _PartnerException('$name 暂时无法进入编年有礼，请检查助手登录与活动资格');
  }
  final id = data['encodeUserId']?.toString().trim() ?? '';
  if (id.isEmpty) {
    throw _PartnerException('$name 未取得编年有礼邀请标识');
  }
  return id;
}

Future<ChroniclePartnerInfo> _getPartnerStatus(
  _ChronicleRequest request,
  String name,
) async {
  final response = await request.yoyoPost('/dnf/getusertasklist');
  final data = response['data'];
  if (_asInt(response['returnCode']) != 0 || data is! Map) {
    throw _PartnerException('$name 无法查询搭档状态，请检查助手登录');
  }
  final hasPartner = _partnerFlag(data['hasPartner']);
  if (hasPartner == null) {
    throw _PartnerException('$name 的搭档状态不可用，请稍后重试');
  }
  return (
    hasPartner: hasPartner,
    partnerUserId: data['pUserId']?.toString().trim() ?? '',
    partnerEncodeUserId: data['pEncodeUserId']?.toString().trim() ?? '',
    partnerNickname: data['pNickname']?.toString().trim() ?? '',
  );
}

/// Binds two locally authorized accounts through the Chronicle 4.0 invite flow.
/// The official bind operation establishes a reciprocal partnership in one call.
Future<({bool ok, String message})> bindChroniclePartners({
  required ChroniclePartnerSession first,
  required ChroniclePartnerSession second,
}) async {
  final firstName = first.account.displayName;
  final secondName = second.account.displayName;
  bool matches(ChroniclePartnerInfo status, String userId, String encodeId) =>
      status.hasPartner &&
      (status.partnerUserId == userId ||
          status.partnerEncodeUserId == encodeId);

  try {
    if (first.account.id == second.account.id) {
      return (ok: false, message: '请选择两个不同的 QQ 账号');
    }
    final a = await first._request();
    final b = await second._request();
    if (a.userId == b.userId || (a.uin.isNotEmpty && a.uin == b.uin)) {
      return (ok: false, message: '请选择两个不同的 QQ 账号');
    }
    final aId = await _getPartnerEncodeId(a, firstName);
    final bId = await _getPartnerEncodeId(b, secondName);
    if (aId == bId) {
      return (ok: false, message: '两个账号的编年邀请标识相同');
    }
    final aStatus = await _getPartnerStatus(a, firstName);
    final bStatus = await _getPartnerStatus(b, secondName);
    if (matches(aStatus, b.userId, bId) && matches(bStatus, a.userId, aId)) {
      return (ok: true, message: '双方已互为编年有礼搭档');
    }
    if (aStatus.hasPartner || bStatus.hasPartner) {
      return (ok: false, message: '至少一个账号已有搭档，请先在官方活动页面确认搭档关系');
    }

    // A network interruption can occur after the official service has processed
    // the bind. Query both sides before reporting the outcome or allowing retry.
    Map<String, dynamic>? bindResponse;
    try {
      bindResponse = await a.yoyoPost('/dnf/binduserpartner', {
        'pEncodeUserId': bId,
        'isBind': '1',
      });
    } catch (_) {}
    try {
      final afterA = await _getPartnerStatus(a, firstName);
      final afterB = await _getPartnerStatus(b, secondName);
      if (matches(afterA, b.userId, bId) && matches(afterB, a.userId, aId)) {
        return (ok: true, message: '编年有礼搭档绑定成功');
      }
    } catch (_) {
      return (ok: false, message: '绑定结果暂时无法确认，请稍后重新查询');
    }
    final code = _asInt(bindResponse?['result']);
    return (
      ok: false,
      message: code == null || code == 0
          ? '双方搭档状态尚未确认，请稍后重试'
          : '官方绑定失败（$code），请检查活动资格和搭档状态',
    );
  } on _PartnerException catch (e) {
    return (ok: false, message: e.message);
  } catch (_) {
    return (ok: false, message: '无法连接编年有礼服务，请稍后重试');
  }
}

Future<StepExecutionResult> runChronicleAutomation({
  required AccountProfile account,
  required String activityId,
  required String activityName,
  required String stepId,
  required String stepName,
  required ChronicleStepConfig config,
  required FetcherFn fetcher,
  String? sessionOpenid,
  String? sessionAccessToken,
  SubLogCallback? onSubLog,
  SleepFn? sleep,
}) async {
  final sw = Stopwatch()..start();
  final timestamp = DateTime.now().toIso8601String();
  final helper = account.helperAuth;
  final delay = sleep ?? Future<void>.delayed;

  if (helper == null || !helper.isValid) {
    return StepExecutionResult(
      stepId: stepId,
      stepName: stepName,
      activityId: activityId,
      activityName: activityName,
      outcome: StepOutcome.notQualified,
      retCode: 'NO_HELPER_TOKEN',
      message: '尚未配置 DNF 助手凭据（userId / token），请先在「账号」页点击「QQ 一码双登」',
      rewards: const [],
      rawPreview: 'missing helperAuth.userId or helperAuth.token',
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }

  final request = _ChronicleRequest(
    account: account,
    helper: helper,
    fetcher: fetcher,
    sessionOpenid: sessionOpenid,
    sessionAccessToken: sessionAccessToken,
  );
  await request.resolveRole(onSubLog);
  final userId = request.userId;
  final sRoleId = request.sRoleId;
  final uniqueRoleId = request.uniqueRoleId;
  final accessToken = request.accessToken;
  final subGameId = request.subGameId;
  final nativePost = request.nativePost;
  final yoyoPost = request.yoyoPost;
  final buildPeakFo = request.buildPeakFo;
  final baseHeaders = request.baseHeaders;

  Future<Map<String, dynamic>> peakGet(
    String subPath, [
    Map<String, String> extra = const {},
  ]) async {
    final path = '/peak$subPath';
    final query = <String, String>{
      ...buildPeakFo(),
      ...extra,
      'appidTask': kChronicleAppIdTask,
      'cRand': DateTime.now().millisecondsSinceEpoch.toString(),
      'tghappid': kChronicleTghAppId,
    };
    final sig = signChronicleRequest('GET', path, query);
    final qs = _encodeForm({...query, 'sig': sig});
    final res = await fetcher(
      '$_peakBase$subPath?$qs',
      method: 'GET',
      headers: baseHeaders,
      followRedirects: true,
    );
    final text = res.textUtf8();
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {
      'code': -1,
      'msg_err': text.length > 200 ? text.substring(0, 200) : text,
    };
  }

  String? cachedMomentId;
  Future<String?> fetchSampleMomentId() async {
    if (cachedMomentId != null) return cachedMomentId;
    final endpoints = <({String ep, Map<String, String> ex})>[
      (ep: '/moment/getlastmoment', ex: {'page': '1', 'pageSize': '10', 'num': '10'}),
      (ep: '/moment/cirrecomoments', ex: {'page': '1', 'pageSize': '10', 'num': '10'}),
      (ep: '/moment/home', ex: {'page': '1', 'pageSize': '10', 'num': '10', 'type': '0'}),
      (ep: '/moment/feedlist', ex: {'page': '1', 'pageSize': '10', 'num': '10', 'type': '0'}),
    ];
    for (final item in endpoints) {
      final feed = await nativePost(item.ep, item.ex);
      final data = feed['data'];
      final candidates = <dynamic>[
        if (data is Map) ...[
          data['list'],
          data['moments'],
          data['momentList'],
          data['feedList'],
          data['feeds'],
          data['items'],
        ],
        feed['list'],
        if (data is List) data,
      ];
      for (final arr in candidates) {
        if (arr is List && arr.isNotEmpty && arr.first is Map) {
          final first = arr.first as Map;
          final nested = first['moment'] is Map ? first['moment'] as Map : first;
          final id = (nested['momentId'] ??
                  nested['id'] ??
                  nested['iId'] ??
                  first['momentId'] ??
                  first['id'] ??
                  '')
              .toString();
          if (id.isNotEmpty) {
            cachedMomentId = id;
            return id;
          }
        }
      }
    }
    return null;
  }

  bool isContentBrowseTask(Map<String, dynamic> task) =>
      _asInt(task['mActionId']) == 43 ||
      RegExp(r'(?:浏览|阅读).*(?:内容|文章|资讯)').hasMatch((task['name'] ?? '').toString());

  Future<bool> executeNativeBehavior(Map<String, dynamic> task) async {
    final name = (task['name'] ?? '').toString();
    final actionId = (task['mActionId'] ?? '').toString();

    if (isContentBrowseTask(task)) {
      final browsed = await browseChronicleContent(
        nativePost: nativePost,
        gameId: kChronicleGameId,
        subGameId: subGameId,
        delay: delay,
        onLog: onSubLog,
      );
      if (!browsed) return false;
    } else if (RegExp(r'排行').hasMatch(name)) {
      final locRes = await yoyoPost('/share/getalllocations');
      final profRes = await yoyoPost(
        '/share/getlbsprofessionlist',
        {'gameId': kChronicleGameId},
      );
      final locList = locRes['data'] is List ? locRes['data'] as List : const [];
      final profData = profRes['data'];
      final jobList =
          profData is Map && profData['jobList'] is List
              ? profData['jobList'] as List
              : const [];
      final code = locList.isNotEmpty && locList.first is Map
          ? ((locList.first as Map)['fullId'] ?? '440000').toString()
          : '440000';
      final roleJobId = jobList.isNotEmpty && jobList.first is Map
          ? ((jobList.first as Map)['szCareerId'] ?? '0').toString()
          : '0';
      final rankRes = await yoyoPost('/share/getlbsranklist', {
        'gameId': kChronicleGameId,
        'type': '1',
        'roleJobId': roleJobId,
        'code': code,
        'isShare': '1',
      });
      onSubLog?.call(
        RunLogLevel.info,
        '编年行为[查看地区排行榜] => code=$code, ret=${rankRes['returnCode'] ?? rankRes['result'] ?? 'ok'}',
      );
    } else if (actionId == '045' || RegExp(r'圈子').hasMatch(name)) {
      // 1. 模拟点击底部「发现」Tab (FindMainMomentFragment -> MomentFindRecyclerAdapter)
      final reco = await nativePost('/circle/getrecocirclelist', {
        'userId': userId,
        'gameId': subGameId,
        'dstType': '1',
      });
      var cleId = extractCircleIdFromPayload(reco);
      if (cleId == null) {
        final gameCircles = await nativePost('/circle/getgamecircle', {
          'gameId': subGameId,
          'timeStamp': '0',
        });
        cleId = extractCircleIdFromPayload(gameCircles);
      }
      // 4714 为 DNF 端游(10014)「互助问答」真实圈子 ID，避免回退到无效 ID 1
      cleId ??= '4714';

      await nativePost('/moment/hottopiclist', {
        'gameId': kChronicleGameId,
        'userId': userId,
        'tagId': '4',
        'fromIds': '',
      });
      if (sRoleId.isNotEmpty) {
        await nativePost('/game/chatgroups', {
          'roleId': sRoleId,
          'gameId': subGameId,
          'apiVersion': '2',
        });
      }

      // 2. 模拟进入圈子详情页 (CircleFragment / CircleDetailMomentListPage: /circle/detail + /circle/momentlist)
      final detail = await nativePost('/circle/detail', {
        'gameId': subGameId,
        'cleId': cleId,
      });
      final feedRes = await nativePost('/circle/momentlist', {
        'gameId': subGameId,
        'cleId': cleId,
        'fromId': '0',
        'fromIds': '',
        'fromTime': '0',
        'sortType': '0',
        'apiVersion': '0',
        'cornerVersion': 'v2',
      });
      onSubLog?.call(
        RunLogLevel.info,
        '编年行为[发现/进入圈子详细页] => gameId=$subGameId, cleId=$cleId, detailRet=${detail['returnCode'] ?? detail['result'] ?? 'ok'}, feedRet=${feedRes['returnCode'] ?? feedRes['result'] ?? 'ok'}',
      );
    } else if (RegExp(r'点赞|点个赞').hasMatch(name)) {
      final momentId = await fetchSampleMomentId();
      final likeRes = await nativePost('/moment/like', {
        'momentId': ?momentId,
        'roleId': sRoleId,
        'type': '1',
      });
      onSubLog?.call(
        RunLogLevel.info,
        '编年行为[动态点赞] => momentId=${momentId ?? 'default'}, ret=${likeRes['returnCode'] ?? likeRes['result'] ?? 'ok'}',
      );
    } else if (RegExp(r'分享|周报').hasMatch(name)) {
      final shareRes = await nativePost('/user/sharecallback', {
        'source': RegExp(r'周报').hasMatch(name) ? 'weekreport' : 'moment',
        'action': '1',
        'id': actionId.isNotEmpty ? actionId : '1',
      });
      onSubLog?.call(
        RunLogLevel.info,
        '编年行为[分享回调:$name] => ret=${shareRes['returnCode'] ?? shareRes['result'] ?? 'ok'}',
      );
    } else if (RegExp(r'浏览|阅读|资讯|内容|动态').hasMatch(name)) {
      final momentId = await fetchSampleMomentId();
      if (momentId != null) {
        final detailRes =
            await nativePost('/moment/detail', {'momentId': momentId});
        onSubLog?.call(
          RunLogLevel.info,
          '编年行为[浏览动态] => momentId=$momentId, ret=${detailRes['returnCode'] ?? detailRes['result'] ?? 'ok'}',
        );
      } else {
        final browsed = await browseChronicleContent(
          nativePost: nativePost,
          gameId: kChronicleGameId,
          subGameId: subGameId,
          delay: delay,
          onLog: onSubLog,
        );
        if (!browsed) return false;
      }
    }

    if (actionId.isNotEmpty) {
      final rep = await yoyoPost('/dnf/actionreport', {'actionId': actionId});
      final repCode = rep['returnCode'] ?? rep['result'] ?? 'ok';
      final repMsg = (rep['returnMsg'] ?? rep['msg'] ?? '').toString().trim();
      onSubLog?.call(
        RunLogLevel.info,
        '编年上报 actionreport【${name.isNotEmpty ? name : actionId}】(actionId=$actionId) => ret=$repCode${repMsg.isNotEmpty ? ' ($repMsg)' : ''}',
      );
    }
    return true;
  }

  final rewards = <String>[];
  var claimedExpCount = 0;
  var claimedGiftCount = 0;
  var reportedCount = 0;
  var pendingContentTask = false;
  var pendingContentReward = false;

  try {
    final taskRes = await yoyoPost('/dnf/getusertasklist');
    if (_asInt(taskRes['returnCode']) == -30003) {
      final raw = jsonEncode(taskRes);
      return StepExecutionResult(
        stepId: stepId,
        stepName: stepName,
        activityId: activityId,
        activityName: activityName,
        outcome: StepOutcome.authExpired,
        retCode: '-30003',
        message: 'DNF 助手登录态失效（token 过期或已在手机/模拟器另行登录），请在账号页点击「QQ 一码双登」刷新',
        rewards: const [],
        rawPreview: raw.length > 260 ? raw.substring(0, 260) : raw,
        durationMs: sw.elapsedMilliseconds,
        timestamp: timestamp,
      );
    }

    List<Map<String, dynamic>> extractTasks(Map<String, dynamic> resObj) {
      final data = resObj['data'];
      if (data is! Map) return [];
      final all = <Map<String, dynamic>>[];
      for (final key in const [
        'taskList',
        'dailyTaskList',
        'weeklyTaskList',
        'tasks',
        'list',
      ]) {
        final arr = data[key];
        if (arr is List) {
          all.addAll(arr.whereType<Map<String, dynamic>>());
        }
      }
      return all;
    }

    var tasks = extractTasks(taskRes);
    onSubLog?.call(
      RunLogLevel.info,
      '编年有礼 4.0：读取到 ${tasks.length} 个任务项（uniqueRoleId=$uniqueRoleId，accessToken=${accessToken.isNotEmpty ? '有' : '无'}）',
    );

    // 2. Report unfinished non-game tasks
    if (config.reportBehaviors) {
      final unfinished = tasks.where((t) {
        final mStatus = _asInt(t['mStatus']);
        final mActionId = (t['mActionId'] ?? '').toString();
        final name = (t['name'] ?? '').toString();
        return mStatus == 0 &&
            mActionId.isNotEmpty &&
            mActionId != '001' &&
            !RegExp(r'签到|地下城|登录游戏|在线|通关').hasMatch(name);
      }).toList();

      var contentReported = false;
      for (final task in unfinished) {
        if (await executeNativeBehavior(task)) {
          reportedCount++;
          if (isContentBrowseTask(task)) contentReported = true;
        }
        await delay(const Duration(milliseconds: 600));
      }

      if (unfinished.isNotEmpty) {
        final refreshed = await yoyoPost('/dnf/getusertasklist');
        final refreshedList = extractTasks(refreshed);
        if (refreshedList.isNotEmpty) {
          tasks = refreshedList;
        }
        // Native reading records can reach the activity service asynchronously.
        // Recheck the official state without repeating the browsing requests.
        if (contentReported) {
          for (final seconds in [1, 2]) {
            if (!tasks.any((task) =>
                isContentBrowseTask(task) && _asInt(task['mStatus']) == 0)) {
              break;
            }
            await delay(Duration(seconds: seconds));
            final next = extractTasks(await yoyoPost('/dnf/getusertasklist'));
            if (next.isNotEmpty) tasks = next;
          }
        }
        if (tasks.isNotEmpty) {
          for (final u in unfinished) {
            final uId = (u['mActionId'] ?? '').toString();
            final after = tasks.cast<Map<String, dynamic>?>().firstWhere(
                  (t) => (t?['mActionId'] ?? '').toString() == uId,
                  orElse: () => null,
                );
            if (after != null && _asInt(after['mStatus']) != 2) {
              onSubLog?.call(
                RunLogLevel.warn,
                '编年任务【${after['name'] ?? uId}】(actionId=$uId, taskType=${after['taskType'] ?? ''}) 上报后状态仍为 mStatus=${after['mStatus']}，jumpUrl=${after['jumpUrl'] ?? ''}',
              );
            }
          }
        }
      }
      pendingContentTask = tasks.any(
        (task) => isContentBrowseTask(task) && _asInt(task['mStatus']) == 0,
      );
    }

    // 3. Claim task exp
    var signTaskClaimed = false;
    if (config.claimTasks) {
      for (final task in tasks) {
        final name = (task['name'] ?? '').toString();
        final mActionId = (task['mActionId'] ?? '').toString();
        final mStatus = _asInt(task['mStatus']);
        final mExp = _asInt(task['mExp']) ?? 0;
        final isSignTask = mActionId == '001' || RegExp(r'签到').hasMatch(name);

        if (mActionId.isNotEmpty &&
            (mStatus == 2 || (isSignTask && mStatus == 0))) {
          final claim = await yoyoPost('/dnf/doactionincrexp', {
            'actionId': mActionId,
            'accType': 'qc',
            if (accessToken.isNotEmpty) 'accessToken': accessToken,
          });
          if (_asInt(claim['result']) == 0 ||
              _asInt(claim['returnCode']) == 0) {
            claimedExpCount++;
            if (isSignTask) signTaskClaimed = true;
            rewards.add('${name.isNotEmpty ? name : mActionId} (+$mExp经验)');
            onSubLog?.call(RunLogLevel.success, '编年领经验成功：【$name】+$mExp');
          } else {
            if (isContentBrowseTask(task)) pendingContentReward = true;
            onSubLog?.call(
              RunLogLevel.info,
              '编年任务【$name】：${claim['returnMsg'] ?? claim['msg'] ?? '不可领取'}',
            );
          }
          await delay(const Duration(milliseconds: 450));
        }

        final pActionId = (task['pActionId'] ?? '').toString();
        final pStatus = _asInt(task['pStatus']);
        final pExp = _asInt(task['pExp']) ?? 0;
        if (pActionId.isNotEmpty && pStatus == 2) {
          final claimP = await yoyoPost('/dnf/doactionincrexp', {
            'actionId': pActionId,
            'accType': 'qc',
            if (accessToken.isNotEmpty) 'accessToken': accessToken,
          });
          if (_asInt(claimP['result']) == 0 ||
              _asInt(claimP['returnCode']) == 0) {
            claimedExpCount++;
            rewards.add(
              '搭档奖励:${name.isNotEmpty ? name : pActionId} (+$pExp经验)',
            );
            onSubLog?.call(RunLogLevel.success, '编年搭档奖励成功：【$name】+$pExp');
          }
          await delay(const Duration(milliseconds: 450));
        }
      }
    }

    // 4. Daily & cumulative sign-in gifts
    if (config.claimSign) {
      final todayYmd = _formatLocalDateYmd();
      final results = await Future.wait([
        yoyoPost('/dnf/getmonthsigngifts'),
        peakGet('/list/sign'),
      ]);
      final monthSignRes = results[0];
      final signListRes = results[1];
      final signGifts = signListRes['gifts'] is List
          ? (signListRes['gifts'] as List)
              .whereType<Map<String, dynamic>>()
              .toList()
          : <Map<String, dynamic>>[];

      final claimedSignKeys = <String>{};
      Future<void> claimOneSignGift(
        String amsid,
        String dateStr,
        String label,
      ) async {
        final key = '$amsid:$dateStr';
        if (amsid.isEmpty || claimedSignKeys.contains(key)) return;
        claimedSignKeys.add(key);

        final sendRes = await peakGet('/send/sign', {
          'amsid': amsid,
          'date': dateStr,
          'num': '1',
        });
        if (sendRes['msg'] == 'success' || _asInt(sendRes['code']) == 200) {
          claimedGiftCount++;
          rewards.add(label);
          onSubLog?.call(RunLogLevel.success, '编年每日签到礼包领取成功：$label');
        } else {
          onSubLog?.call(
            RunLogLevel.warn,
            '编年签到礼包【$label】：${sendRes['msg_err'] ?? sendRes['msg'] ?? sendRes['code']} (code=${sendRes['code'] ?? ''})',
          );
        }
        await delay(const Duration(milliseconds: 500));
      }

      final monthData = monthSignRes['data'];
      Map<String, dynamic>? todayMonthItem;
      if (monthData is Map) {
        for (final v in monthData.values) {
          if (v is Map<String, dynamic> && v['isToday'] == true) {
            todayMonthItem = v;
            break;
          }
        }
        todayMonthItem ??= monthData[todayYmd] is Map<String, dynamic>
            ? monthData[todayYmd] as Map<String, dynamic>
            : null;
      } else if (monthData is List) {
        for (final v in monthData.whereType<Map<String, dynamic>>()) {
          if (v['isToday'] == true || v['sDays']?.toString() == todayYmd) {
            todayMonthItem = v;
            break;
          }
        }
      }

      if (todayMonthItem != null) {
        if (_asInt(todayMonthItem['signStatus']) == 0 && !signTaskClaimed) {
          final signExp = await yoyoPost('/dnf/doactionincrexp', {
            'actionId': '001',
            'accType': 'qc',
            if (accessToken.isNotEmpty) 'accessToken': accessToken,
          });
          if (_asInt(signExp['result']) == 0 ||
              _asInt(signExp['returnCode']) == 0) {
            claimedExpCount++;
            signTaskClaimed = true;
            final exp = _asInt(todayMonthItem['mExp']) ?? 10;
            rewards.add('DNF助手签到 (+$exp经验)');
            onSubLog?.call(RunLogLevel.success, '编年助手签到成功：+$exp 经验');
          }
          await delay(const Duration(milliseconds: 400));
        }

        if (_asInt(todayMonthItem['giftStatus']) == 0) {
          final itemDays = todayMonthItem['sDays']?.toString();
          final itemCode = todayMonthItem['sLbcode']?.toString();
          Map<String, dynamic>? matchedPeak;
          for (final g in signGifts) {
            if ((itemDays != null &&
                    (g['sDays']?.toString() == itemDays ||
                        g['date']?.toString() == itemDays)) ||
                (itemCode != null && g['sLbcode']?.toString() == itemCode)) {
              matchedPeak = g;
              break;
            }
          }
          final amsid =
              (itemCode ?? matchedPeak?['sLbcode'] ?? '').toString();
          final dateStr =
              (matchedPeak?['date'] ?? itemDays ?? todayYmd).toString();
          final label = (todayMonthItem['sName'] ??
                  matchedPeak?['sName'] ??
                  '今日签到礼包($dateStr)')
              .toString();
          await claimOneSignGift(amsid, dateStr, label);
        }
      }

      for (final gift in signGifts) {
        final st = _asInt(gift['status']);
        final code = (gift['sLbcode'] ?? '').toString();
        if ((st == 0 || st == 3) && code.isNotEmpty) {
          await claimOneSignGift(
            code,
            (gift['date'] ?? gift['sDays'] ?? todayYmd).toString(),
            (gift['sName'] ?? '签到礼包($code)').toString(),
          );
        }
      }

      final cumRes = await yoyoPost('/dnf/signcumulativereward');
      if (_asInt(cumRes['returnCode']) == 0 &&
          _asInt(cumRes['result']) == 0 &&
          cumRes['data'] is List &&
          (cumRes['data'] as List).isNotEmpty) {
        final list = (cumRes['data'] as List).whereType<Map<String, dynamic>>();
        for (final item in list) {
          claimedGiftCount++;
          final label = (item['sAvatarName'] ??
                  item['name'] ??
                  item['giftName'] ??
                  '月累签奖励')
              .toString();
          rewards.add(label);
          onSubLog?.call(RunLogLevel.success, '编年累签奖励领取成功：$label');
        }
      }
    }

    // 5. Claim all unlocked level rewards
    if (config.claimLevelRewards) {
      final basicRes = await peakGet('/list/basic');
      final unclaimed = <({int mold, Map<String, dynamic> gift})>[];
      for (final entry in [
        (mold: 1, key: 'basic1List'),
        (mold: 2, key: 'basic2List'),
      ]) {
        final raw = basicRes[entry.key];
        if (raw is! List) continue;
        for (final gift in raw.whereType<Map<String, dynamic>>()) {
          if (_asInt(gift['isUsed']) == 0 &&
              _asInt(gift['isLock']) == 0 &&
              (gift['sLbCode'] ?? '').toString().isNotEmpty) {
            unclaimed.add((mold: entry.mold, gift: gift));
          }
        }
      }

      if (unclaimed.isNotEmpty) {
        onSubLog?.call(
          RunLogLevel.info,
          '编年有礼 4.0：检测到 ${unclaimed.length} 个未领等级奖励，执行一键领取 (/peak/batchSend/basic)...',
        );
        final batchRes = await peakGet('/batchSend/basic', {'num': '1'});
        final batchSendNum = _asInt(batchRes['sendNum']) ?? 0;
        if (_asInt(batchRes['code']) == 200 && batchSendNum > 0) {
          claimedGiftCount += batchSendNum;
          final batchGifts = batchRes['basicGifts'] is List
              ? (batchRes['basicGifts'] as List)
                  .whereType<Map<String, dynamic>>()
                  .toList()
              : <Map<String, dynamic>>[];
          final names = batchGifts.isNotEmpty
              ? batchGifts
                  .map(
                    (g) => (g['giftName'] ??
                            g['sName'] ??
                            g['name'] ??
                            '等级礼包(${g['sLbCode'] ?? ''})')
                        .toString(),
                  )
                  .toList()
              : unclaimed
                  .map(
                    (u) => (u.gift['giftName'] ??
                            u.gift['sName'] ??
                            '等级礼包(${u.gift['sLbCode']})')
                        .toString(),
                  )
                  .toList();
          rewards.addAll(names);
          onSubLog?.call(
            RunLogLevel.success,
            '编年等级奖励一键领取成功（共 $batchSendNum 个）：${names.join('、')}',
          );
        } else {
          final batchCode = _asInt(batchRes['code']) ?? -1;
          onSubLog?.call(
            RunLogLevel.warn,
            '编年一键领取返回：${batchRes['msg_err'] ?? batchRes['msg'] ?? batchRes['code']} (code=${batchRes['code'] ?? ''})',
          );
          if (batchCode != 51) {
            for (final u in unclaimed) {
              final code = (u.gift['sLbCode'] ?? '').toString();
              if (code.isEmpty) continue;
              final sendRes = await peakGet('/send/basic', {
                'isLock': '0',
                'amsid': code,
                'iLbSel1': (_asInt(u.gift['iLbSel1']) ?? 0).toString(),
                'num': '1',
                'mold': u.mold.toString(),
              });
              if (sendRes['msg'] == 'success' ||
                  _asInt(sendRes['code']) == 200) {
                claimedGiftCount++;
                final label =
                    (u.gift['giftName'] ?? u.gift['sName'] ?? '等级礼包($code)')
                        .toString();
                rewards.add(label);
                onSubLog?.call(RunLogLevel.success, '编年等级奖励领取成功：$label');
              } else {
                onSubLog?.call(
                  RunLogLevel.warn,
                  '编年等级奖励【${u.gift['giftName'] ?? code}】：${sendRes['msg_err'] ?? sendRes['msg'] ?? sendRes['code']}',
                );
              }
              await delay(const Duration(milliseconds: 550));
            }
          }
        }
      }
    }

    final totalClaimed = claimedExpCount + claimedGiftCount;
    var message = totalClaimed > 0
        ? '编年有礼 4.0 完成：上报 $reportedCount 项行为，领取 $claimedExpCount 项经验、$claimedGiftCount 个礼包'
        : '编年有礼 4.0 今日暂无更多可领奖励（已上报 $reportedCount 项行为）';
    if (pendingContentTask) message += '；浏览内容任务尚未完成';
    if (pendingContentReward) message += '；浏览内容经验尚未领取';
    return StepExecutionResult(
      stepId: stepId,
      stepName: stepName,
      activityId: activityId,
      activityName: activityName,
      outcome: totalClaimed > 0
          ? StepOutcome.success
          : pendingContentTask || pendingContentReward
          ? StepOutcome.notQualified
          : StepOutcome.alreadyClaimed,
      retCode: '0',
      message: message,
      rewards: rewards,
      rawPreview:
          'reported=$reportedCount, exp=$claimedExpCount, gifts=$claimedGiftCount',
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  } catch (e) {
    return StepExecutionResult(
      stepId: stepId,
      stepName: stepName,
      activityId: activityId,
      activityName: activityName,
      outcome: StepOutcome.error,
      retCode: null,
      message: '编年有礼 4.0 执行异常：$e',
      rewards: rewards,
      rawPreview: e.toString(),
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }
}

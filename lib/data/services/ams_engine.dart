import 'dart:convert';

import '../../domain/models/account_models.dart';
import '../../domain/models/activity_models.dart';
import '../../domain/models/run_models.dart';
import 'chronicle_engine.dart';
import 'direct_http_client.dart';
import 'gtk_utils.dart';
import 'helper_act_engine.dart';
import 'response_parser.dart';

abstract class CookieResolver {
  Map<String, String> getCookiesForUrl(String url);
}

typedef RoleQueryProvider = Future<DnfRolesQueryResult> Function(String areaId);

class BuiltRequest {
  const BuiltRequest({
    required this.url,
    required this.method,
    required this.headers,
    this.body,
  });

  final String url;
  final String method;
  final Map<String, String> headers;
  final String? body;
}

const String _defaultAmsEndpoint = 'https://comm.ams.game.qq.com/ams/ame/amesvr';
const String _defaultIdeEndpoint = 'https://comm.ams.game.qq.com/ide/';
const String _defaultUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

Map<String, String> _buildTemplateVars(
  AccountProfile account,
  Map<String, String> cookies,
  int? gtk,
) {
  return {
    'uin': account.uin ?? '',
    'area': account.areaId,
    'areaId': account.areaId,
    'roleId': account.roleId,
    'roleName': account.roleName,
    'skey': cookies['skey'] ?? '',
    'p_skey': cookies['p_skey'] ?? '',
    'g_tk': gtk != null ? gtk.toString() : '',
    'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
  };
}

String _extractOrigin(String urlStr) {
  final uri = Uri.tryParse(urlStr);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    return uri.origin;
  }
  return 'https://dnf.qq.com';
}

String _encodeForm(Map<String, String> map) {
  return map.entries
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
      )
      .join('&');
}

BuiltRequest buildStepRequest({
  required AccountProfile account,
  required ActivityConfig activity,
  required ActivityStep step,
  required CookieResolver cookieResolver,
}) {
  if (step.kind == StepKind.ams && step.ams != null) {
    final cfg = step.ams!;
    final baseUrl = (cfg.endpoint?.trim().isNotEmpty ?? false)
        ? cfg.endpoint!.trim()
        : _defaultAmsEndpoint;
    final referer = (cfg.referer?.trim().isNotEmpty ?? false)
        ? cfg.referer!.trim()
        : (activity.url.isNotEmpty ? activity.url : 'https://dnf.qq.com/');
    final cookies = cookieResolver.getCookiesForUrl(baseUrl);
    final gtkSecret = pickGtkSecret(cookies);
    final gtk = gtkSecret != null ? computeGtk(gtkSecret) : null;
    final vars = _buildTemplateVars(account, cookies, gtk);

    final query = <String, String>{
      'ameVersion': '0.3',
      'sServiceType': interpolateTemplate(
        cfg.sServiceType.isNotEmpty ? cfg.sServiceType : 'dnf',
        vars,
      ),
      'iActivityId': interpolateTemplate(cfg.iActivityId, vars),
      'sServiceDepartment': 'group_k',
      'sSDID': '',
      'isXhrPost': 'true',
      if (cfg.queryParams != null)
        for (final e in cfg.queryParams!.entries)
          e.key: interpolateTemplate(e.value, vars),
    };

    final form = <String, String>{
      'iActivityId': interpolateTemplate(cfg.iActivityId, vars),
      'iFlowId': interpolateTemplate(cfg.iFlowId, vars),
      'sServiceType': interpolateTemplate(
        cfg.sServiceType.isNotEmpty ? cfg.sServiceType : 'dnf',
        vars,
      ),
      'xhr': '1',
      'xhrPostKey': 'xhr_${DateTime.now().millisecondsSinceEpoch}',
      'isXhrPost': 'true',
      if (gtk != null) 'g_tk': gtk.toString(),
      if (account.areaId.isNotEmpty) 'sArea': account.areaId,
      if (cfg.extraParams != null)
        for (final e in cfg.extraParams!.entries)
          e.key: interpolateTemplate(e.value, vars),
    };

    return BuiltRequest(
      url: '$baseUrl?${_encodeForm(query)}',
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
        'Referer': referer,
        'Origin': _extractOrigin(referer),
        'User-Agent': _defaultUa,
      },
      body: _encodeForm(form),
    );
  }

  if (step.kind == StepKind.ide && step.ide != null) {
    final cfg = step.ide!;
    final baseUrl = (cfg.endpoint?.trim().isNotEmpty ?? false)
        ? cfg.endpoint!.trim()
        : _defaultIdeEndpoint;
    final referer = (cfg.referer?.trim().isNotEmpty ?? false)
        ? cfg.referer!.trim()
        : (activity.url.isNotEmpty ? activity.url : 'https://dnf.qq.com/');
    final cookies = cookieResolver.getCookiesForUrl(baseUrl);
    final gtkSecret = pickGtkSecret(cookies);
    final gtk = gtkSecret != null ? computeGtk(gtkSecret) : null;
    final vars = _buildTemplateVars(account, cookies, gtk);

    var uri = Uri.parse(baseUrl);
    if (cfg.queryParams != null && cfg.queryParams!.isNotEmpty) {
      final mergedQuery = Map<String, String>.from(uri.queryParameters);
      for (final e in cfg.queryParams!.entries) {
        mergedQuery[e.key] = interpolateTemplate(e.value, vars);
      }
      uri = uri.replace(queryParameters: mergedQuery);
    }

    final form = <String, String>{
      'iChartId': interpolateTemplate(cfg.iChartId, vars),
      'iSubChartId': interpolateTemplate(
        (cfg.iSubChartId?.isNotEmpty ?? false) ? cfg.iSubChartId! : cfg.iChartId,
        vars,
      ),
      'sIdeToken': interpolateTemplate(cfg.sIdeToken, vars),
      'e_code': '0',
      'g_code': '0',
      'eas_url': Uri.encodeComponent(cfg.easUrl ?? referer),
      'eas_refer': Uri.encodeComponent(referer),
      if ((cookies['openid']?.isNotEmpty ?? false) &&
          (cookies['access_token']?.isNotEmpty ?? false)) ...{
        'needGopenid': '1',
        'isPreengage': '1',
      },
      if (gtk != null) 'g_tk': gtk.toString(),
      if (cfg.extraParams != null)
        for (final e in cfg.extraParams!.entries)
          e.key: interpolateTemplate(e.value, vars),
    };

    return BuiltRequest(
      url: uri.toString(),
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
        'Referer': referer,
        'Origin': _extractOrigin(referer),
        'User-Agent': _defaultUa,
      },
      body: _encodeForm(form),
    );
  }

  if (step.kind == StepKind.ceiba && step.ceiba != null) {
    final cfg = step.ceiba!;
    final baseEndpoint = (cfg.endpoint?.trim().isNotEmpty ?? false)
        ? cfg.endpoint!.trim()
        : 'https://agw.xinyue.qq.com/amp2.WPESrv/WPEIndex';
    final referer = (cfg.referer?.trim().isNotEmpty ?? false)
        ? cfg.referer!.trim()
        : (activity.url.isNotEmpty ? activity.url : 'https://act.xinyue.qq.com/');
    final cookies = cookieResolver.getCookiesForUrl(baseEndpoint);

    final headers = <String, String>{
      'Content-Type': 'application/json; charset=UTF-8',
      'T-MODE': 'true',
      'Referer': referer,
      'Origin': _extractOrigin(referer),
      'User-Agent': _defaultUa,
    };

    if ((cookies['openid']?.isNotEmpty ?? false) &&
        (cookies['access_token']?.isNotEmpty ?? false)) {
      headers['T-OPENID'] = cookies['openid']!;
      headers['T-APPID'] = cookies['appid'] ?? kDnfQqConnectAppId;
      headers['T-ACCESS-TOKEN'] = cookies['access_token']!;
      headers['T-ACCOUNT-TYPE'] = cookies['acctype'] ?? 'qc';
    } else if ((cookies['uin']?.isNotEmpty ?? false) &&
        (cookies['skey']?.isNotEmpty ?? false)) {
      headers['T-OPENID'] =
          cookies['uin']!.replaceFirst(RegExp(r'^[0o]+', caseSensitive: false), '');
      headers['T-APPID'] = '';
      headers['T-ACCESS-TOKEN'] = cookies['skey']!;
      headers['T-ACCOUNT-TYPE'] = 'qq';
    }

    final innerData = <String, dynamic>{
      'ceiba_plat_id': 'android',
      if (cfg.extraData != null) ...cfg.extraData!,
    };

    final payload = {
      'biz_id': cfg.bizId.isNotEmpty ? cfg.bizId : 'tgclub',
      'act_id': cfg.actId,
      'flow_id': cfg.flowId,
      'data': jsonEncode(innerData),
    };

    final uri = Uri.parse(baseEndpoint).replace(
      queryParameters: {
        ...Uri.parse(baseEndpoint).queryParameters,
        'flowId': cfg.flowId,
        'actId': cfg.actId,
      },
    );

    return BuiltRequest(
      url: uri.toString(),
      method: 'POST',
      headers: headers,
      body: jsonEncode(payload),
    );
  }

  if (step.kind == StepKind.http && step.http != null) {
    final cfg = step.http!;
    final cookies = cookieResolver.getCookiesForUrl(cfg.url);
    final gtkSecret = pickGtkSecret(cookies);
    final gtk = gtkSecret != null ? computeGtk(gtkSecret) : null;
    final vars = _buildTemplateVars(account, cookies, gtk);

    final targetUrl = interpolateTemplate(cfg.url, vars);
    final referer = interpolateTemplate(
      (cfg.referer?.isNotEmpty ?? false)
          ? cfg.referer!
          : (activity.url.isNotEmpty ? activity.url : 'https://dnf.qq.com/'),
      vars,
    );

    final headers = <String, String>{
      'Referer': referer,
      'Origin': _extractOrigin(referer),
      'User-Agent': _defaultUa,
      if (cfg.headers != null)
        for (final e in cfg.headers!.entries)
          e.key: interpolateTemplate(e.value, vars),
    };

    String? body;
    if (cfg.method.toUpperCase() == 'POST') {
      final bodyType = cfg.bodyType;
      if (bodyType == 'form' && cfg.bodyMap != null) {
        final form = <String, String>{
          for (final e in cfg.bodyMap!.entries)
            e.key: interpolateTemplate(e.value, vars),
        };
        body = _encodeForm(form);
        headers.putIfAbsent(
          'Content-Type',
          () => 'application/x-www-form-urlencoded; charset=UTF-8',
        );
      } else if (bodyType == 'json') {
        if (cfg.bodyRaw != null) {
          body = interpolateTemplate(cfg.bodyRaw!, vars);
        } else if (cfg.bodyMap != null) {
          body = jsonEncode({
            for (final e in cfg.bodyMap!.entries)
              e.key: interpolateTemplate(e.value, vars),
          });
        }
        headers.putIfAbsent(
          'Content-Type',
          () => 'application/json; charset=UTF-8',
        );
      } else if (bodyType == 'raw' && cfg.bodyRaw != null) {
        body = interpolateTemplate(cfg.bodyRaw!, vars);
      }
    }

    return BuiltRequest(
      url: targetUrl,
      method: cfg.method.toUpperCase(),
      headers: headers,
      body: body,
    );
  }

  throw StateError('步骤 "${step.name}" 缺少对应类型 (${step.kind.wireValue}) 的配置');
}

Future<StepExecutionResult> _executeIdeAutoBind({
  required AccountProfile account,
  required ActivityConfig activity,
  required ActivityStep step,
  required FetcherFn fetcher,
  required CookieResolver cookieResolver,
  RoleQueryProvider? roleProvider,
}) async {
  final sw = Stopwatch()..start();
  final timestamp = DateTime.now().toIso8601String();
  final cfg = step.ideBind;
  if (cfg == null) {
    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: StepOutcome.error,
      retCode: null,
      message: '缺少 ideBind 配置',
      rewards: const [],
      rawPreview: '',
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }

  final endpoint = (cfg.endpoint?.trim().isNotEmpty ?? false)
      ? cfg.endpoint!.trim()
      : 'https://x6m5.ams.game.qq.com/ide/';
  final referer = (cfg.referer?.trim().isNotEmpty ?? false)
      ? cfg.referer!.trim()
      : (activity.url.isNotEmpty ? activity.url : 'https://dnf.qq.com/');

  final queryStep = ActivityStep(
    id: '${step.id}-query',
    name: '查询绑定大区',
    kind: StepKind.ide,
    ide: IdeStepConfig(
      endpoint: endpoint,
      iChartId: cfg.queryChartId,
      iSubChartId: cfg.queryChartId,
      sIdeToken: cfg.queryToken,
      referer: referer,
      extraParams: const {'query': 'true'},
    ),
  );

  final queryBuilt = buildStepRequest(
    account: account,
    activity: activity,
    step: queryStep,
    cookieResolver: cookieResolver,
  );
  final queryResp = await fetcher(
    queryBuilt.url,
    method: queryBuilt.method,
    headers: queryBuilt.headers,
    body: queryBuilt.body,
    followRedirects: true,
  );
  final queryText = queryResp.textUtf8();
  final queryParsed = parseTencentApiResponse(queryText, queryResp.statusCode);

  if (queryParsed.outcome == StepOutcome.authExpired) {
    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: StepOutcome.authExpired,
      retCode: queryParsed.retCode,
      message: queryParsed.message,
      rewards: const [],
      rawPreview: queryParsed.rawPreview,
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }

  final queryJson = parseLooseJson(queryText);
  final jData = queryJson?['jData'] is Map<String, dynamic>
      ? queryJson!['jData'] as Map<String, dynamic>
      : null;
  final bindData = (jData?['bindarea'] is Map<String, dynamic>
          ? jData!['bindarea'] as Map<String, dynamic>
          : null) ??
      (jData?['data'] is Map<String, dynamic>
          ? jData!['data'] as Map<String, dynamic>
          : null) ??
      jData;

  final existingArea = (bindData?['Farea'] ??
          bindData?['FPartition'] ??
          bindData?['area'] ??
          bindData?['partition'] ??
          bindData?['sArea'] ??
          '')
      .toString();
  final existingRole = (bindData?['FroleName'] ??
          bindData?['roleName'] ??
          bindData?['sRoleName'] ??
          '')
      .toString();

  if (existingArea.isNotEmpty && existingArea != '0') {
    var decodedRole = existingRole;
    try {
      decodedRole = Uri.decodeComponent(existingRole);
    } catch (_) {}
    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: StepOutcome.alreadyClaimed,
      retCode: '0',
      message:
          '该活动已绑定大区 (area=$existingArea${decodedRole.isNotEmpty ? ', $decodedRole' : ''})，无需重复绑定',
      rewards: const [],
      rawPreview: queryParsed.rawPreview,
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }

  if (account.areaId.isEmpty || account.roleId.isEmpty) {
    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: StepOutcome.notQualified,
      retCode: 'NO_DEFAULT_ROLE',
      message: '活动未绑定角色，且尚未在「账号」页保存默认大区和角色',
      rewards: const [],
      rawPreview: queryParsed.rawPreview,
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }

  if (roleProvider == null) {
    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: StepOutcome.error,
      retCode: null,
      message: '缺少角色签名服务，无法自动提交绑定',
      rewards: const [],
      rawPreview: '',
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }

  final roleInfo = await roleProvider(account.areaId);
  if (!roleInfo.ok ||
      (roleInfo.checkparam?.isEmpty ?? true) ||
      (roleInfo.md5str?.isEmpty ?? true)) {
    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: StepOutcome.notQualified,
      retCode: roleInfo.retCode ?? 'ACI_FAIL',
      message: '自动绑角前拉取角色签名失败：${roleInfo.message}',
      rewards: const [],
      rawPreview: roleInfo.rawPreview ?? '',
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }

  DnfRoleInfo? matched;
  for (final r in roleInfo.roles) {
    if (r.roleId == account.roleId) {
      matched = r;
      break;
    }
  }
  matched ??= roleInfo.roles.isNotEmpty ? roleInfo.roles.first : null;
  final roleId = matched?.roleId ?? account.roleId;
  final roleName =
      (matched?.roleName.isNotEmpty ?? false)
          ? matched!.roleName
          : (account.roleName.isNotEmpty ? account.roleName : roleId);
  final areaName =
      account.areaName.isNotEmpty ? account.areaName : account.areaId;

  final commitStep = ActivityStep(
    id: '${step.id}-commit',
    name: '提交绑定默认角色',
    kind: StepKind.ide,
    ide: IdeStepConfig(
      endpoint: endpoint,
      iChartId: cfg.commitChartId,
      iSubChartId: cfg.commitChartId,
      sIdeToken: cfg.commitToken,
      referer: referer,
      extraParams: {
        'query': 'false',
        'sArea': account.areaId,
        'sPartition': account.areaId,
        'sAreaName': Uri.encodeFull(areaName),
        'sRoleId': roleId,
        'sRoleName': Uri.encodeFull(roleName),
        'sMd5str': roleInfo.md5str!,
        'sCheckparam': roleInfo.checkparam!,
        'ams_md5str': roleInfo.md5str!,
        'ams_checkparam': roleInfo.checkparam!,
      },
    ),
  );

  final commitBuilt = buildStepRequest(
    account: account,
    activity: activity,
    step: commitStep,
    cookieResolver: cookieResolver,
  );
  final commitResp = await fetcher(
    commitBuilt.url,
    method: commitBuilt.method,
    headers: commitBuilt.headers,
    body: commitBuilt.body,
    followRedirects: true,
  );
  final commitParsed =
      parseTencentApiResponse(commitResp.textUtf8(), commitResp.statusCode);

  return StepExecutionResult(
    stepId: step.id,
    stepName: step.name,
    activityId: activity.id,
    activityName: activity.name,
    outcome: commitParsed.outcome,
    retCode: commitParsed.retCode,
    message: commitParsed.outcome == StepOutcome.success
        ? '已自动绑定默认角色：$areaName · $roleName'
        : '自动绑定角色结果：${commitParsed.message}',
    rewards: const [],
    rawPreview: commitParsed.rawPreview,
    durationMs: sw.elapsedMilliseconds,
    timestamp: timestamp,
  );
}

Future<StepExecutionResult> executeActivityStep({
  required AccountProfile account,
  required ActivityConfig activity,
  required ActivityStep step,
  required FetcherFn fetcher,
  required CookieResolver cookieResolver,
  RoleQueryProvider? roleProvider,
  SubLogCallback? onSubLog,
  SleepFn? sleep,
}) async {
  final sw = Stopwatch()..start();
  final timestamp = DateTime.now().toIso8601String();

  try {
    if (step.kind == StepKind.ideBind) {
      return await _executeIdeAutoBind(
        account: account,
        activity: activity,
        step: step,
        fetcher: fetcher,
        cookieResolver: cookieResolver,
        roleProvider: roleProvider,
      );
    }

    if (step.kind == StepKind.helperAct) {
      return await runHelperActAutomation(
        account: account,
        activityId: activity.id,
        activityName: activity.name,
        stepId: step.id,
        stepName: step.name,
        config: step.helperAct ?? const HelperActStepConfig(activityId: ''),
        fetcher: fetcher,
        onSubLog: onSubLog,
        sleep: sleep,
      );
    }

    if (step.kind == StepKind.chronicle) {
      final dnfCookies = cookieResolver.getCookiesForUrl('https://dnf.qq.com/');
      final dzhuCookies = cookieResolver.getCookiesForUrl('https://dzhu.qq.com/');
      return await runChronicleAutomation(
        account: account,
        activityId: activity.id,
        activityName: activity.name,
        stepId: step.id,
        stepName: step.name,
        config: step.chronicle ?? const ChronicleStepConfig(),
        fetcher: fetcher,
        sessionOpenid: dzhuCookies['appOpenid'] ??
            dzhuCookies['openid'] ??
            dnfCookies['openid'] ??
            '',
        sessionAccessToken: dzhuCookies['accessToken'] ??
            dzhuCookies['access_token'] ??
            dnfCookies['access_token'] ??
            '',
        onSubLog: onSubLog,
        sleep: sleep,
      );
    }

    final built = buildStepRequest(
      account: account,
      activity: activity,
      step: step,
      cookieResolver: cookieResolver,
    );
    final response = await fetcher(
      built.url,
      method: built.method,
      headers: built.headers,
      body: built.body,
      followRedirects: true,
    );
    final parsed =
        parseTencentApiResponse(response.textUtf8(), response.statusCode);

    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: parsed.outcome,
      retCode: parsed.retCode,
      message: parsed.message,
      rewards: parsed.rewards,
      rawPreview: parsed.rawPreview,
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  } catch (e) {
    return StepExecutionResult(
      stepId: step.id,
      stepName: step.name,
      activityId: activity.id,
      activityName: activity.name,
      outcome: StepOutcome.error,
      retCode: null,
      message: '请求异常：$e',
      rewards: const [],
      rawPreview: e.toString(),
      durationMs: sw.elapsedMilliseconds,
      timestamp: timestamp,
    );
  }
}

import 'dart:convert';
import 'dart:io';

import '../../domain/models/account_models.dart';
import '../../domain/models/activity_models.dart';

class CloudSyncService {
  CloudSyncService() {
    _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 15);
  }

  late final HttpClient _client;

  static String normalizeServerBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<({int statusCode, Map<String, dynamic>? json, String rawText})>
      _requestJson(
    String url, {
    String method = 'GET',
    String? apiKey,
    Object? body,
  }) async {
    final uri = Uri.parse(url);
    final req = await _client.openUrl(method, uri);
    req.headers.set('Accept', 'application/json');
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      req.headers.set('X-API-Key', apiKey.trim());
    }
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      req.headers.set('Content-Type', 'application/json; charset=UTF-8');
      req.headers.contentLength = bytes.length;
      req.add(bytes);
    }

    final res = await req.close().timeout(const Duration(seconds: 15));
    final rawText = await utf8.decodeStream(res);
    Map<String, dynamic>? parsed;
    try {
      final decoded = jsonDecode(rawText);
      if (decoded is Map<String, dynamic>) {
        parsed = decoded;
      }
    } catch (_) {}
    return (statusCode: res.statusCode, json: parsed, rawText: rawText);
  }

  Future<({bool ok, List<ActivityConfig> activities, String message})>
      fetchCloudActivities(String serverUrl, {String? apiKey}) async {
    final base = normalizeServerBaseUrl(serverUrl);
    if (base.isEmpty) {
      return (ok: false, activities: const <ActivityConfig>[], message: '未配置服务器地址');
    }
    try {
      final res = await _requestJson('$base/api/activities', apiKey: apiKey);
      if (res.statusCode != 200 || res.json == null) {
        return (
          ok: false,
          activities: const <ActivityConfig>[],
          message: 'HTTP ${res.statusCode}',
        );
      }
      final rawList = res.json!['activities'];
      if (rawList is! List) {
        return (
          ok: false,
          activities: const <ActivityConfig>[],
          message: '服务器返回格式无效',
        );
      }
      final parsed = rawList
          .whereType<Map<String, dynamic>>()
          .map(ActivityConfig.fromJson)
          .where((a) => a.id.isNotEmpty && a.name.isNotEmpty)
          .toList();
      if (parsed.isEmpty) {
        return (
          ok: false,
          activities: const <ActivityConfig>[],
          message: '服务器下发活动为空',
        );
      }
      return (ok: true, activities: parsed, message: 'ok');
    } catch (e) {
      return (
        ok: false,
        activities: const <ActivityConfig>[],
        message: '请求云端活动失败：$e',
      );
    }
  }

  Future<({bool ok, String message, List<String> nextRunTimes})>
      syncHostingAccount({
    required String serverUrl,
    required String apiKey,
    required AccountProfile account,
    required List<Map<String, dynamic>> cookies,
    String? iyuuToken,
  }) async {
    final base = normalizeServerBaseUrl(serverUrl);
    if (base.isEmpty || apiKey.trim().isEmpty) {
      return (
        ok: false,
        message: '请先填写服务器地址和托管 API Key',
        nextRunTimes: const <String>[],
      );
    }
    try {
      final res = await _requestJson(
        '$base/api/hosting/sync',
        method: 'POST',
        apiKey: apiKey,
        body: {
          'account': account.toJson(),
          'cookies': cookies,
          'enabled': true,
          if (iyuuToken != null) 'iyuuToken': iyuuToken.trim(),
        },
      );
      final data = res.json;
      if (res.statusCode == 200 && data != null && data['ok'] == true) {
        final next = data['nextRunTimes'] is List
            ? (data['nextRunTimes'] as List).map((e) => e.toString()).toList()
            : const <String>[];
        return (
          ok: true,
          message: (data['message'] ?? '已同步凭据并启动云端定时托管').toString(),
          nextRunTimes: next,
        );
      }
      final errMsg = data?['detail'] ?? data?['message'] ?? 'HTTP ${res.statusCode}';
      return (
        ok: false,
        message: '托管同步失败：$errMsg',
        nextRunTimes: const <String>[],
      );
    } catch (e) {
      return (
        ok: false,
        message: '连接云端服务器失败：$e',
        nextRunTimes: const <String>[],
      );
    }
  }

  Future<({bool ok, String message})> cancelHostingAccount({
    required String serverUrl,
    required String apiKey,
    required String uin,
  }) async {
    final base = normalizeServerBaseUrl(serverUrl);
    if (base.isEmpty || apiKey.trim().isEmpty) {
      return (ok: false, message: '请先填写服务器地址和托管 API Key');
    }
    try {
      final res = await _requestJson(
        '$base/api/accounts/${Uri.encodeComponent(uin)}',
        method: 'DELETE',
        apiKey: apiKey,
      );
      final data = res.json;
      if (res.statusCode == 200 && data != null && data['ok'] == true) {
        return (
          ok: true,
          message: (data['message'] ?? '已取消当前账号的云端托管').toString(),
        );
      }
      final errMsg = data?['detail'] ?? data?['message'] ?? 'HTTP ${res.statusCode}';
      return (ok: false, message: '取消托管失败：$errMsg');
    } catch (e) {
      return (ok: false, message: '连接云端服务器失败：$e');
    }
  }

  Future<({bool ok, String message})> syncAccountExchangePriorities({
    required String serverUrl,
    required String apiKey,
    required String uin,
    required Map<String, List<ExchangePriorityPref>> exchangePriorities,
  }) async {
    final base = normalizeServerBaseUrl(serverUrl);
    if (base.isEmpty || apiKey.trim().isEmpty || uin.trim().isEmpty) {
      return (ok: false, message: '缺少云端服务器配置或 QQ 号');
    }
    try {
      final payload = <String, dynamic>{
        'exchangePriorities': {
          for (final entry in exchangePriorities.entries)
            entry.key: entry.value.map((e) => e.toJson()).toList(),
        },
      };
      final res = await _requestJson(
        '$base/api/accounts/${Uri.encodeComponent(uin.trim())}',
        method: 'PATCH',
        apiKey: apiKey,
        body: payload,
      );
      final data = res.json;
      if (res.statusCode == 200 && data != null && data['ok'] == true) {
        return (ok: true, message: '已同步兑换优先级到云服务器');
      }
      final errMsg = data?['detail'] ?? data?['message'] ?? 'HTTP ${res.statusCode}';
      return (ok: false, message: '同步云端优先级失败：$errMsg');
    } catch (e) {
      return (ok: false, message: '连接云端服务器失败：$e');
    }
  }

  Future<({bool ok, String message})> triggerCloudRun({
    required String serverUrl,
    required String apiKey,
    String? uin,
  }) async {
    final base = normalizeServerBaseUrl(serverUrl);
    if (base.isEmpty || apiKey.trim().isEmpty) {
      return (ok: false, message: '请先填写服务器地址和托管 API Key');
    }
    try {
      final res = await _requestJson(
        '$base/api/run',
        method: 'POST',
        apiKey: apiKey,
        body: {
          if (uin != null && uin.trim().isNotEmpty) 'uin': uin.trim(),
        },
      );
      final data = res.json;
      if (res.statusCode == 200 && data != null && data['ok'] == true) {
        return (
          ok: true,
          message: (data['message'] ?? '已触发云端立即执行，稍后将收到微信战报推送').toString(),
        );
      }
      final errMsg = data?['detail'] ?? data?['message'] ?? 'HTTP ${res.statusCode}';
      return (ok: false, message: '触发失败：$errMsg');
    } catch (e) {
      return (ok: false, message: '连接云端服务器失败：$e');
    }
  }

  void close() {
    _client.close(force: true);
  }
}

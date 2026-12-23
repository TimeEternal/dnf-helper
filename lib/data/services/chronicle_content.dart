import 'dart:convert';

import '../../domain/models/run_models.dart';

typedef ChronicleNativePost =
    Future<Map<String, dynamic>> Function(
      String path, [
      Map<String, String> extra,
    ]);

typedef _ContentChannel = ({
  String id,
  String parentId,
  int position,
  int protocolType,
  int sourceGameId,
  String additionalChannel,
  bool reportView,
});

int? _integer(Object? value) => int.tryParse(value?.toString() ?? '');

bool _ok(Map<String, dynamic> response) =>
    _integer(response['returnCode'] ?? response['result']) == 0;

Iterable<Map<String, dynamic>> _objects(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>() : const [];

String? _positiveId(Object? value) {
  final id = value?.toString() ?? '';
  if (!RegExp(r'^\d+$').hasMatch(id)) return null;
  final number = int.tryParse(id);
  return number != null && number > 0 ? id : null;
}

String? _newsButtonId(
  Map<String, dynamic> settings,
  String gameId,
  String subGameId,
) {
  final data = settings['data'];
  if (!_ok(settings) || data is! Map) return null;
  final game = _objects(
    data['games'],
  ).where((item) => item['id'].toString() == gameId).firstOrNull;
  if (game == null) return null;
  var menu = game['menuInfo'];
  if (menu is String) {
    try {
      menu = jsonDecode(menu);
    } on FormatException {
      return null;
    }
  }
  final eligible = _objects(menu).where((item) {
    final buttonGame = (item['btnGameId'] ?? 0).toString();
    return ['0', gameId, subGameId].contains(buttonGame);
  });
  // Chronicle 043 jumps to the native information tab (type 10002).
  final news = eligible
      .where((item) => _integer(item['type']) == 10002)
      .firstOrNull;
  final buttonId = _integer(news?['buttonId']);
  if (buttonId != null && buttonId >= 0) return '$buttonId';
  // The official app uses button 0 for its default home menu.
  if (eligible.isEmpty ||
      game['menu'] == false ||
      eligible.any((item) => _integer(item['type']) == 10010)) {
    return '0';
  }
  return null;
}

List<_ContentChannel> _textChannels(
  Map<String, dynamic> response,
  String subGameId,
) {
  final data = response['data'];
  if (!_ok(response) || data is! Map) return [];
  final channels = <_ContentChannel>[];
  for (final parent in _objects(data['channels'])) {
    if (parent['gameId'].toString() != subGameId) continue;
    final subChannels = _objects(parent['subChannels']).toList();
    final items = subChannels.isEmpty ? [parent] : subChannels;
    // The official homepage preloads the second tab, falling back to the first.
    final positions = [
      if (items.length > 1) 1,
      for (var i = 0; i < items.length; i++)
        if (i != 1) i,
    ];
    for (final position in positions) {
      final channel = items[position];
      final id = _positiveId(channel['channelId']);
      final protocol = _integer(channel['protocolType']) ?? 0;
      if (id == null ||
          channel['type'] != 'text' ||
          ![0, 2, 4].contains(protocol)) {
        continue;
      }
      channels.add((
        id: id,
        parentId: subChannels.isEmpty
            ? ''
            : _positiveId(parent['channelId']) ?? '',
        position: position,
        protocolType: protocol,
        sourceGameId: _integer(channel['contentSourceGameId']) ?? 0,
        additionalChannel: _positiveId(channel['additionalChan']) ?? '',
        reportView: (_integer(channel['isRecommendReport']) ?? 0) > 0,
      ));
    }
  }
  return channels;
}

bool _isTextArticle(Map<String, dynamic> item) =>
    _positiveId(item['iInfoId']) != null &&
    (item['sTitle']?.toString().trim().isNotEmpty ?? false) &&
    (_integer(item['sIsVideo']) ?? 0) == 0 &&
    item['sIsRedirect'] != true &&
    (item['sIsRedirect']?.toString() ?? '0') != '1' &&
    item['moment'] is! Map &&
    (item['buttonInfo']?.toString().trim().isEmpty ?? true) &&
    item['sInfoType'] != 'kolUser';

/// Loads one real text article from the official information feed for task 043.
/// The selected article follows the same click, detail and reading-record
/// requests as the Android information page.
Future<bool> browseChronicleContent({
  required ChronicleNativePost nativePost,
  required String gameId,
  required String subGameId,
  required Future<void> Function(Duration) delay,
  void Function(RunLogLevel, String)? onLog,
}) async {
  void log(RunLogLevel level, String message) =>
      onLog?.call(level, '编年行为[浏览内容] $message');
  String code(Map<String, dynamic> response) =>
      (response['returnCode'] ?? response['result'] ?? '未知').toString();
  try {
    final settings = await nativePost('/game/setting', {
      'md5': '',
      'lastLoginTime': '0',
      'apiVersion': '5',
    });
    final buttonId = _newsButtonId(settings, gameId, subGameId);
    if (buttonId == null) {
      log(RunLogLevel.warn, '未取得资讯首页菜单（ret=${code(settings)}）');
      return false;
    }
    final news = await nativePost('/game/newsconfig', {
      'gameId': gameId,
      'buttonId': buttonId,
    });
    final channels = _textChannels(news, subGameId);
    if (channels.isEmpty) {
      log(RunLogLevel.warn, '未找到当前游戏的内容频道（ret=${code(news)}）');
      return false;
    }
    for (final channel in channels.take(3)) {
      final recommendation = channel.protocolType == 2;
      final feed = await nativePost('/game/listinfov2', {
        'gameId': subGameId,
        'type': channel.id,
        'page': '1',
        'pos1': '0',
        if (channel.sourceGameId > 0)
          'contentSourceGameId': '${channel.sourceGameId}',
        if (recommendation) ...{
          'fromIds': '',
          'protocolType': '${channel.protocolType}',
        } else ...{
          'chanType': 'text',
          'parentType': channel.parentId,
          'pos': '0',
          if (channel.position > 0) 'pos2': '${channel.position}',
          if (channel.additionalChannel.isNotEmpty)
            'additionalChan': channel.additionalChannel,
        },
      });
      final data = feed['data'];
      if (!_ok(feed) || data is! Map || data['list'] is! List) {
        log(RunLogLevel.warn, '资讯列表查询失败（频道 ${channel.id}，ret=${code(feed)}）');
        continue;
      }
      final items = data['list'] as List;
      final position = items.indexWhere(
        (item) => item is Map<String, dynamic> && _isTextArticle(item),
      );
      if (position < 0) continue;
      final article = items[position] as Map<String, dynamic>;
      final articleId = _positiveId(article['iInfoId'])!;
      final exposure = <String, String>{
        'topicId': '0',
        'momentIds': '',
        'channelId': channel.id,
        'infoIds': articleId,
      };
      final click = await nativePost('/report/reportexposure', {
        ...exposure,
        'mode': 'info_click',
        'position': '$position',
      });
      log(RunLogLevel.info, '资讯点击记录（ret=${code(click)}）');

      final readingTime = Stopwatch()..start();
      final detail = await nativePost('/game/detailinfov2', {
        'iInfoId': articleId,
        'gameId': subGameId,
        'pos': '${position + 1}',
        'apiVersion': '1',
        'algoType': (article['algoType'] ?? '').toString(),
        'recommendId': (article['recommendId'] ?? '').toString(),
        'taskId': (article['taskId'] ?? '').toString(),
        'pos1': '0',
        'pos2': '${channel.position}',
        'type': channel.id,
      });
      final content = detail['data'];
      if (!_ok(detail) ||
          content is! Map ||
          (content['sContent']?.toString().trim().isEmpty ?? true)) {
        log(RunLogLevel.warn, '未取得内容正文（ret=${code(detail)}）');
        continue;
      }
      log(RunLogLevel.info, '已读取资讯正文（频道 ${channel.id}，内容 $articleId）');
      await delay(const Duration(seconds: 5));
      readingTime.stop();
      if (channel.reportView) {
        final view = await nativePost('/report/reportexposure', {
          ...exposure,
          'mode': 'info_view',
          'position': '',
        });
        log(RunLogLevel.info, '内容查看记录（ret=${code(view)}）');
      }
      final read = await nativePost('/game/inforeportapp', {
        'iInfoIds': articleId,
        'infoAction': jsonEncode({
          'user_action': 3,
          'sub_source': int.parse(channel.id),
          'time_long': readingTime.elapsedMilliseconds,
          // Headless reading has no visual scroll position.
          'contentheight': 0,
          'maxreadheight': 0,
          'hasscrolled': 0,
          'complete': 1,
          'sub_ch': 1,
        }),
      });
      log(
        _ok(read) ? RunLogLevel.info : RunLogLevel.warn,
        '内容阅读记录（ret=${code(read)}）',
      );
      // The official task status is checked by the caller before claiming.
      return true;
    }
    log(RunLogLevel.warn, '所查频道未取得可浏览的图文正文');
    return false;
  } catch (error) {
    log(RunLogLevel.warn, '内容查询异常（${error.runtimeType}）');
    return false;
  }
}

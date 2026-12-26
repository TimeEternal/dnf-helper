import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../data/services/auth_service.dart';
import '../../../data/services/builtin_activities.dart';
import '../../../data/services/cookie_jar_store.dart';
import '../../../domain/models/activity_models.dart';
import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/webview_cookie_sync.dart';

class SnifferPage extends StatefulWidget {
  const SnifferPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<SnifferPage> createState() => _SnifferPageState();
}

class _SnifferPageState extends State<SnifferPage> {
  final TextEditingController _urlCtrl = TextEditingController();
  InAppWebViewController? _webCtrl;
  AccountWebView? _browser;
  late final String _accountId;
  bool _opening = false;
  String? _activeUrl;
  String _activePortalName = '';
  String? _activePortalExpiresAt;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _accountId = widget.controller.activeAccountId;
  }

  @override
  void dispose() {
    final browser = _browser;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(browser?.close()));
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _openUrl(
    String rawUrl, {
    String portalName = '',
    String? expiresAt,
  }) async {
    var trimmed = rawUrl.trim();
    if (trimmed.isEmpty || _opening) return;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    if (_browser == null) {
      _opening = true;
      try {
        final browser = await AccountWebView.open(seed: widget.controller.cookieJar, targetUrl: trimmed);
        if (!mounted) {
          await browser.close();
          return;
        }
        _browser = browser;
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('网页暂时无法打开，请重试')));
        }
        return;
      } finally {
        _opening = false;
      }
    }
    if (!mounted) return;
    setState(() {
      _activeUrl = trimmed;
      _activePortalName = portalName;
      _activePortalExpiresAt = normalizeActivityExpiresAt(expiresAt);
      _urlCtrl.text = trimmed;
    });
    if (_webCtrl != null) {
      await _webCtrl!.loadUrl(urlRequest: URLRequest(url: WebUri(trimmed)));
    }
  }

  Future<void> _closeBrowser() async {
    final browser = _browser;
    setState(() {
      _activeUrl = null;
      _webCtrl = null;
      _browser = null;
      _progress = 0;
    });
    await WidgetsBinding.instance.endOfFrame;
    await browser?.close();
  }

  Future<void> _openCapturedDrawer() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        expand: false,
        builder: (_, scrollCtrl) => _CapturedRequestsSheet(
          controller: widget.controller,
          defaultName: _activePortalName.isNotEmpty ? _activePortalName : '新采集活动',
          defaultUrl: _activeUrl ?? '',
          defaultExpiresAt: _activePortalExpiresAt,
          scrollController: scrollCtrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final capturedCount = widget.controller.capturedRequests.length;

        if (_activeUrl != null) {
          return Column(
            children: [
              // Browser toolbar
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border(bottom: BorderSide(color: c.border)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '返回活动入口',
                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      onPressed: _closeBrowser,
                    ),
                    Expanded(
                      child: SizedBox(
                        height: 38,
                        child: TextField(
                          controller: _urlCtrl,
                          onSubmitted: (v) => _openUrl(v),
                          style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                          decoration: const InputDecoration(
                            hintText: '输入活动网址回车跳转',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: '刷新',
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                      onPressed: () => _webCtrl?.reload(),
                    ),
                    FilledButton.icon(
                      onPressed: _openCapturedDrawer,
                      icon: const Icon(Icons.radar_rounded, size: 16),
                      label: Text('已捕获 $capturedCount'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_progress > 0 && _progress < 1)
                LinearProgressIndicator(
                  value: _progress,
                  minHeight: 2.5,
                  color: c.gold,
                  backgroundColor: c.border,
                ),
              Expanded(
                child: InAppWebView(
                  webViewEnvironment: _browser?.environment,
                  initialUserScripts: UnmodifiableListView([
                    UserScript(
                      source: kSnifferInterceptorJs,
                      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                    ),
                  ]),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    domStorageEnabled: true,
                    useShouldOverrideUrlLoading: !Platform.isWindows,
                    thirdPartyCookiesEnabled: true,
                    userAgent: kDesktopChromeUa,
                  ),
                  onWebViewCreated: (ctrl) {
                    _webCtrl = ctrl;
                    ctrl.addJavaScriptHandler(
                      handlerName: 'dnfSnifferCapture',
                      callback: (args) {
                        if (args.isNotEmpty && args.first is Map) {
                          final map = Map<String, dynamic>.from(
                            args.first as Map,
                          );
                          widget.controller.ingestRawCapture(map);
                        }
                        return null;
                      },
                    );
                    if (_activeUrl != null) {
                      ctrl.loadUrl(
                        urlRequest: URLRequest(url: WebUri(_activeUrl!)),
                      );
                    }
                  },
                  onProgressChanged: (_, p) {
                    if (mounted) setState(() => _progress = p / 100.0);
                  },
                  onLoadStop: (ctrl, url) async {
                    final u = url?.toString();
                    final browser = _browser;
                    if (mounted && browser != null && u != null && u.startsWith('http')) {
                      _urlCtrl.text = u;
                      final observed = CookieJarStore();
                      await pullWebViewCookiesToJar(
                        observed,
                        extraUrls: [u],
                        webViewController: ctrl,
                        environment: browser.environment,
                      );
                      if (mounted && identical(_browser, browser)) {
                        await widget.controller.syncBrowserCookies(_accountId, observed);
                      }
                    }
                  },
                ),
              ),
            ],
          );
        }

        // Portal directory view
        final portals = activePresetPortals(widget.controller.currentTime);
        return LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 600;
            final pad = isCompact ? 16.0 : 28.0;
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(pad, isCompact ? 12 : 22, pad, 0),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1180),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '活动采集',
                                  style: TextStyle(
                                    fontSize: isCompact ? 20 : 23,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const Spacer(),
                                if (capturedCount > 0)
                                  FilledButton.tonalIcon(
                                    onPressed: _openCapturedDrawer,
                                    icon: const Icon(
                                      Icons.checklist_rounded,
                                      size: 16,
                                    ),
                                    label: Text('已捕获 $capturedCount 条'),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            SoftCard(
                              radius: 20,
                              padding: EdgeInsets.all(isCompact ? 16 : 20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: c.accentSoft,
                                          borderRadius:
                                              BorderRadius.circular(13),
                                        ),
                                        child: Icon(
                                          Icons.radar_rounded,
                                          size: 20,
                                          color: c.accent,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '内置抓包浏览器',
                                              style: TextStyle(
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.w700,
                                                color: c.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '打开活动页并点击领奖按钮，自动拦截 AMS / IDE / 心悦接口生成一键规则',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: c.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _urlCtrl,
                                          onSubmitted: (v) => _openUrl(v),
                                          decoration: const InputDecoration(
                                            hintText:
                                                '粘贴任意 DNF 活动网址，例如 https://dnf.qq.com/cp/...',
                                            prefixIcon: Icon(
                                              Icons.link_rounded,
                                              size: 18,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      FilledButton.icon(
                                        onPressed: () =>
                                            _openUrl(_urlCtrl.text),
                                        icon: const Icon(
                                          Icons.open_in_browser_rounded,
                                          size: 17,
                                        ),
                                        label: const Text('打开采集'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 22),
                            Text(
                              '官方常用活动直达',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: c.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: portals.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: constraints.maxWidth >= 980
                                    ? 3
                                    : (constraints.maxWidth >= 560 ? 2 : 1),
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                mainAxisExtent: 112,
                              ),
                              itemBuilder: (context, idx) {
                                final portal = portals[idx];
                                return SoftCard(
                                  radius: 20,
                                  padding: const EdgeInsets.all(15),
                                  onTap: () => _openUrl(
                                    portal.url,
                                    portalName: portal.name,
                                    expiresAt: portal.expiresAt,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              portal.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: c.textPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: c.accentSoft,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              portal.category,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: c.accent,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Expanded(
                                        child: Text(
                                          portal.description,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            height: 1.4,
                                            color: c.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _CapturedRequestsSheet extends StatefulWidget {
  const _CapturedRequestsSheet({
    required this.controller,
    required this.defaultName,
    required this.defaultUrl,
    this.defaultExpiresAt,
    required this.scrollController,
  });

  final AppController controller;
  final String defaultName;
  final String defaultUrl;
  final String? defaultExpiresAt;
  final ScrollController scrollController;

  @override
  State<_CapturedRequestsSheet> createState() => _CapturedRequestsSheetState();
}

class _CapturedRequestsSheetState extends State<_CapturedRequestsSheet> {
  final Set<String> _selectedIds = {};
  late final TextEditingController _nameCtrl;
  String? _expiresAt;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.defaultName);
    _expiresAt = normalizeActivityExpiresAt(widget.defaultExpiresAt);
    for (final c in widget.controller.capturedRequests) {
      _selectedIds.add(c.id);
    }
  }

  Future<void> _pickExpiryDate() async {
    final current = widget.controller.currentTime.toUtc().add(
      const Duration(hours: 8),
    );
    final firstDate = DateTime(current.year, current.month, current.day);
    final lastDate = DateTime(2035, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: firstDate.add(const Duration(days: 7)),
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: '选择活动截止日期（北京时间当日结束）',
    );
    if (picked == null || !mounted) return;
    final y = picked.year.toString().padLeft(4, '0');
    final m = picked.month.toString().padLeft(2, '0');
    final d = picked.day.toString().padLeft(2, '0');
    setState(() => _expiresAt = '$y-$m-$d');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final items = widget.controller.capturedRequests;
        final selected =
            items.where((e) => _selectedIds.contains(e.id)).toList();

        return Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border.all(color: c.border),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
                child: Row(
                  children: [
                    Text(
                      '已捕获的领奖接口（${items.length}）',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    if (items.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          widget.controller.clearCapturedRequests();
                          _selectedIds.clear();
                        },
                        child: const Text('清空'),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (items.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      '暂未捕获到请求。请在活动页面内点击领奖/签到按钮。',
                      style: TextStyle(fontSize: 13, color: c.textMuted),
                    ),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: '保存为新活动名称',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Icons.event_available_rounded,
                            size: 16,
                            color: _expiresAt != null
                                ? c.warn
                                : c.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _expiresAt == null
                                  ? '有效期：长期有效'
                                  : '截止至 $_expiresAt（到期自动清理）',
                              style: TextStyle(
                                fontSize: 12,
                                color: _expiresAt != null
                                    ? c.warn
                                    : c.textSecondary,
                              ),
                            ),
                          ),
                          if (_expiresAt != null)
                            TextButton(
                              onPressed: () => setState(() => _expiresAt = null),
                              child: const Text('长期'),
                            ),
                          TextButton(
                            onPressed: _pickExpiryDate,
                            child: Text(_expiresAt == null ? '设截止日' : '改日期'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    controller: widget.scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final req = items[idx];
                      final checked = _selectedIds.contains(req.id);
                      return Container(
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: c.border),
                        ),
                        child: CheckboxListTile(
                          value: checked,
                          activeColor: c.gold,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selectedIds.add(req.id);
                              } else {
                                _selectedIds.remove(req.id);
                              }
                            });
                          },
                          title: Text(
                            req.suggestedName,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            req.summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: selected.isEmpty
                              ? null
                              : () async {
                                  if (_expiresAt != null &&
                                      isActivityExpiredAt(
                                        _expiresAt,
                                        widget.controller.currentTime,
                                      )) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('该截止日期已过期，请重新选择或设为长期有效'),
                                      ),
                                    );
                                    return;
                                  }
                                  await widget.controller.saveCapturedAsActivity(
                                    name: _nameCtrl.text,
                                    category: '官网活动',
                                    url: widget.defaultUrl,
                                    selected: selected,
                                    expiresAt: _expiresAt,
                                  );
                                  if (!context.mounted) return;
                                  Navigator.of(context).pop();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '已保存为新活动（共 ${selected.length} 个步骤）',
                                      ),
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.save_rounded, size: 17),
                          label: Text('保存选中的 ${selected.length} 条为新活动'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

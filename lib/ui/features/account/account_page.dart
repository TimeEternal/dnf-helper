import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../domain/models/account_models.dart';
import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../auth/qq_login_webview_page.dart';
import 'account_picker.dart';
import 'windows_startup_tile.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  String _selectedRegionId = '';
  String _selectedAreaId = '';
  String _selectedRoleId = '';
  bool _refreshingAuth = false;

  late final TextEditingController _helperUidCtrl;
  late final TextEditingController _helperTokenCtrl;
  late final TextEditingController _helperUniqueCtrl;

  @override
  void initState() {
    super.initState();
    final acc = widget.controller.currentAccount;
    _helperUidCtrl = TextEditingController(text: acc.helperAuth?.userId ?? '');
    _helperTokenCtrl = TextEditingController(text: acc.helperAuth?.token ?? '');
    _helperUniqueCtrl = TextEditingController(
      text: acc.helperAuth?.uniqueRoleId ?? '',
    );
    _syncSelectionsFromController();
  }

  @override
  void dispose() {
    _helperUidCtrl.dispose();
    _helperTokenCtrl.dispose();
    _helperUniqueCtrl.dispose();
    super.dispose();
  }

  void _syncSelectionsFromController() {
    final ctrl = widget.controller;
    final acc = ctrl.currentAccount;
    final regions = ctrl.regions;

    if (acc.helperAuth != null && _helperUidCtrl.text.isEmpty) {
      _helperUidCtrl.text = acc.helperAuth!.userId;
      _helperTokenCtrl.text = acc.helperAuth!.token;
      _helperUniqueCtrl.text = acc.helperAuth!.uniqueRoleId;
    }

    if (regions.isEmpty) return;

    if (_selectedRegionId.isEmpty) {
      final savedArea = acc.areaId;
      if (savedArea.isNotEmpty) {
        for (final g in regions) {
          if (g.servers.any((s) => s.id == savedArea)) {
            _selectedRegionId = g.id;
            _selectedAreaId = savedArea;
            _selectedRoleId = acc.roleId;
            return;
          }
        }
      }
      _selectedRegionId = regions.first.id;
      if (regions.first.servers.isNotEmpty) {
        _selectedAreaId = regions.first.servers.first.id;
      }
    }
  }

  Future<void> _openDualLogin() async {
    final msg = await QqLoginWebViewPage.open(
      context,
      controller: widget.controller,
      mode: LoginFlowMode.dualQr,
    );
    if (!mounted || msg == null) return;
    final helper = widget.controller.currentAccount.helperAuth;
    if (helper != null) {
      _helperUidCtrl.text = helper.userId;
      _helperTokenCtrl.text = helper.token;
      _helperUniqueCtrl.text = helper.uniqueRoleId;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    if (_selectedAreaId.isNotEmpty &&
        widget.controller.auth?.loggedIn == true) {
      await widget.controller.loadRoles(_selectedAreaId);
    }
  }

  Future<void> _removeCurrentAccount() async {
    final ctrl = widget.controller;
    final account = ctrl.currentAccount;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('移除 ${account.displayName}？'),
        content: const Text('此设备上的登录凭据、角色和战报将被删除。已启用的云端托管可在云端控制台管理。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('移除账号'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final removed = await ctrl.removeAccount(account.id);
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(removed ? '已移除账号' : '请等待该账号执行完成')),
        );
      }
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(const SnackBar(content: Text('移除失败，请重试')));
      }
    }
  }

  Widget _accountOverview(BuildContext context, bool wide, Widget details) {
    final ctrl = widget.controller;
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: ctrl.accountBusy
                  ? null
                  : () => showAccountSwitcher(context, ctrl),
              icon: const Icon(Icons.manage_accounts_outlined, size: 18),
              label: Text('切换账号（${ctrl.accounts.length}）'),
            ),
          ),
          const SizedBox(height: 10),
          details,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 245,
          child: SoftCard(
            padding: EdgeInsets.zero,
            child: AccountListPanel(
              controller: ctrl,
              onSelect: (id) => selectSavedAccount(context, ctrl, id),
              onAdd: () => openAccountLogin(context, ctrl, addAccount: true),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(child: details),
      ],
    );
  }

  Future<void> _handleScanAll() async {
    final res = await widget.controller.scanAllServers();
    if (!mounted || res == null) return;
    if (res.found.isNotEmpty) {
      final first = res.found.first;
      setState(() {
        _selectedRegionId = first.regionId;
        _selectedAreaId = first.areaId;
        _selectedRoleId = first.roles.isNotEmpty
            ? first.roles.first.roleId
            : '';
      });
      widget.controller.roles = first.roles;
      widget.controller.roleMessage =
          '已定位到 ${first.areaName}，共 ${first.roles.length} 个角色';
    }
  }

  Future<void> _saveRole(DnfServerItem? server, DnfRoleInfo? role) async {
    if (server == null) return;
    final saved = await widget.controller.updateAccount(
      (acc) => acc.copyWith(
        areaId: server.id,
        areaName: server.name,
        roleId: role?.roleId ?? '',
        roleName: role?.roleName ?? '',
      ),
    );
    if (!mounted || !saved) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已保存默认领奖角色：${server.name}${role != null ? ' · ${role.roleName}' : ''}',
        ),
      ),
    );
  }

  Future<void> _saveHelperAuth() async {
    final userId = _helperUidCtrl.text.trim();
    final token = _helperTokenCtrl.text.trim();
    final uniqueRoleId = _helperUniqueCtrl.text.trim();
    final saved = await widget.controller.updateAccount(
      (acc) => acc.copyWith(
        helperAuth: DnfHelperCredentials(
          userId: userId,
          token: token,
          uniqueRoleId: uniqueRoleId,
          cGameId: '10014',
          uin: acc.helperAuth?.uin ?? acc.uin,
          openid: acc.helperAuth?.openid,
          accessToken: acc.helperAuth?.accessToken,
        ),
      ),
    );
    if (!mounted || !saved) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已保存 DNF 助手凭据')));
  }

  void _tryParseHelperUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return;
    final uid = uri.queryParameters['userId'];
    final tok = uri.queryParameters['token'];
    final urid =
        uri.queryParameters['uniqueRoleId'] ?? uri.queryParameters['roleId'];
    if (uid != null && uid.isNotEmpty) _helperUidCtrl.text = uid;
    if (tok != null && tok.isNotEmpty) _helperTokenCtrl.text = tok;
    if (urid != null && urid.isNotEmpty) _helperUniqueCtrl.text = urid;
  }

  Future<void> _showImportExportDialog() async {
    final jsonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入 / 导出活动配置'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text: widget.controller.exportActivitiesJson(),
                    ),
                  );
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('已复制全部活动配置 JSON 到剪贴板')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('复制当前活动配置 JSON'),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: jsonCtrl,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: '粘贴活动 JSON 以导入',
                  hintText: '[{"id": "...", "name": "...", "steps": [...]}]',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () async {
              final res = await widget.controller.importActivitiesJson(
                jsonCtrl.text,
              );
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              if (!mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(res.message)));
            },
            child: const Text('导入'),
          ),
        ],
      ),
    );
    jsonCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctrl = widget.controller;

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        _syncSelectionsFromController();
        final auth = ctrl.auth;
        final account = ctrl.currentAccount;
        final loggedIn = auth?.loggedIn == true;
        final hasAnySession =
            loggedIn ||
            (auth?.hasHelperAuth == true) ||
            (auth?.hasAnyExpired == true) ||
            (auth?.hasStoredHelperCreds == true) ||
            ((auth?.cookieCount ?? 0) > 0);
        final webState = auth?.webState ?? ChannelAuthState.none;
        final helperState = auth?.helperState ?? ChannelAuthState.none;
        final regions = ctrl.regions;

        DnfRegionGroup? currentRegion;
        for (final g in regions) {
          if (g.id == _selectedRegionId) {
            currentRegion = g;
            break;
          }
        }
        DnfServerItem? currentServer;
        if (currentRegion != null) {
          for (final s in currentRegion.servers) {
            if (s.id == _selectedAreaId) {
              currentServer = s;
              break;
            }
          }
        }
        DnfRoleInfo? currentRole;
        for (final r in ctrl.roles) {
          if (r.roleId == _selectedRoleId) {
            currentRole = r;
            break;
          }
        }
        currentRole ??= ctrl.roles.isNotEmpty ? ctrl.roles.first : null;
        if (currentRole != null && _selectedRoleId != currentRole.roleId) {
          _selectedRoleId = currentRole.roleId;
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 720;
            final pad = wide ? 28.0 : 16.0;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, wide ? 22 : 12, pad, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '我的与设置',
                        style: TextStyle(
                          fontSize: wide ? 22 : 20,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SoftCard(
                        radius: 18,
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? 18 : 14,
                          vertical: 4,
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: Column(
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                secondary: Icon(
                                  Icons.schedule_rounded,
                                  color: c.accent,
                                ),
                                title: const Text('每天 23:00 自动领取'),
                                subtitle: const Text('本地定时 · 北京时间 · 依次领取已登录账号'),
                                value: ctrl.settings.dailyClaimEnabled,
                                onChanged: (enabled) => ctrl.updateSettings(
                                  (settings) => settings.copyWith(
                                    dailyClaimEnabled: enabled,
                                  ),
                                ),
                              ),
                              if (Platform.isWindows) ...[
                                const Divider(height: 1),
                                const WindowsStartupTile(),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      // 1. Account Hero Card
                      _accountOverview(
                        context,
                        wide,
                        SoftCard(
                          radius: 20,
                          padding: EdgeInsets.all(wide ? 22 : 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _AvatarBox(
                                    avatarUrl: account.avatarUrl,
                                    loggedIn: loggedIn,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          account.displayName,
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w600,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            StatusPill(
                                              label: switch (webState) {
                                                ChannelAuthState.valid =>
                                                  '官网与心悦 · 在线',
                                                ChannelAuthState.expired =>
                                                  '官网与心悦 · 已过期',
                                                ChannelAuthState.unknown =>
                                                  '官网与心悦 · 待确认',
                                                ChannelAuthState.none =>
                                                  '官网与心悦 · 未登录',
                                              },
                                              color: switch (webState) {
                                                ChannelAuthState.valid =>
                                                  c.success,
                                                ChannelAuthState.expired =>
                                                  c.danger,
                                                ChannelAuthState.unknown =>
                                                  c.warn,
                                                ChannelAuthState.none =>
                                                  c.textMuted,
                                              },
                                              backgroundColor:
                                                  switch (webState) {
                                                    ChannelAuthState.valid =>
                                                      c.successSoft,
                                                    ChannelAuthState.expired =>
                                                      c.dangerSoft,
                                                    ChannelAuthState.unknown =>
                                                      c.warnSoft,
                                                    ChannelAuthState.none =>
                                                      c.surfaceElevated,
                                                  },
                                              icon: switch (webState) {
                                                ChannelAuthState.valid =>
                                                  Icons.check_circle_rounded,
                                                ChannelAuthState.expired =>
                                                  Icons.error_rounded,
                                                ChannelAuthState.unknown =>
                                                  Icons.help_outline_rounded,
                                                ChannelAuthState.none =>
                                                  Icons.cancel_outlined,
                                              },
                                            ),
                                            StatusPill(
                                              label: switch (helperState) {
                                                ChannelAuthState.valid =>
                                                  'DNF助手 · 在线',
                                                ChannelAuthState.expired =>
                                                  'DNF助手 · 已过期',
                                                ChannelAuthState.unknown =>
                                                  'DNF助手 · 待确认',
                                                ChannelAuthState.none =>
                                                  'DNF助手 · 未登录',
                                              },
                                              color: switch (helperState) {
                                                ChannelAuthState.valid =>
                                                  c.success,
                                                ChannelAuthState.expired =>
                                                  c.danger,
                                                ChannelAuthState.unknown =>
                                                  c.warn,
                                                ChannelAuthState.none =>
                                                  c.textMuted,
                                              },
                                              backgroundColor:
                                                  switch (helperState) {
                                                    ChannelAuthState.valid =>
                                                      c.successSoft,
                                                    ChannelAuthState.expired =>
                                                      c.dangerSoft,
                                                    ChannelAuthState.unknown =>
                                                      c.warnSoft,
                                                    ChannelAuthState.none =>
                                                      c.surfaceElevated,
                                                  },
                                              icon: switch (helperState) {
                                                ChannelAuthState.valid =>
                                                  Icons.verified_rounded,
                                                ChannelAuthState.expired =>
                                                  Icons.error_rounded,
                                                ChannelAuthState.unknown =>
                                                  Icons.help_outline_rounded,
                                                ChannelAuthState.none =>
                                                  Icons.info_outline_rounded,
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                auth?.message ?? '点击下方「QQ 一码双登」，扫一次码同时登录官网与助手',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    onPressed:
                                        ctrl.accountBusy || ctrl.isRunning
                                        ? null
                                        : _openDualLogin,
                                    icon: const Icon(
                                      Icons.qr_code_rounded,
                                      size: 17,
                                    ),
                                    label: Text(
                                      hasAnySession
                                          ? '重新一码双登'
                                          : 'QQ 一码双登（官网+心悦+助手）',
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _refreshingAuth
                                        ? null
                                        : () async {
                                            setState(
                                              () => _refreshingAuth = true,
                                            );
                                            await ctrl.refreshAuth();
                                            if (!mounted) return;
                                            setState(
                                              () => _refreshingAuth = false,
                                            );
                                            final msg = ctrl.auth?.message;
                                            if (msg != null &&
                                                msg.isNotEmpty &&
                                                context.mounted) {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(content: Text(msg)),
                                              );
                                            }
                                          },
                                    icon: _refreshingAuth
                                        ? SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: c.gold,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.refresh_rounded,
                                            size: 16,
                                          ),
                                    label: const Text('在线检测状态'),
                                  ),
                                  if (hasAnySession)
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: c.danger,
                                        side: BorderSide(
                                          color: c.danger.withValues(
                                            alpha: 0.35,
                                          ),
                                        ),
                                      ),
                                      onPressed:
                                          ctrl.accountBusy ||
                                              ctrl.isRunning ||
                                              ctrl.cloudHostingBusy
                                          ? null
                                          : ctrl.logout,
                                      icon: const Icon(
                                        Icons.logout_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('退出当前账号'),
                                    ),
                                  if (account.lastLoginAt != null ||
                                      ctrl.accounts.length > 1 ||
                                      hasAnySession)
                                    TextButton.icon(
                                      onPressed:
                                          ctrl.accountBusy ||
                                              ctrl.isRunning ||
                                              ctrl.cloudHostingBusy
                                          ? null
                                          : _removeCurrentAccount,
                                      icon: const Icon(
                                        Icons.person_remove_outlined,
                                        size: 17,
                                      ),
                                      label: const Text('移除账号'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: c.surfaceElevated,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.shield_outlined,
                                      size: 16,
                                      color: c.success,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '凭据与 Cookie（${auth?.cookieCount ?? 0} 条）仅保存在本机，纯直连腾讯官方接口。',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: c.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 2. Server & Role Selector Card
                      SoftCard(
                        radius: 20,
                        padding: EdgeInsets.all(wide ? 22 : 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.person_pin_circle_outlined,
                                        size: 19,
                                        color: c.gold,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '默认大区与领奖角色',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      FilledButton.tonalIcon(
                                        onPressed:
                                            (!loggedIn || ctrl.scanningServers)
                                            ? null
                                            : _handleScanAll,
                                        icon: ctrl.scanningServers
                                            ? SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: c.gold,
                                                    ),
                                              )
                                            : const Icon(
                                                Icons.manage_search_rounded,
                                                size: 16,
                                              ),
                                        label: Text(
                                          ctrl.scanningServers
                                              ? '扫描 ${ctrl.scanDone}/${ctrl.scanTotal}'
                                              : '全服自动找角色',
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: ctrl.loadingServers
                                            ? null
                                            : () =>
                                                  ctrl.loadServers(force: true),
                                        icon: const Icon(
                                          Icons.refresh_rounded,
                                          size: 15,
                                        ),
                                        label: const Text('刷新区服'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (ctrl.scanMessage != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: c.surfaceElevated,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ctrl.scanMessage!,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: c.textSecondary,
                                      ),
                                    ),
                                    if (ctrl.discoveredAreas.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: ctrl.discoveredAreas.map((
                                          item,
                                        ) {
                                          final active =
                                              item.areaId == _selectedAreaId;
                                          return ChoiceChip(
                                            selected: active,
                                            showCheckmark: false,
                                            label: Text(
                                              '${item.areaName} (${item.roles.length})',
                                            ),
                                            onSelected: (_) {
                                              setState(() {
                                                _selectedRegionId =
                                                    item.regionId;
                                                _selectedAreaId = item.areaId;
                                                _selectedRoleId =
                                                    item.roles.isNotEmpty
                                                    ? item.roles.first.roleId
                                                    : '';
                                              });
                                              ctrl.roles = item.roles;
                                              ctrl.roleMessage =
                                                  '已选中 ${item.areaName}';
                                            },
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            _buildRoleDropdownGrid(
                              wide: wide,
                              regions: regions,
                              currentRegion: currentRegion,
                              roles: ctrl.roles,
                              loggedIn: loggedIn,
                              loadingRoles: ctrl.loadingRoles,
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (ctrl.roleMessage != null)
                                      Text(
                                        ctrl.roleMessage!,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: c.textSecondary,
                                        ),
                                      ),
                                    if (account.areaName.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      StatusPill(
                                        label:
                                            '已保存：${account.areaName}${account.roleName.isNotEmpty ? ' · ${account.roleName}' : ''}',
                                        color: c.success,
                                        backgroundColor: c.successSoft,
                                      ),
                                    ],
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OutlinedButton(
                                      onPressed:
                                          (!loggedIn || _selectedAreaId.isEmpty)
                                          ? null
                                          : () =>
                                                ctrl.loadRoles(_selectedAreaId),
                                      child: const Text('查询角色'),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton.icon(
                                      onPressed: currentServer == null
                                          ? null
                                          : () => _saveRole(
                                              currentServer,
                                              currentRole,
                                            ),
                                      icon: const Icon(
                                        Icons.save_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('保存角色'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 3. Cloud Hosting Card
                      _buildCloudHostingCard(c, ctrl, wide),
                      const SizedBox(height: 16),

                      // 4. Appearance & Settings Card
                      SoftCard(
                        radius: 20,
                        padding: EdgeInsets.all(wide ? 22 : 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 19,
                                  color: c.gold,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '外观与执行设置',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _showImportExportDialog,
                                  icon: const Icon(
                                    Icons.import_export_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('导入/导出 JSON'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              runSpacing: 10,
                              children: [
                                Text(
                                  '界面主题',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.textSecondary,
                                  ),
                                ),
                                SegmentedButton<String>(
                                  segments: const [
                                    ButtonSegment(
                                      value: 'light',
                                      label: Text('鸿蒙浅色'),
                                      icon: Icon(
                                        Icons.light_mode_outlined,
                                        size: 16,
                                      ),
                                    ),
                                    ButtonSegment(
                                      value: 'dark',
                                      label: Text('护眼夜色'),
                                      icon: Icon(
                                        Icons.dark_mode_outlined,
                                        size: 16,
                                      ),
                                    ),
                                    ButtonSegment(
                                      value: 'system',
                                      label: Text('跟随系统'),
                                      icon: Icon(
                                        Icons.contrast_rounded,
                                        size: 16,
                                      ),
                                    ),
                                  ],
                                  selected: {ctrl.settings.themeMode},
                                  onSelectionChanged: (s) {
                                    if (s.isNotEmpty) {
                                      ctrl.updateSettings(
                                        (settings) => settings.copyWith(
                                          themeMode: s.first,
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Material(
                              color: Colors.transparent,
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '登录态失效时跳过当前活动剩余步骤',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: c.textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  '遇到未登录错误时立即跳过该活动，继续执行其他独立通道活动',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.textMuted,
                                  ),
                                ),
                                value: ctrl.settings.stopOnAuthExpired,
                                onChanged: (v) => ctrl.updateSettings(
                                  (settings) =>
                                      settings.copyWith(stopOnAuthExpired: v),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // 4. Collapsible Advanced Diagnostics (keeps UI super clean!)
                      SoftCard(
                        radius: 20,
                        padding: EdgeInsets.zero,
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 18,
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(
                            18,
                            0,
                            18,
                            18,
                          ),
                          leading: Icon(
                            Icons.key_rounded,
                            size: 19,
                            color: c.textSecondary,
                          ),
                          title: Text(
                            '高级凭据（手动配置 DNF 助手）',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            '官网活动与心悦均自动复用「QQ 一码双登」，无需额外维护子域',
                            style: TextStyle(fontSize: 12, color: c.textMuted),
                          ),
                          children: [
                            const Divider(height: 16),
                            TextField(
                              controller: _helperUidCtrl,
                              onChanged: _tryParseHelperUrl,
                              decoration: const InputDecoration(
                                labelText: 'DNF 助手 userId（可直接粘贴含参数的完整 URL）',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _helperTokenCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'DNF 助手 token',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _helperUniqueCtrl,
                              decoration: const InputDecoration(
                                labelText: 'uniqueRoleId（留空则自动解析）',
                              ),
                            ),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: OutlinedButton.icon(
                                onPressed: _saveHelperAuth,
                                icon: const Icon(Icons.save_outlined, size: 16),
                                label: const Text('保存助手凭据'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showCloudServerDialog(AppController ctrl) async {
    final st = ctrl.settings;
    final urlCtrl = TextEditingController(text: st.cloudServerUrl);
    final keyCtrl = TextEditingController(text: st.cloudApiKey);
    final iyuuCtrl = TextEditingController(text: st.cloudIyuuToken);
    var obscureKey = true;
    var obscureIyuu = true;
    var busy = false;
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          return AlertDialog(
            title: const Text('设置服务器'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '设置后将自动从该服务器拉取最新活动规则；填写 IYUU Token 后可接收微信战报（支持多账号合并推送，留空则不推送）。',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: '服务器地址（必填）',
                      hintText: 'https://sun.timeeternal.cn/dnf',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: keyCtrl,
                    obscureText: obscureKey,
                    decoration: InputDecoration(
                      labelText: 'API Key（必填）',
                      hintText: '输入托管服务端的 dnf_... 密钥',
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setDlgState(() => obscureKey = !obscureKey),
                        icon: Icon(
                          obscureKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: iyuuCtrl,
                    obscureText: obscureIyuu,
                    decoration: InputDecoration(
                      labelText: 'IYUU Token（可选，留空不推送）',
                      hintText: '多账号填同一 Token 自动合并；多个可用逗号分隔',
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setDlgState(() => obscureIyuu = !obscureIyuu),
                        icon: Icon(
                          obscureIyuu
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMsg!,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.colors.danger,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (urlCtrl.text.trim().isEmpty ||
                            keyCtrl.text.trim().isEmpty) {
                          setDlgState(() => errorMsg = '请填写服务器地址和 API Key（必填）');
                          return;
                        }
                        setDlgState(() {
                          busy = true;
                          errorMsg = null;
                        });
                        final res = await ctrl.saveCloudServerConfig(
                          serverUrl: urlCtrl.text,
                          apiKey: keyCtrl.text,
                          iyuuToken: iyuuCtrl.text,
                        );
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        if (!mounted) return;
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(res.message)));
                      },
                child: const Text('仅保存'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (urlCtrl.text.trim().isEmpty ||
                            keyCtrl.text.trim().isEmpty) {
                          setDlgState(() => errorMsg = '请填写服务器地址和 API Key（必填）');
                          return;
                        }
                        setDlgState(() {
                          busy = true;
                          errorMsg = null;
                        });
                        final res = await ctrl.startCloudHosting(
                          serverUrl: urlCtrl.text,
                          apiKey: keyCtrl.text,
                          iyuuToken: iyuuCtrl.text,
                        );
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        if (!mounted) return;
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(res.message)));
                      },
                child: Text(busy ? '处理中...' : '保存并启动托管'),
              ),
            ],
          );
        },
      ),
    );
    urlCtrl.dispose();
    keyCtrl.dispose();
    iyuuCtrl.dispose();
  }

  Widget _buildCloudHostingCard(AppColors c, AppController ctrl, bool wide) {
    final st = ctrl.settings;
    final hosted = st.cloudHosted;
    final hasServer = st.cloudServerUrl.trim().isNotEmpty;
    final hasKey = st.cloudApiKey.trim().isNotEmpty;
    final hasIyuu = st.cloudIyuuToken.trim().isNotEmpty;

    return SoftCard(
      radius: 20,
      padding: EdgeInsets.all(wide ? 22 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_done_outlined, size: 19, color: c.gold),
                    const SizedBox(width: 8),
                    Text(
                      '云端定时托管',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: hosted ? '已同步托管' : '未启动托管',
                      color: hosted ? c.success : c.textMuted,
                      backgroundColor: hosted
                          ? c.successSoft
                          : c.surfaceElevated,
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  onPressed: () => _showCloudServerDialog(ctrl),
                  icon: const Icon(Icons.dns_outlined, size: 16),
                  label: const Text('设置服务器'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '每日 12:00 (UTC+8) 云端自动执行服务器下发的最新活动规则；填入 IYUU Token 可接收微信战报（支持多账号，留空则不推送）。',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                Text(
                  '服务器：${hasServer ? st.cloudServerUrl : '未设置'}',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
                Text(
                  'API Key：${hasKey ? '已配置' : '未填写（必填）'}',
                  style: TextStyle(
                    fontSize: 13,
                    color: hasKey ? c.success : c.warn,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '微信推送：${hasIyuu ? '已配置 IYUU Token' : '未填（不推送）'}',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: ctrl.cloudHostingBusy
                    ? null
                    : () async {
                        if (!hasServer || !hasKey) {
                          await _showCloudServerDialog(ctrl);
                          return;
                        }
                        final res = await ctrl.startCloudHosting();
                        if (!mounted) return;
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(res.message)));
                      },
                icon: ctrl.cloudHostingBusy
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.surface,
                        ),
                      )
                    : const Icon(Icons.cloud_upload_rounded, size: 17),
                label: const Text('同步凭据并启动托管'),
              ),
              FilledButton.tonalIcon(
                onPressed: ctrl.cloudHostingBusy
                    ? null
                    : () async {
                        if (!hasServer || !hasKey) {
                          await _showCloudServerDialog(ctrl);
                          return;
                        }
                        final res = await ctrl.triggerCloudRun();
                        if (!mounted) return;
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(res.message)));
                      },
                icon: const Icon(Icons.play_arrow_rounded, size: 17),
                label: const Text('云端立即执行'),
              ),
              OutlinedButton.icon(
                onPressed: !hasServer
                    ? null
                    : () {
                        var raw = st.cloudServerUrl.trim();
                        if (!raw.endsWith('/')) raw = '$raw/';
                        final uri = Uri.tryParse(raw);
                        if (uri != null) {
                          launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      },
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('控制台'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.danger,
                  side: BorderSide(color: c.danger.withValues(alpha: 0.35)),
                ),
                onPressed: ctrl.cloudHostingBusy
                    ? null
                    : () async {
                        final res = await ctrl.stopCloudHosting();
                        if (!mounted) return;
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(res.message)));
                      },
                icon: const Icon(Icons.cloud_off_rounded, size: 16),
                label: const Text('取消托管'),
              ),
            ],
          ),
          if (ctrl.cloudStatusMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                ctrl.cloudStatusMessage!,
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRoleDropdownGrid({
    required bool wide,
    required List<DnfRegionGroup> regions,
    required DnfRegionGroup? currentRegion,
    required List<DnfRoleInfo> roles,
    required bool loggedIn,
    required bool loadingRoles,
  }) {
    final regionDropdown = DropdownButtonFormField<String>(
      initialValue: regions.any((g) => g.id == _selectedRegionId)
          ? _selectedRegionId
          : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: '1. 大区组'),
      items: regions
          .map(
            (g) => DropdownMenuItem(
              value: g.id,
              child: Text(
                '${g.name} (${g.servers.length})',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: regions.isEmpty
          ? null
          : (v) {
              if (v == null) return;
              final group = regions.firstWhere((g) => g.id == v);
              final nextArea = group.servers.isNotEmpty
                  ? group.servers.first.id
                  : '';
              setState(() {
                _selectedRegionId = v;
                _selectedAreaId = nextArea;
                _selectedRoleId = '';
              });
              if (nextArea.isNotEmpty && loggedIn) {
                widget.controller.loadRoles(nextArea);
              }
            },
    );

    final servers = currentRegion?.servers ?? const <DnfServerItem>[];
    final serverDropdown = DropdownButtonFormField<String>(
      initialValue: servers.any((s) => s.id == _selectedAreaId)
          ? _selectedAreaId
          : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: '2. 服务器'),
      items: servers
          .map(
            (s) => DropdownMenuItem(
              value: s.id,
              child: Text(
                '${s.name} (${s.id})',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: servers.isEmpty
          ? null
          : (v) {
              if (v == null) return;
              setState(() {
                _selectedAreaId = v;
                _selectedRoleId = '';
              });
              if (loggedIn) {
                widget.controller.loadRoles(v);
              }
            },
    );

    final roleDropdown = DropdownButtonFormField<String>(
      initialValue: roles.any((r) => r.roleId == _selectedRoleId)
          ? _selectedRoleId
          : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: loadingRoles ? '3. 角色（查询中...）' : '3. 领奖角色',
      ),
      items: roles
          .map(
            (r) => DropdownMenuItem(
              value: r.roleId,
              child: Text(
                '${r.roleName}${r.roleLevel.isNotEmpty ? ' (Lv.${r.roleLevel})' : ''}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (!loggedIn || roles.isEmpty)
          ? null
          : (v) {
              if (v != null) setState(() => _selectedRoleId = v);
            },
    );

    if (wide) {
      return Row(
        children: [
          Expanded(child: regionDropdown),
          const SizedBox(width: 10),
          Expanded(child: serverDropdown),
          const SizedBox(width: 10),
          Expanded(child: roleDropdown),
        ],
      );
    }

    return Column(
      children: [
        regionDropdown,
        const SizedBox(height: 10),
        serverDropdown,
        const SizedBox(height: 10),
        roleDropdown,
      ],
    );
  }
}

class _AvatarBox extends StatelessWidget {
  const _AvatarBox({required this.avatarUrl, required this.loggedIn});

  final String? avatarUrl;
  final bool loggedIn;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: loggedIn ? c.gold.withValues(alpha: 0.5) : c.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: (avatarUrl != null && avatarUrl!.isNotEmpty)
          ? Image.network(
              avatarUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.person_rounded, color: c.textMuted, size: 28),
            )
          : Icon(Icons.qr_code_2_rounded, color: c.textMuted, size: 28),
    );
  }
}

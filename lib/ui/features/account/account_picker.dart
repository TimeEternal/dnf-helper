import 'package:material_ui/material_ui.dart';

import '../../../domain/models/account_models.dart';
import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../auth/qq_login_webview_page.dart';
import 'chronicle_partner_dialog.dart';

Future<void> openAccountLogin(
  BuildContext context,
  AppController controller, {
  bool addAccount = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = await QqLoginWebViewPage.open(
    context,
    controller: controller,
    mode: LoginFlowMode.dualQr,
    addAccount: addAccount,
  );
  if (message != null && messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<void> selectSavedAccount(
  BuildContext context,
  AppController controller,
  String id,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await controller.selectAccount(id);
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('无法切换账号，请重试')));
    }
  }
}

Future<void> showAccountSwitcher(
  BuildContext context,
  AppController controller, {
  VoidCallback? onManage,
}) async {
  const add = ':add';
  const manage = ':manage';
  const bindPartners = ':bindPartners';
  Widget content(BuildContext routeContext) => AccountListPanel(
    controller: controller,
    onSelect: (id) => Navigator.of(routeContext).pop(id),
    onAdd: () => Navigator.of(routeContext).pop(add),
    onBindPartners: () => Navigator.of(routeContext).pop(bindPartners),
    onManage: onManage == null
        ? null
        : () => Navigator.of(routeContext).pop(manage),
  );
  final layoutIsWide = MediaQuery.sizeOf(context).width >= 780;
  final choice = layoutIsWide
      ? await showDialog<String>(
          context: context,
          builder: (ctx) =>
              Dialog(child: SizedBox(width: 390, child: content(ctx))),
        )
      : await showModalBottomSheet<String>(
          context: context,
          useRootNavigator: true,
          useSafeArea: true,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (ctx) => SafeArea(top: false, child: content(ctx)),
        );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case add:
      await openAccountLogin(context, controller, addAccount: true);
    case manage:
      onManage?.call();
    case bindPartners:
      await showChroniclePartnerDialog(context, controller);
    default:
      await selectSavedAccount(context, controller, choice);
  }
}

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.account, this.size = 36});

  final AccountProfile account;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fallback = Center(
      child: Icon(Icons.person_rounded, color: c.accent, size: size * 0.55),
    );
    final url = Uri.tryParse(account.avatarUrl ?? '');
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.34),
      child: ColoredBox(
        color: c.surfaceElevated,
        child: SizedBox(
          width: size,
          height: size,
          child: url?.scheme == 'https'
              ? Image.network(
                  url.toString(),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => fallback,
                )
              : fallback,
        ),
      ),
    );
  }
}

class AccountListPanel extends StatelessWidget {
  const AccountListPanel({
    super.key,
    required this.controller,
    required this.onSelect,
    required this.onAdd,
    this.onManage,
    this.onBindPartners,
  });

  final AppController controller;
  final ValueChanged<String> onSelect;
  final VoidCallback onAdd;
  final VoidCallback? onManage;
  final VoidCallback? onBindPartners;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'QQ 账号',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (MediaQuery.sizeOf(context).height * 0.24).clamp(
                  70.0,
                  290.0,
                ),
              ),
              child: ListView.separated(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: controller.accounts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 5),
                itemBuilder: (context, index) {
                  final account = controller.accounts[index];
                  final selected = account.id == controller.activeAccountId;
                  final auth = controller.accountAuth(account.id);
                  final detail = account.roleDescription;
                  final status =
                      auth?.loggedIn == true && auth?.hasHelperAuth == true
                      ? '已连接'
                      : auth?.loggedIn == true || auth?.hasHelperAuth == true
                      ? '部分连接'
                      : auth?.webState == ChannelAuthState.unknown ||
                            auth?.helperState == ChannelAuthState.unknown
                      ? '待检查'
                      : auth != null && account.lastLoginAt != null
                      ? '需登录'
                      : account.lastLoginAt == null
                      ? '未登录'
                      : '';
                  return Material(
                    color: selected
                        ? c.accent.withValues(alpha: 0.09)
                        : c.surface,
                    borderRadius: BorderRadius.circular(13),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: controller.accountBusy
                          ? null
                          : () => onSelect(account.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            AccountAvatar(account: account, size: 32),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    account.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    [
                                      if (detail.isNotEmpty) detail,
                                      if (status.isNotEmpty) status,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (selected)
                              Icon(
                                Icons.check_rounded,
                                size: 17,
                                color: c.accent,
                                semanticLabel: '当前账号',
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: controller.accountBusy ? null : onAdd,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
              label: const Text('添加账号'),
            ),
            Tooltip(
              message: '选择两个已登录助手的账号绑定编年有礼搭档',
              child: OutlinedButton.icon(
                onPressed:
                    controller.accountBusy ||
                        controller.runInProgress ||
                        controller.accounts
                                .where((a) => a.helperAuth?.isValid == true)
                                .length <
                            2
                    ? null
                    : onBindPartners ??
                          () => showChroniclePartnerDialog(context, controller),
                icon: const Icon(Icons.link_rounded, size: 17),
                label: const Text('编年搭档互绑'),
              ),
            ),
            if (onManage != null)
              TextButton(onPressed: onManage, child: const Text('管理账号')),
          ],
        ),
      ),
    );
  }
}

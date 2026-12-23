import 'package:material_ui/material_ui.dart';

import '../../../domain/models/account_models.dart';
import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import 'account_picker.dart';

class ChroniclePartnerDetails extends StatefulWidget {
  const ChroniclePartnerDetails({
    super.key,
    required this.controller,
    required this.account,
    required this.visible,
    required this.canQuery,
    required this.revision,
  });

  final AppController controller;
  final AccountProfile account;
  final bool visible;
  final bool canQuery;
  final int revision;

  @override
  State<ChroniclePartnerDetails> createState() =>
      _ChroniclePartnerDetailsState();
}

class _ChroniclePartnerDetailsState extends State<ChroniclePartnerDetails> {
  Future<SavedChroniclePartner>? _pending;
  bool _refreshQueued = false;

  bool get _hasHelper => widget.account.helperAuth?.isValid == true;

  @override
  void initState() {
    super.initState();
    _scheduleRefresh();
  }

  @override
  void didUpdateWidget(ChroniclePartnerDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.account.id != widget.account.id ||
        oldWidget.revision != widget.revision ||
        oldWidget.account.helperAuth?.userId !=
            widget.account.helperAuth?.userId ||
        oldWidget.account.helperAuth?.token != widget.account.helperAuth?.token;
    if (changed) _pending = null;
    if (changed ||
        !oldWidget.visible && widget.visible ||
        !oldWidget.canQuery && widget.canQuery && _pending == null) {
      _scheduleRefresh();
    }
  }

  void _scheduleRefresh() {
    if (!widget.visible || !widget.canQuery || !_hasHelper || _refreshQueued) {
      return;
    }
    _refreshQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshQueued = false;
      if (mounted && widget.visible && widget.canQuery && _hasHelper) {
        _refresh();
      }
    });
  }

  void _refresh() {
    setState(() {
      _pending = widget.controller.loadSavedChroniclePartner(widget.account.id);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SavedChroniclePartner>(
    future: _pending,
    builder: (context, snapshot) {
      final c = context.colors;
      final loading =
          _hasHelper &&
          (_pending != null &&
                  snapshot.connectionState != ConnectionState.done ||
              _pending == null && widget.canQuery && widget.visible);
      final info =
          _pending != null &&
              !loading &&
              _hasHelper &&
              snapshot.data?.account.id == widget.account.id
          ? snapshot.data?.info
          : null;
      final bound = info?.hasPartner == true;
      final matchingAccount = bound && info!.partnerUserId.isNotEmpty
          ? widget.controller.accounts
                .where(
                  (account) =>
                      account.id != widget.account.id &&
                      account.helperAuth?.userId.trim() == info.partnerUserId,
                )
                .firstOrNull
          : null;
      final status = loading
          ? '查询中'
          : info == null
          ? '待确认'
          : bound
          ? '已绑定'
          : '未绑定';
      final color = loading || info == null
          ? c.warn
          : bound
          ? c.success
          : c.textSecondary;
      final detail = !_hasHelper
          ? '登录 DNF 助手后可查看搭档'
          : loading
          ? '正在查询编年有礼搭档…'
          : info == null
          ? (_pending == null && !widget.canQuery
                ? '当前账号有任务执行中'
                : snapshot.data?.message ?? '暂时无法查询，请刷新')
          : !bound
          ? '尚未绑定搭档'
          : matchingAccount != null
          ? matchingAccount.displayName
          : info.partnerNickname.isNotEmpty
          ? info.partnerNickname
          : '暂无搭档昵称';
      final qq = matchingAccount?.uin ?? matchingAccount?.helperAuth?.uin;
      final hasQq =
          qq != null &&
          RegExp(r'^\d{5,15}$').hasMatch(qq) &&
          detail != 'QQ $qq';

      return Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.link_rounded, size: 19, color: c.accent),
                const SizedBox(width: 7),
                const Expanded(
                  child: Text(
                    '我的搭档',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                StatusPill(
                  label: status,
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.12),
                ),
                IconButton(
                  tooltip: '刷新搭档',
                  visualDensity: VisualDensity.compact,
                  onPressed: !_hasHelper || loading || !widget.canQuery
                      ? null
                      : _refresh,
                  icon: loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 19),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                if (matchingAccount != null) ...[
                  AccountAvatar(account: matchingAccount, size: 34),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: bound ? 14 : 13,
                          color: bound ? c.textPrimary : c.textSecondary,
                          fontWeight: bound
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                      if (hasQq)
                        Text(
                          'QQ $qq',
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
          ],
        ),
      );
    },
  );
}

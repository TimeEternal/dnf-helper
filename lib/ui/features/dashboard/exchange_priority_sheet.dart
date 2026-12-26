import 'package:material_ui/material_ui.dart';

import '../../../domain/models/activity_models.dart';
import '../../core/theme/app_theme.dart';

class ExchangePrioritySheet extends StatefulWidget {
  const ExchangePrioritySheet({
    super.key,
    required this.activityName,
    required this.currencyName,
    required this.catalog,
    required this.truncateExchange,
    this.initialPrefs,
  });

  final String activityName;
  final String currencyName;
  final List<ExchangePriorityItem> catalog;
  final bool truncateExchange;
  final List<ExchangePriorityPref>? initialPrefs;

  static Future<List<ExchangePriorityPref>?> show(
    BuildContext context, {
    required String activityName,
    required String currencyName,
    required List<ExchangePriorityItem> catalog,
    required bool truncateExchange,
    List<ExchangePriorityPref>? initialPrefs,
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    if (isWide) {
      return showDialog<List<ExchangePriorityPref>>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: ExchangePrioritySheet(
              activityName: activityName,
              currencyName: currencyName,
              catalog: catalog,
              truncateExchange: truncateExchange,
              initialPrefs: initialPrefs,
            ),
          ),
        ),
      );
    }
    return showModalBottomSheet<List<ExchangePriorityPref>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.86,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (_, _) => ExchangePrioritySheet(
          activityName: activityName,
          currencyName: currencyName,
          catalog: catalog,
          truncateExchange: truncateExchange,
          initialPrefs: initialPrefs,
        ),
      ),
    );
  }

  @override
  State<ExchangePrioritySheet> createState() => _ExchangePrioritySheetState();
}

class _ExchangePrioritySheetState extends State<ExchangePrioritySheet> {
  late List<ExchangePriorityItem> _items;

  @override
  void initState() {
    super.initState();
    _items = List<ExchangePriorityItem>.from(
      resolveOrderedExchangeCatalog(widget.catalog, widget.initialPrefs),
    );
  }

  void _moveItem(int from, int to) {
    if (to < 0 || to >= _items.length || from == to) return;
    setState(() {
      final item = _items.removeAt(from);
      _items.insert(to, item);
    });
  }

  void _resetDefault() {
    setState(() {
      _items = List<ExchangePriorityItem>.from(widget.catalog);
    });
  }

  void _save() {
    final prefs = _items
        .map((item) => ExchangePriorityPref(key: item.key, enabled: item.enabled))
        .toList();
    Navigator.of(context).pop(prefs);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    var enabledRank = 0;

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                Icon(Icons.low_priority_rounded, size: 20, color: c.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '兑换优先级设置',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        widget.activityName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 17, color: c.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.truncateExchange
                          ? '截断式兑换：按从上到下顺序执行，必须把当前第一顺位兑满上限（或全服售罄）才会兑换下一项；${widget.currencyName}不足时直接停止等待，不会先换后面的奖品。关闭开关的项会被跳过。'
                          : '按从上到下顺序兑换已开启的奖品，关闭开关的项会被跳过。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              buildDefaultDragHandles: false,
              itemCount: _items.length,
              onReorderItem: (oldIndex, newIndex) {
                setState(() {
                  final item = _items.removeAt(oldIndex);
                  _items.insert(newIndex, item);
                });
              },
              itemBuilder: (context, index) {
                final item = _items[index];
                final rank = item.enabled ? ++enabledRank : null;
                final metaParts = <String>[
                  if (item.cost != null) '${item.cost} ${widget.currencyName}',
                  if (item.userLimit != null && item.userLimit! > 1)
                    '限兑 ${item.userLimit} 次',
                ];
                return Container(
                  key: ValueKey(item.key),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: item.enabled ? c.canvas : c.surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: rank == 1
                          ? c.accent.withValues(alpha: 0.45)
                          : c.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      ReorderableDragStartListener(
                        index: index,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            size: 18,
                            color: c.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: rank == 1
                              ? c.accent
                              : (rank != null
                                    ? c.accentSoft
                                    : c.surface),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          rank != null ? '$rank' : '-',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: rank == 1
                                ? Colors.white
                                : (rank != null ? c.accent : c.textMuted),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: item.enabled
                                    ? c.textPrimary
                                    : c.textMuted,
                              ),
                            ),
                            if (metaParts.isNotEmpty)
                              Text(
                                metaParts.join(' · '),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: c.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '上移',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.keyboard_arrow_up_rounded,
                          size: 19,
                          color: index == 0
                              ? c.border
                              : c.textSecondary,
                        ),
                        onPressed: index == 0
                            ? null
                            : () => _moveItem(index, index - 1),
                      ),
                      IconButton(
                        tooltip: '下移',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 19,
                          color: index == _items.length - 1
                              ? c.border
                              : c.textSecondary,
                        ),
                        onPressed: index == _items.length - 1
                            ? null
                            : () => _moveItem(index, index + 1),
                      ),
                      Switch(
                        value: item.enabled,
                        onChanged: (v) {
                          setState(() {
                            _items[index] = item.copyWith(enabled: v);
                          });
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _resetDefault,
                  icon: const Icon(Icons.restart_alt_rounded, size: 17),
                  label: const Text('恢复默认'),
                ),
                const Spacer(),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_rounded, size: 17),
                  label: const Text('保存优先级'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

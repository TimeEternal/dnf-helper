import 'package:material_ui/material_ui.dart';

import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';

class DailyClaimSettings extends StatelessWidget {
  const DailyClaimSettings({super.key, required this.controller});

  final AppController controller;

  Future<void> _editTime(BuildContext context) async {
    final seconds = controller.settings.dailyClaimTimeSeconds;
    var hour = seconds ~/ 3600;
    var minute = seconds ~/ 60 % 60;
    var second = seconds % 60;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('设置定时领取时间'),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 24,
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('北京时间（UTC+8）'),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _timeDropdown(
                        '时',
                        hour,
                        24,
                        (value) => setState(() => hour = value),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _timeDropdown(
                        '分',
                        minute,
                        60,
                        (value) => setState(() => minute = value),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _timeDropdown(
                        '秒',
                        second,
                        60,
                        (value) => setState(() => second = value),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(hour * 3600 + minute * 60 + second),
              child: const Text('保存时间'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || selected == null) return;
    try {
      await controller.updateSettings(
        (settings) => settings.copyWith(dailyClaimTimeSeconds: selected),
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存领取时间失败，请重试')));
      }
    }
  }

  Widget _timeDropdown(
    String label,
    int value,
    int count,
    ValueChanged<int> onChanged,
  ) => DropdownButtonFormField<int>(
    initialValue: value,
    isExpanded: true,
    menuMaxHeight: 300,
    decoration: InputDecoration(
      labelText: label,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    ),
    items: List.generate(
      count,
      (i) =>
          DropdownMenuItem(value: i, child: Text(i.toString().padLeft(2, '0'))),
    ),
    onChanged: (value) {
      if (value != null) onChanged(value);
    },
  );

  @override
  Widget build(BuildContext context) {
    final settings = controller.settings;
    final c = context.colors;
    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: Icon(Icons.schedule_rounded, color: c.accent),
          title: const Text('每天自动领取'),
          subtitle: const Text('本地定时 · 北京时间 · 依次领取已登录账号'),
          value: settings.dailyClaimEnabled,
          onChanged: (enabled) => controller.updateSettings(
            (settings) => settings.copyWith(dailyClaimEnabled: enabled),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6, right: 4),
          child: Row(
            children: [
              const Expanded(child: Text('领取时间')),
              OutlinedButton.icon(
                onPressed: () => _editTime(context),
                icon: const Icon(Icons.expand_more_rounded, size: 18),
                label: Text(settings.dailyClaimTimeLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

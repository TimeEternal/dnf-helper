import 'package:material_ui/material_ui.dart';

import '../../../domain/models/account_models.dart';
import '../../app_controller.dart';

Future<void> showChroniclePartnerDialog(
  BuildContext context,
  AppController controller,
) async {
  final eligible = controller.accounts
      .where((account) => account.helperAuth?.isValid == true)
      .toList();
  if (eligible.length < 2) return;

  var first =
      eligible.any((account) => account.id == controller.activeAccountId)
      ? controller.activeAccountId
      : eligible.first.id;
  String? second;
  final pair = await showDialog<(String, String)>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('编年有礼搭档互绑'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('选择两个已登录 DNF 助手的本地账号。已有搭档的账号需要先确认官方搭档关系。'),
              const SizedBox(height: 20),
              _accountDropdown(
                label: '账号一',
                accounts: eligible,
                selected: first,
                onChanged: (value) => setState(() {
                  if (value != null) first = value;
                }),
              ),
              const SizedBox(height: 8),
              const Icon(Icons.link_rounded),
              const SizedBox(height: 8),
              _accountDropdown(
                label: '账号二',
                accounts: eligible,
                selected: second,
                onChanged: (value) => setState(() => second = value),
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
            onPressed: second == null || first == second
                ? null
                : () => Navigator.of(dialogContext).pop((first, second!)),
            child: const Text('确认绑定'),
          ),
        ],
      ),
    ),
  );

  if (pair == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(const SnackBar(content: Text('正在查询双方搭档状态…')));
  final result = await controller.bindSavedChroniclePartners(pair.$1, pair.$2);
  if (messenger.mounted) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(result.message)));
  }
}

Widget _accountDropdown({
  required String label,
  required List<AccountProfile> accounts,
  required String? selected,
  required ValueChanged<String?> onChanged,
}) => DropdownButtonFormField<String>(
  initialValue: selected,
  isExpanded: true,
  decoration: InputDecoration(labelText: label),
  items: accounts.map((account) {
    final qq = account.uin ?? account.helperAuth?.uin;
    final name = account.displayName;
    final title = qq != null && name != 'QQ $qq' ? '$name · QQ $qq' : name;
    return DropdownMenuItem(
      value: account.id,
      child: Text(title, overflow: TextOverflow.ellipsis),
    );
  }).toList(),
  onChanged: onChanged,
);

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../domain/models/activity_models.dart';
import '../../core/theme/app_theme.dart';

const _uuid = Uuid();

const List<String> kActivityCategories = [
  '官网活动',
  'DNF助手',
  '心悦',
  '联动活动',
  '道聚城',
  '自定义',
];

class ActivityEditorSheet extends StatefulWidget {
  const ActivityEditorSheet({super.key, this.initial, this.now});

  final ActivityConfig? initial;
  final DateTime? now;

  static Future<ActivityConfig?> show(
    BuildContext context, {
    ActivityConfig? initial,
    DateTime? now,
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    if (isWide) {
      return showDialog<ActivityConfig>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 740),
            child: ActivityEditorSheet(initial: initial, now: now),
          ),
        ),
      );
    }
    return showModalBottomSheet<ActivityConfig>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.96,
        expand: false,
        builder: (_, _) => ActivityEditorSheet(initial: initial, now: now),
      ),
    );
  }

  @override
  State<ActivityEditorSheet> createState() => _ActivityEditorSheetState();
}

class _ActivityEditorSheetState extends State<ActivityEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _urlCtrl;
  late String _category;
  String? _expiresAt;
  late List<ActivityStep> _steps;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _nameCtrl = TextEditingController(text: init?.name ?? '');
    _descCtrl = TextEditingController(text: init?.description ?? '');
    _urlCtrl = TextEditingController(text: init?.url ?? '');
    _category = init?.category ?? '官网活动';
    if (!kActivityCategories.contains(_category)) {
      _category = '自定义';
    }
    _expiresAt = normalizeActivityExpiresAt(init?.expiresAt);
    _steps = List<ActivityStep>.from(init?.steps ?? const []);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _addOrEditStep([int? index]) async {
    final existing = index != null ? _steps[index] : null;
    final edited = await _StepEditDialog.show(context, initial: existing);
    if (edited == null) return;
    setState(() {
      if (index != null) {
        _steps[index] = edited;
      } else {
        _steps.add(edited);
      }
    });
  }

  Future<void> _pickExpiryDate() async {
    final current = (widget.now ?? DateTime.now()).toUtc().add(
      const Duration(hours: 8),
    );
    final firstDate = DateTime(current.year, current.month, current.day);
    final lastDate = DateTime(2035, 12, 31);
    var initialDate = firstDate.add(const Duration(days: 7));
    if (_expiresAt != null) {
      final parsed = parseActivityExpiryUtc(_expiresAt);
      if (parsed != null) {
        final bj = parsed
            .subtract(const Duration(seconds: 1))
            .add(const Duration(hours: 8));
        final candidate = DateTime(bj.year, bj.month, bj.day);
        if (!candidate.isBefore(firstDate) && !candidate.isAfter(lastDate)) {
          initialDate = candidate;
        }
      }
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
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

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写活动名称')),
      );
      return;
    }
    final currentNow = widget.now ?? DateTime.now();
    if (_expiresAt != null && isActivityExpiredAt(_expiresAt, currentNow)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该截止日期已过期，请重新选择或设为长期有效')),
      );
      return;
    }
    final now = currentNow.toIso8601String();
    final config = ActivityConfig(
      id: widget.initial?.id ?? 'custom-${_uuid.v4().substring(0, 8)}',
      name: name,
      description: _descCtrl.text.trim(),
      category: _category,
      url: _urlCtrl.text.trim(),
      enabled: widget.initial?.enabled ?? true,
      isTemplate: widget.initial?.isTemplate ?? false,
      expiresAt: _expiresAt,
      createdAt: widget.initial?.createdAt ?? now,
      updatedAt: now,
      steps: _steps,
    );
    Navigator.of(context).pop(config);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                Icon(Icons.tune_rounded, size: 20, color: c.gold),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.initial == null ? '新建活动规则' : '编辑活动规则',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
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
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '活动名称',
                    hintText: '例如：2026 嘉年华每日签到',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _category,
                        decoration: const InputDecoration(labelText: '所属分类'),
                        items: kActivityCategories
                            .map(
                              (cat) => DropdownMenuItem(
                                value: cat,
                                child: Text(cat),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _category = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.event_available_rounded,
                        size: 19,
                        color: _expiresAt != null ? c.warn : c.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '活动有效期（到期自动清理）',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatActivityExpiryDescription(_expiresAt),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: _expiresAt != null
                                    ? c.warn
                                    : c.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_expiresAt != null)
                        TextButton(
                          onPressed: () => setState(() => _expiresAt = null),
                          child: const Text('设为长期'),
                        ),
                      OutlinedButton(
                        onPressed: _pickExpiryDate,
                        child: Text(_expiresAt == null ? '设截止日' : '修改'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: '活动页面 URL（用作 Referer）',
                    hintText: 'https://dnf.qq.com/cp/...',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: '简介说明（选填）',
                    hintText: '简要记录奖励内容或活动截止时间',
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Text(
                      '执行步骤（${_steps.length}）',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () => _addOrEditStep(),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('添加步骤'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_steps.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      '还没有步骤。点击右上角「添加步骤」，或在「采集」页打开官方活动页自动捕获。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: c.textMuted),
                    ),
                  )
                else
                  ...List.generate(_steps.length, (i) {
                    final step = _steps[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.border),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            value: step.enabled,
                            onChanged: (v) {
                              setState(() {
                                _steps[i] = step.copyWith(enabled: v ?? true);
                              });
                            },
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  step.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _stepSubtitle(step),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontFamily: 'monospace',
                                    color: c.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '编辑步骤',
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: c.textSecondary,
                            ),
                            onPressed: () => _addOrEditStep(i),
                          ),
                          IconButton(
                            tooltip: '删除步骤',
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: c.danger,
                            ),
                            onPressed: () {
                              setState(() => _steps.removeAt(i));
                            },
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_rounded, size: 17),
                  label: const Text('保存活动'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _stepSubtitle(ActivityStep step) {
    return switch (step.kind) {
      StepKind.ams =>
        'AMS | act=${step.ams?.iActivityId} flow=${step.ams?.iFlowId}',
      StepKind.ide =>
        'IDE | chart=${step.ide?.iChartId} token=${step.ide?.sIdeToken}',
      StepKind.ideBind =>
        'IDE_BIND | query=${step.ideBind?.queryChartId} commit=${step.ideBind?.commitChartId}',
      StepKind.ceiba =>
        'CEIBA | biz=${step.ceiba?.bizId} act=${step.ceiba?.actId} flow=${step.ceiba?.flowId}',
      StepKind.chronicle => 'CHRONICLE 4.0 | 行为上报 + 经验 + 签到 + 等级奖励',
      StepKind.helperAct =>
        'HELPER_ACT | act=${step.helperAct?.activityId} route=${step.helperAct?.routePrefix}',
      StepKind.http => '${step.http?.method ?? 'POST'} ${step.http?.url ?? ''}',
    };
  }
}

class _StepEditDialog extends StatefulWidget {
  const _StepEditDialog({this.initial});

  final ActivityStep? initial;

  static Future<ActivityStep?> show(
    BuildContext context, {
    ActivityStep? initial,
  }) {
    return showDialog<ActivityStep>(
      context: context,
      builder: (_) => _StepEditDialog(initial: initial),
    );
  }

  @override
  State<_StepEditDialog> createState() => _StepEditDialogState();
}

class _StepEditDialogState extends State<_StepEditDialog> {
  late StepKind _kind;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _f1Ctrl;
  late final TextEditingController _f2Ctrl;
  late final TextEditingController _f3Ctrl;
  late final TextEditingController _endpointCtrl;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _kind = init?.kind ?? StepKind.ide;
    _nameCtrl = TextEditingController(text: init?.name ?? '');
    _f1Ctrl = TextEditingController();
    _f2Ctrl = TextEditingController();
    _f3Ctrl = TextEditingController();
    _endpointCtrl = TextEditingController();
    _loadFieldsFromInitial(init);
  }

  void _loadFieldsFromInitial(ActivityStep? init) {
    if (init == null) return;
    switch (init.kind) {
      case StepKind.ams:
        _f1Ctrl.text = init.ams?.iActivityId ?? '';
        _f2Ctrl.text = init.ams?.iFlowId ?? '';
        _f3Ctrl.text = init.ams?.sServiceType ?? 'dnf';
        _endpointCtrl.text = init.ams?.endpoint ?? '';
      case StepKind.ide:
        _f1Ctrl.text = init.ide?.iChartId ?? '';
        _f2Ctrl.text = init.ide?.sIdeToken ?? '';
        _f3Ctrl.text = init.ide?.iSubChartId ?? '';
        _endpointCtrl.text =
            init.ide?.endpoint ?? 'https://x6m5.ams.game.qq.com/ide/';
      case StepKind.ideBind:
        _f1Ctrl.text = init.ideBind?.queryChartId ?? '';
        _f2Ctrl.text = init.ideBind?.queryToken ?? '';
        _f3Ctrl.text =
            '${init.ideBind?.commitChartId ?? ''}:${init.ideBind?.commitToken ?? ''}';
        _endpointCtrl.text =
            init.ideBind?.endpoint ?? 'https://x6m5.ams.game.qq.com/ide/';
      case StepKind.ceiba:
        _f1Ctrl.text = init.ceiba?.bizId ?? 'tgclub';
        _f2Ctrl.text = init.ceiba?.actId ?? '';
        _f3Ctrl.text = init.ceiba?.flowId ?? '';
        _endpointCtrl.text = init.ceiba?.endpoint ?? '';
      case StepKind.http:
        _f1Ctrl.text = init.http?.url ?? '';
        _f2Ctrl.text = init.http?.method ?? 'POST';
        _f3Ctrl.text = init.http?.bodyRaw ?? '';
      case StepKind.helperAct:
        _f1Ctrl.text = init.helperAct?.activityId ?? '';
        _f2Ctrl.text = init.helperAct?.routePrefix ?? 'treasure';
        _f3Ctrl.text = init.helperAct?.source ?? 'dz';
        _endpointCtrl.text =
            init.helperAct?.baseUrl ?? 'https://dzhu.qq.com/zangyi/activity/act';
      case StepKind.chronicle:
        break;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _f1Ctrl.dispose();
    _f2Ctrl.dispose();
    _f3Ctrl.dispose();
    _endpointCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim().isEmpty
        ? '${_kind.displayLabel} 步骤'
        : _nameCtrl.text.trim();
    final id = widget.initial?.id ?? _uuid.v4();
    final step = switch (_kind) {
      StepKind.ams => ActivityStep(
          id: id,
          name: name,
          kind: StepKind.ams,
          ams: AmsStepConfig(
            endpoint: _endpointCtrl.text.trim().isEmpty
                ? null
                : _endpointCtrl.text.trim(),
            sServiceType:
                _f3Ctrl.text.trim().isEmpty ? 'dnf' : _f3Ctrl.text.trim(),
            iActivityId: _f1Ctrl.text.trim(),
            iFlowId: _f2Ctrl.text.trim(),
          ),
        ),
      StepKind.ide => ActivityStep(
          id: id,
          name: name,
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: _endpointCtrl.text.trim().isEmpty
                ? 'https://x6m5.ams.game.qq.com/ide/'
                : _endpointCtrl.text.trim(),
            iChartId: _f1Ctrl.text.trim(),
            iSubChartId: _f3Ctrl.text.trim().isEmpty
                ? _f1Ctrl.text.trim()
                : _f3Ctrl.text.trim(),
            sIdeToken: _f2Ctrl.text.trim(),
          ),
        ),
      StepKind.ideBind => () {
          final commitParts = _f3Ctrl.text.trim().split(':');
          return ActivityStep(
            id: id,
            name: name,
            kind: StepKind.ideBind,
            ideBind: IdeBindStepConfig(
              endpoint: _endpointCtrl.text.trim().isEmpty
                  ? 'https://x6m5.ams.game.qq.com/ide/'
                  : _endpointCtrl.text.trim(),
              queryChartId: _f1Ctrl.text.trim(),
              queryToken: _f2Ctrl.text.trim(),
              commitChartId: commitParts.isNotEmpty ? commitParts.first : '',
              commitToken: commitParts.length > 1 ? commitParts[1] : '',
            ),
          );
        }(),
      StepKind.ceiba => ActivityStep(
          id: id,
          name: name,
          kind: StepKind.ceiba,
          ceiba: CeibaStepConfig(
            endpoint: _endpointCtrl.text.trim().isEmpty
                ? null
                : _endpointCtrl.text.trim(),
            bizId: _f1Ctrl.text.trim().isEmpty ? 'tgclub' : _f1Ctrl.text.trim(),
            actId: _f2Ctrl.text.trim(),
            flowId: _f3Ctrl.text.trim(),
          ),
        ),
      StepKind.helperAct => ActivityStep(
          id: id,
          name: name,
          kind: StepKind.helperAct,
          helperAct: HelperActStepConfig(
            baseUrl: _endpointCtrl.text.trim().isEmpty
                ? 'https://dzhu.qq.com/zangyi/activity/act'
                : _endpointCtrl.text.trim(),
            activityId: _f1Ctrl.text.trim(),
            routePrefix: _f2Ctrl.text.trim().isEmpty
                ? 'treasure'
                : _f2Ctrl.text.trim(),
            source: _f3Ctrl.text.trim().isEmpty ? 'dz' : _f3Ctrl.text.trim(),
            referer: widget.initial?.helperAct?.referer,
            topicId: widget.initial?.helperAct?.topicId,
            shareTaskFallbackId: widget.initial?.helperAct?.shareTaskFallbackId,
            completeTasks: widget.initial?.helperAct?.completeTasks ?? true,
            doLottery: widget.initial?.helperAct?.doLottery ?? true,
            maxLotteryDraws: widget.initial?.helperAct?.maxLotteryDraws ?? 50,
            claimCumRewards: widget.initial?.helperAct?.claimCumRewards ?? true,
            autoExchange: widget.initial?.helperAct?.autoExchange ?? true,
            truncateExchange:
                widget.initial?.helperAct?.truncateExchange ?? true,
            currencyName: widget.initial?.helperAct?.currencyName ?? '灵石',
            exchangeCatalog:
                widget.initial?.helperAct?.exchangeCatalog ?? const [],
          ),
        ),
      StepKind.chronicle => ActivityStep(
          id: id,
          name: name,
          kind: StepKind.chronicle,
          chronicle: const ChronicleStepConfig(),
        ),
      StepKind.http => ActivityStep(
          id: id,
          name: name,
          kind: StepKind.http,
          http: HttpStepConfig(
            url: _f1Ctrl.text.trim(),
            method: _f2Ctrl.text.trim().isEmpty
                ? 'POST'
                : _f2Ctrl.text.trim().toUpperCase(),
            bodyType: _f3Ctrl.text.trim().isEmpty ? 'none' : 'raw',
            bodyRaw:
                _f3Ctrl.text.trim().isEmpty ? null : _f3Ctrl.text.trim(),
          ),
        ),
    };
    Navigator.of(context).pop(step);
  }

  @override
  Widget build(BuildContext context) {
    final labels = switch (_kind) {
      StepKind.ams => ('iActivityId', 'iFlowId', 'sServiceType (如 dnf / djc)'),
      StepKind.ide => ('iChartId', 'sIdeToken', 'iSubChartId (留空同 iChartId)'),
      StepKind.ideBind => (
          'queryChartId',
          'queryToken',
          'commitChartId:commitToken',
        ),
      StepKind.ceiba => ('bizId (tgclub / gbot)', 'actId', 'flowId'),
      StepKind.http => ('请求 URL', 'Method (GET / POST)', 'Body（选填）'),
      StepKind.helperAct => ('activityId (如 1064)', 'routePrefix (如 treasure)', 'source (如 dz)'),
      StepKind.chronicle => ('', '', ''),
    };

    return AlertDialog(
      title: Text(widget.initial == null ? '新增步骤' : '编辑步骤'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<StepKind>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: '协议类型'),
                items: StepKind.values
                    .map(
                      (k) => DropdownMenuItem(
                        value: k,
                        child: Text('${k.displayLabel} (${k.wireValue})'),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _kind = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: '步骤名称'),
              ),
              if (_kind != StepKind.chronicle) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _f1Ctrl,
                  decoration: InputDecoration(labelText: labels.$1),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _f2Ctrl,
                  decoration: InputDecoration(labelText: labels.$2),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _f3Ctrl,
                  decoration: InputDecoration(labelText: labels.$3),
                ),
                if (_kind != StepKind.http) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _endpointCtrl,
                    decoration: const InputDecoration(
                      labelText: '接口 Endpoint（留空走默认网关）',
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}

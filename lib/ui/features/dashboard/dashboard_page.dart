import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../domain/models/account_models.dart';
import '../../../domain/models/activity_models.dart';
import '../../../domain/models/run_models.dart';
import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../auth/qq_login_webview_page.dart';
import '../account/account_picker.dart';
import 'activity_editor_sheet.dart';
import 'exchange_priority_sheet.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.controller,
    required this.onGoToAccount,
    required this.onGoToSniffer,
  });

  final AppController controller;
  final VoidCallback onGoToAccount;
  final VoidCallback onGoToSniffer;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  String _selectedCategory = '全部';
  String _logFilter = 'all'; // 'all' | 'success' | 'error'

  List<String> _buildCategories(List<ActivityConfig> list) {
    final cats = <String>{'全部'};
    for (final a in list) {
      if (a.category.trim().isNotEmpty) cats.add(a.category.trim());
    }
    return cats.toList();
  }

  Future<void> _openEditor([ActivityConfig? existing]) async {
    final res = await ActivityEditorSheet.show(
      context,
      initial: existing,
      now: widget.controller.currentTime,
    );
    if (res != null) {
      await widget.controller.upsertActivity(res);
    }
  }

  Future<void> _openDualLogin() async {
    final msg = await QqLoginWebViewPage.open(
      context,
      controller: widget.controller,
      mode: LoginFlowMode.dualQr,
    );
    if (!mounted || msg == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _confirmDelete(ActivityConfig activity) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('删除活动'),
        content: Text('确定删除「${activity.name}」吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.controller.deleteActivity(activity.id);
    }
  }

  void _openAddMenu() {
    final c = context.colors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '添加新活动',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              _SheetActionTile(
                icon: Icons.radar_rounded,
                iconBg: c.accentSoft,
                iconColor: c.accent,
                title: '打开内置浏览器采集活动',
                subtitle: '自动抓取 DNF 官网 / 心悦 / 嘉年华接口生成步骤',
                onTap: () {
                  Navigator.of(ctx).pop();
                  widget.onGoToSniffer();
                },
              ),
              const SizedBox(height: 10),
              _SheetActionTile(
                icon: Icons.edit_note_rounded,
                iconBg: c.successSoft,
                iconColor: c.success,
                title: '手动新建自定义活动',
                subtitle: '自定义 AMS / IDE / 心悦 / 编年执行步骤',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openEditor();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openReportSheet() {
    final isWide = MediaQuery.sizeOf(context).width >= 780;
    if (isWide) {
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '今日战报',
        barrierColor: Colors.black.withValues(alpha: 0.28),
        transitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (ctx, _, _) => Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: 420,
              height: double.infinity,
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (_, _) => _ReportSheetContent(
                  controller: widget.controller,
                  logFilter: _logFilter,
                  onFilterChanged: (f) => setState(() => _logFilter = f),
                  isSideDrawer: true,
                  onRunAll: () {
                    Navigator.of(ctx).pop();
                    widget.controller.runAll();
                  },
                ),
              ),
            ),
          ),
        ),
        transitionBuilder: (_, anim, _, child) {
          final offset = Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut));
          return SlideTransition(position: offset, child: child);
        },
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.78,
        minChildSize: 0.48,
        maxChildSize: 0.94,
        expand: false,
        builder: (_, scrollCtrl) => ListenableBuilder(
          listenable: widget.controller,
          builder: (_, _) => _ReportSheetContent(
            controller: widget.controller,
            logFilter: _logFilter,
            onFilterChanged: (f) => setState(() => _logFilter = f),
            scrollController: scrollCtrl,
            isSideDrawer: false,
            onRunAll: () {
              Navigator.of(ctx).pop();
              widget.controller.runAll();
            },
          ),
        ),
      ),
    );
  }

  void _openActivityDetail(ActivityConfig activity) {
    final isWide = MediaQuery.sizeOf(context).width >= 780;
    Widget buildBody(BuildContext sheetCtx, [ScrollController? scrollCtrl]) {
      return ListenableBuilder(
        listenable: widget.controller,
        builder: (_, _) {
          final fresh = widget.controller.activities.firstWhere(
            (a) => a.id == activity.id,
            orElse: () => activity,
          );
          return _ActivityDetailSheet(
            activity: fresh,
            controller: widget.controller,
            scrollController: scrollCtrl,
            isSideDrawer: isWide,
            onToggle: (v) => widget.controller.toggleActivity(fresh.id, v),
            onRunSingle: () {
              Navigator.of(sheetCtx).pop();
              widget.controller.runSingle(fresh.id);
            },
            onEdit: () {
              Navigator.of(sheetCtx).pop();
              _openEditor(fresh);
            },
            onDelete: () {
              Navigator.of(sheetCtx).pop();
              _confirmDelete(fresh);
            },
          );
        },
      );
    }

    if (isWide) {
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: activity.name,
        barrierColor: Colors.black.withValues(alpha: 0.28),
        transitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (ctx, _, _) => Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: 400,
              height: double.infinity,
              child: buildBody(ctx),
            ),
          ),
        ),
        transitionBuilder: (_, anim, _, child) {
          final offset = Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut));
          return SlideTransition(position: offset, child: child);
        },
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (_, scrollCtrl) => buildBody(ctx, scrollCtrl),
      ),
    );
  }

  _TileRunState _resolveTileState(ActivityConfig activity, AppController ctrl) {
    if (ctrl.isRunning && ctrl.currentActivityName == activity.name) {
      return const _TileRunState(
        kind: _TileStatusKind.running,
        subtitle: '正在领取中...',
      );
    }

    final summary = ctrl.latestSummary;
    if (summary != null) {
      final results = summary.results
          .where((r) => r.activityId == activity.id)
          .toList();
      if (results.isNotEmpty) {
        final successCount = results
            .where((r) => r.outcome == StepOutcome.success)
            .length;
        final claimedCount = results
            .where((r) => r.outcome == StepOutcome.alreadyClaimed)
            .length;
        final authExp = results.any(
          (r) => r.outcome == StepOutcome.authExpired,
        );
        final errCount = results
            .where((r) => r.outcome == StepOutcome.error)
            .length;
        final rewards = results.expand((r) => r.rewards).toList();

        if (authExp) {
          return const _TileRunState(
            kind: _TileStatusKind.warn,
            subtitle: '登录态失效 · 需刷新',
          );
        }
        if (rewards.isNotEmpty) {
          return _TileRunState(
            kind: _TileStatusKind.done,
            subtitle:
                '已获 ${rewards.first}${rewards.length > 1 ? ' 等${rewards.length}项' : ''}',
          );
        }
        if (successCount > 0) {
          return _TileRunState(
            kind: _TileStatusKind.done,
            subtitle: '已完成 · 成功 $successCount 步',
          );
        }
        if (claimedCount > 0 && errCount == 0) {
          return const _TileRunState(
            kind: _TileStatusKind.claimed,
            subtitle: '今日已领完',
          );
        }
        if (errCount > 0) {
          return _TileRunState(
            kind: _TileStatusKind.warn,
            subtitle: '$errCount 步执行异常',
          );
        }
      }
    }

    if (!activity.enabled) {
      return const _TileRunState(
        kind: _TileStatusKind.disabled,
        subtitle: '已停用 · 点圆钮开启',
      );
    }

    final isChronicle = activity.steps.any((s) => s.kind == StepKind.chronicle);
    final isHelperAct = activity.steps.any((s) => s.kind == StepKind.helperAct);
    return _TileRunState(
      kind: _TileStatusKind.idle,
      subtitle: isChronicle
          ? '编年 4.0 全自动'
          : (isHelperAct
                ? '助手任务 · 抽奖兑换'
                : '${activity.enabledStepCount} 个步骤 · 待执行'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final c = context.colors;

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final activities = ctrl.activities;
        final categories = _buildCategories(activities);
        if (!categories.contains(_selectedCategory)) {
          _selectedCategory = '全部';
        }
        final filtered = _selectedCategory == '全部'
            ? activities
            : activities.where((a) => a.category == _selectedCategory).toList();

        final enabledCount = activities.where((a) => a.enabled).length;
        final totalStepCount = activities
            .where((a) => a.enabled)
            .fold<int>(0, (acc, a) => acc + a.enabledStepCount);

        final auth = ctrl.auth;
        final loggedIn = auth?.loggedIn == true;
        final hasHelper = auth?.hasHelperAuth == true;
        final account = ctrl.currentAccount;
        final areaLabel = account.roleDescription.isNotEmpty
            ? account.roleDescription
            : (loggedIn ? '待选角色' : '未绑定角色');
        final rewardCount = ctrl.latestSummary?.rewards.length ?? 0;

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final isCompact = width < 600;
            final padH = isCompact ? 16.0 : 28.0;
            final crossAxisCount = width >= 1120 ? 4 : (width >= 660 ? 3 : 2);
            final tileHeight = isCompact ? 124.0 : 126.0;

            return Stack(
              children: [
                CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        padH,
                        isCompact ? 12 : 22,
                        padH,
                        0,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1180),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // 1. Top "我的账号 ▾" Header (Mi Home / Huawei AI Life style)
                                _HomeTopHeader(
                                  account: account,
                                  areaLabel: areaLabel,
                                  enabledCount: enabledCount,
                                  rewardCount: rewardCount,
                                  loggedIn: loggedIn,
                                  isCompact: isCompact,
                                  isRunning: ctrl.isRunning,
                                  hasReport:
                                      ctrl.latestSummary != null ||
                                      ctrl.logs.isNotEmpty,
                                  themeMode: ctrl.settings.themeMode,
                                  onTapAccount: () => showAccountSwitcher(
                                    context,
                                    ctrl,
                                    onManage: widget.onGoToAccount,
                                  ),
                                  onTapReport: _openReportSheet,
                                  onTapAdd: _openAddMenu,
                                  onToggleTheme: ctrl.toggleThemeMode,
                                ),
                                SizedBox(height: isCompact ? 16 : 22),

                                // 2. 快捷场景（仅 2 张宽敞大卡，绝无重复、绝不截断）
                                Row(
                                  children: [
                                    Text(
                                      '快捷场景',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: c.textSecondary,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      ctrl.isRunning
                                          ? '正在执行 ${ctrl.currentActivityName}'
                                          : (ctrl.runningAccountName == null
                                                ? ''
                                                : '${ctrl.runningAccountName} 正在领取'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: ctrl.isRunning
                                            ? c.accent
                                            : c.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _ScenarioCardsRow(
                                  controller: ctrl,
                                  isCompact: isCompact,
                                  enabledCount: enabledCount,
                                  totalStepCount: totalStepCount,
                                  loggedIn: loggedIn,
                                  hasHelper: hasHelper,
                                  onRunAll: ctrl.runAll,
                                  onStop: ctrl.stopRun,
                                  onDualLogin: _openDualLogin,
                                ),
                                SizedBox(height: isCompact ? 20 : 26),

                                // 3. Category Tabs (鸿蒙智家 / 米家柔和冰蓝胶囊筛选)
                                Row(
                                  children: [
                                    Expanded(
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          children: categories.map((cat) {
                                            final selected =
                                                cat == _selectedCategory;
                                            final label = cat == '全部'
                                                ? '全部活动'
                                                : cat;
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                right: 8,
                                              ),
                                              child: _CategoryFilterPill(
                                                label: selected
                                                    ? '$label (${filtered.length})'
                                                    : label,
                                                selected: selected,
                                                onTap: () => setState(
                                                  () => _selectedCategory = cat,
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ),
                                    ),
                                    if (!isCompact)
                                      Text(
                                        '点卡片看详情 · 点圆钮单跑',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: c.textMuted,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 4. Smart Activity Tile Grid
                    if (filtered.isEmpty)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(padH, 12, padH, 100),
                        sliver: SliverToBoxAdapter(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 460),
                              child: SoftCard(
                                padding: const EdgeInsets.all(28),
                                child: Column(
                                  children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        color: c.accentSoft,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Icon(
                                        Icons.inbox_outlined,
                                        color: c.accent,
                                        size: 26,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      '当前分类下暂无活动',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '可以使用内置采集器抓取新官网活动，或手动创建步骤',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: c.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton.icon(
                                      onPressed: widget.onGoToSniffer,
                                      icon: const Icon(
                                        Icons.add_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('去采集新活动'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          padH,
                          0,
                          padH,
                          ctrl.isRunning ? 92 : 28,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1180),
                              child: GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: filtered.length,
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: crossAxisCount,
                                      mainAxisSpacing: isCompact ? 11 : 14,
                                      crossAxisSpacing: isCompact ? 11 : 14,
                                      mainAxisExtent: tileHeight,
                                    ),
                                itemBuilder: (_, idx) {
                                  final activity = filtered[idx];
                                  final tileState = _resolveTileState(
                                    activity,
                                    ctrl,
                                  );
                                  return _ActivityTile(
                                    activity: activity,
                                    tileState: tileState,
                                    now: ctrl.currentTime,
                                    isCompact: isCompact,
                                    anyRunning:
                                        ctrl.runInProgress || ctrl.accountBusy,
                                    onTapCard: () =>
                                        _openActivityDetail(activity),
                                    onTapAction: () {
                                      if (!activity.enabled) {
                                        ctrl.toggleActivity(activity.id, true);
                                      } else if (!ctrl.runInProgress &&
                                          !ctrl.accountBusy) {
                                        ctrl.runSingle(activity.id);
                                      }
                                    },
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                // Floating live status pill ONLY while running
                if (ctrl.isRunning)
                  Positioned(
                    left: padH,
                    right: padH,
                    bottom: 16,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: _RunningFloatBar(
                          controller: ctrl,
                          onOpenReport: _openReportSheet,
                          onStop: ctrl.stopRun,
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

class _HomeTopHeader extends StatelessWidget {
  const _HomeTopHeader({
    required this.account,
    required this.areaLabel,
    required this.enabledCount,
    required this.rewardCount,
    required this.loggedIn,
    required this.isCompact,
    required this.isRunning,
    required this.hasReport,
    required this.themeMode,
    required this.onTapAccount,
    required this.onTapReport,
    required this.onTapAdd,
    required this.onToggleTheme,
  });

  final AccountProfile account;
  final String areaLabel;
  final int enabledCount;
  final int rewardCount;
  final bool loggedIn;
  final bool isCompact;
  final bool isRunning;
  final bool hasReport;
  final String themeMode;
  final VoidCallback onTapAccount;
  final VoidCallback onTapReport;
  final VoidCallback onTapAdd;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final modeIcon = switch (themeMode) {
      'dark' => Icons.dark_mode_rounded,
      'system' => Icons.brightness_auto_rounded,
      _ => Icons.light_mode_rounded,
    };

    return Row(
      children: [
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              InkWell(
                onTap: onTapAccount,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AccountAvatar(
                        account: account,
                        size: isCompact ? 30 : 34,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          account.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: isCompact ? 20 : 23,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 22,
                        color: c.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              if (!isCompact)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.border, width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: c.cardShadow,
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: loggedIn ? c.success : c.warn,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        rewardCount > 0
                            ? '$areaLabel · $enabledCount 项活动 · 已获 $rewardCount 份'
                            : '$areaLabel · 已启用 $enabledCount 项活动',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: c.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),

        // Today's Report Pill
        Material(
          color: c.surface,
          borderRadius: BorderRadius.circular(999),
          elevation: 0,
          child: InkWell(
            onTap: onTapReport,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 11 : 14,
                vertical: 9,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: c.border, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: c.cardShadow,
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        Icons.receipt_long_rounded,
                        size: 17,
                        color: isRunning ? c.accent : c.textPrimary,
                      ),
                      if (hasReport || isRunning)
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: isRunning ? c.accent : c.success,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (!isCompact) ...[
                    const SizedBox(width: 6),
                    Text(
                      '今日战报',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        if (isCompact) ...[
          const SizedBox(width: 8),
          _CircleIconPill(
            icon: modeIcon,
            tooltip: '切换深浅主题',
            onTap: onToggleTheme,
          ),
        ],

        const SizedBox(width: 8),
        _CircleIconPill(
          icon: Icons.add_rounded,
          tooltip: '添加或采集活动',
          onTap: onTapAdd,
        ),
      ],
    );
  }
}

class _CircleIconPill extends StatelessWidget {
  const _CircleIconPill({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          shape: BoxShape.circle,
          border: Border.all(color: c.border, width: 1),
          boxShadow: [
            BoxShadow(
              color: c.cardShadow,
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 38,
              height: 38,
              child: Icon(icon, size: 20, color: c.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

/// 当前账号的领奖和登录入口。
class _ScenarioCardsRow extends StatelessWidget {
  const _ScenarioCardsRow({
    required this.controller,
    required this.isCompact,
    required this.enabledCount,
    required this.totalStepCount,
    required this.loggedIn,
    required this.hasHelper,
    required this.onRunAll,
    required this.onStop,
    required this.onDualLogin,
  });

  final AppController controller;
  final bool isCompact;
  final int enabledCount;
  final int totalStepCount;
  final bool loggedIn;
  final bool hasHelper;
  final VoidCallback onRunAll;
  final VoidCallback onStop;
  final VoidCallback onDualLogin;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final running = controller.isRunning;
    final canRun =
        !controller.runInProgress &&
        !controller.accountBusy &&
        enabledCount > 0;
    final progress = controller.totalSteps > 0
        ? (controller.completedSteps / controller.totalSteps).clamp(0.0, 1.0)
        : null;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryCard = SoftCard(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0xFF2E74FF), Color(0xFF1A54D8)]
            : const [Color(0xFF3A88FF), Color(0xFF1668FF)],
      ),
      borderColor: Colors.white.withValues(alpha: isDark ? 0.10 : 0.22),
      shadows: [
        BoxShadow(
          color: c.accent.withValues(alpha: isDark ? 0.24 : 0.20),
          blurRadius: 20,
          offset: const Offset(0, 7),
        ),
      ],
      radius: 20,
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 16 : 20,
        vertical: isCompact ? 15 : 18,
      ),
      onTap: running ? onStop : (canRun ? onRunAll : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: running
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.3,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      running ? '领取执行中' : '领取当前账号',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      running
                          ? '${controller.completedSteps}/${controller.totalSteps} · ${controller.currentActivityName}'
                          : '${controller.currentAccount.roleName.isEmpty ? controller.currentAccount.displayName : controller.currentAccount.roleName} · $enabledCount 项活动',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: Colors.white.withValues(alpha: 0.88),
                        height: 1.35,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  running ? '停止' : (canRun ? '开始' : '待执行'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ),
          if (running) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                color: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.24),
              ),
            ),
          ],
        ],
      ),
    );

    final authSnap = controller.auth;
    final authReady = loggedIn && hasHelper;
    final anyExpired = authSnap?.hasAnyExpired == true;
    final webState = authSnap?.webState ?? ChannelAuthState.none;
    final helperState = authSnap?.helperState ?? ChannelAuthState.none;
    final authAccent = authReady ? c.success : (anyExpired ? c.danger : c.warn);
    final authSoft = authReady
        ? c.successSoft
        : (anyExpired ? c.dangerSoft : c.warnSoft);

    Color chanColor(ChannelAuthState st) => switch (st) {
      ChannelAuthState.valid => c.success,
      ChannelAuthState.expired => c.danger,
      ChannelAuthState.unknown => c.warn,
      ChannelAuthState.none => c.textMuted,
    };
    String chanLabel(String name, ChannelAuthState st) => switch (st) {
      ChannelAuthState.valid => '$name 在线',
      ChannelAuthState.expired => '$name 过期',
      ChannelAuthState.unknown => '$name 待检',
      ChannelAuthState.none => '$name 未登',
    };

    final authCard = SoftCard(
      radius: 20,
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 16 : 20,
        vertical: isCompact ? 14 : 18,
      ),
      onTap: onDualLogin,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: authSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Icon(
              authReady
                  ? Icons.verified_user_rounded
                  : (anyExpired
                        ? Icons.warning_amber_rounded
                        : Icons.qr_code_scanner_rounded),
              color: authAccent,
              size: 21,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'QQ 一码双登',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: c.textPrimary,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: chanColor(webState),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          chanLabel('官网/心悦', webState),
                          style: TextStyle(
                            fontSize: 13,
                            color: webState == ChannelAuthState.expired
                                ? c.danger
                                : c.textSecondary,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: chanColor(helperState),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          chanLabel('DNF助手', helperState),
                          style: TextStyle(
                            fontSize: 13,
                            color: helperState == ChannelAuthState.expired
                                ? c.danger
                                : c.textSecondary,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: anyExpired ? c.dangerSoft : c.accentSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              anyExpired ? '重登' : (authReady ? '切换' : '扫码'),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: anyExpired ? c.danger : c.accent,
              ),
            ),
          ),
        ],
      ),
    );

    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [primaryCard, const SizedBox(height: 10), authCard],
      );
    }

    return Row(
      children: [
        Expanded(flex: 12, child: primaryCard),
        const SizedBox(width: 14),
        Expanded(flex: 10, child: authCard),
      ],
    );
  }
}

enum _TileStatusKind { idle, running, done, claimed, warn, disabled }

class _TileRunState {
  const _TileRunState({required this.kind, required this.subtitle});
  final _TileStatusKind kind;
  final String subtitle;
}

IconData _channelIconFor(ActivityConfig a) {
  final isChronicle =
      a.steps.any((s) => s.kind == StepKind.chronicle) ||
      a.name.contains('编年');
  if (isChronicle) return Icons.auto_stories_rounded;
  if (a.steps.any((s) => s.kind == StepKind.helperAct) ||
      a.name.contains('鉴宝')) {
    return Icons.diamond_rounded;
  }
  if (a.category.contains('助手')) return Icons.auto_stories_rounded;
  if (a.category.contains('心悦') || a.name.contains('心悦')) {
    return Icons.workspace_premium_rounded;
  }
  if (a.category.contains('道聚城') || a.name.contains('道聚城')) {
    return Icons.shopping_bag_rounded;
  }
  if (a.name.contains('WeGame') || a.name.contains('嘉年华')) {
    return Icons.card_giftcard_rounded;
  }
  if (a.name.contains('井盖') || a.name.contains('挑战')) {
    return Icons.emoji_events_rounded;
  }
  return Icons.auto_awesome_rounded;
}

({String title, String? badge, bool isExpiring, bool isUrgent})
_resolveActivityDisplay(ActivityConfig activity, DateTime now) {
  final structured = formatActivityExpiryBadge(activity.expiresAt, now);
  if (structured != null) {
    return (
      title: stripExpiryTagFromTitle(activity.name),
      badge: structured.label,
      isExpiring: true,
      isUrgent: structured.isUrgent,
    );
  }
  final parsed = _splitActivityTitle(activity.name);
  return (
    title: parsed.title,
    badge: parsed.badge,
    isExpiring: parsed.isExpiring,
    isUrgent: false,
  );
}

({String title, String? badge, bool isExpiring}) _splitActivityTitle(
  String raw,
) {
  final m = RegExp(r'^(.*?)\s*[（(]([^（）()]+)[）)]\s*$').firstMatch(raw.trim());
  if (m == null) {
    return (title: raw.trim(), badge: null, isExpiring: false);
  }
  final cleanTitle = m.group(1)!.trim();
  final rawBadge = m.group(2)!.trim();
  if (cleanTitle.isEmpty || rawBadge.length > 10) {
    return (title: raw.trim(), badge: null, isExpiring: false);
  }
  final expiring =
      rawBadge.contains('止') || RegExp(r'\d+\.\d+').hasMatch(rawBadge);
  final displayBadge = rawBadge.replaceFirstMapped(
    RegExp(r'(\d+\.\d+)\s*止'),
    (g) => '${g.group(1)} 止',
  );
  return (title: cleanTitle, badge: displayBadge, isExpiring: expiring);
}

class _CategoryFilterPill extends StatefulWidget {
  const _CategoryFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CategoryFilterPill> createState() => _CategoryFilterPillState();
}

class _CategoryFilterPillState extends State<_CategoryFilterPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final selected = widget.selected;
    final bgColor = selected
        ? c.accentSoft
        : (_hovered ? c.surface : Colors.transparent);
    final borderColor = selected
        ? c.accent.withValues(alpha: 0.22)
        : (_hovered ? c.border : Colors.transparent);
    final textColor = selected
        ? c.accent
        : (_hovered ? c.textPrimary : c.textSecondary);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              color: textColor,
              height: 1.25,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

({Color bg, Color fg}) _softTechIconColors(
  ActivityConfig a,
  AppColors c,
  bool isDark,
) {
  final isChronicle =
      a.steps.any((s) => s.kind == StepKind.chronicle) ||
      a.category.contains('助手') ||
      a.name.contains('编年');
  if (isChronicle) {
    return (
      bg: isDark ? const Color(0x284F7CFF) : const Color(0xFFEDF2FF),
      fg: isDark ? const Color(0xFF7AA2FF) : const Color(0xFF2B62FF),
    );
  }
  if (a.category.contains('道聚城') || a.name.contains('道聚城')) {
    return (bg: c.successSoft, fg: c.success);
  }
  if (a.category.contains('心悦') || a.name.contains('心悦')) {
    return (
      bg: isDark ? const Color(0x28818CF8) : const Color(0xFFF1EFFF),
      fg: isDark ? const Color(0xFFA5B4FC) : const Color(0xFF5B5CE6),
    );
  }
  if (a.name.contains('井盖') || a.name.contains('挑战')) {
    return (bg: c.infoSoft, fg: c.info);
  }
  return (bg: c.accentSoft, fg: c.accent);
}

/// 鸿蒙智家 / 米家风格柔和磁贴卡片（冰蓝微光图标 + 独立胶囊截止标签）
class _ActivityTile extends StatefulWidget {
  const _ActivityTile({
    required this.activity,
    required this.tileState,
    required this.now,
    required this.isCompact,
    required this.anyRunning,
    required this.onTapCard,
    required this.onTapAction,
  });

  final ActivityConfig activity;
  final _TileRunState tileState;
  final DateTime now;
  final bool isCompact;
  final bool anyRunning;
  final VoidCallback onTapCard;
  final VoidCallback onTapAction;

  @override
  State<_ActivityTile> createState() => _ActivityTileState();
}

class _ActivityTileState extends State<_ActivityTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final activity = widget.activity;
    final tileState = widget.tileState;
    final isCompact = widget.isCompact;
    final iconData = _channelIconFor(activity);
    final disabled = !activity.enabled;
    final parsed = _resolveActivityDisplay(activity, widget.now);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconPalette = _softTechIconColors(activity, c, isDark);
    final iconBg = disabled ? c.surfaceElevated : iconPalette.bg;
    final iconFg = disabled ? c.textMuted : iconPalette.fg;
    final isChronicleBadge =
        parsed.badge != null &&
        (parsed.badge!.contains('任务') || parsed.badge!.contains('奖励'));

    final Color btnBg;
    final Color btnFg;
    final Widget btnChild;

    switch (tileState.kind) {
      case _TileStatusKind.running:
        btnBg = c.accentSoft;
        btnFg = c.accent;
        btnChild = SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(strokeWidth: 2, color: btnFg),
        );
      case _TileStatusKind.done:
        btnBg = c.accent;
        btnFg = Colors.white;
        btnChild = const Icon(
          Icons.check_rounded,
          size: 18,
          color: Colors.white,
        );
      case _TileStatusKind.claimed:
        btnBg = c.successSoft;
        btnFg = c.success;
        btnChild = Icon(Icons.done_all_rounded, size: 17, color: btnFg);
      case _TileStatusKind.warn:
        btnBg = c.warnSoft;
        btnFg = c.warn;
        btnChild = Icon(Icons.priority_high_rounded, size: 17, color: btnFg);
      case _TileStatusKind.disabled:
        btnBg = c.surfaceElevated;
        btnFg = c.textMuted;
        btnChild = Icon(
          Icons.power_settings_new_rounded,
          size: 17,
          color: btnFg,
        );
      case _TileStatusKind.idle:
        btnBg = _hovered ? c.accent : c.surfaceElevated;
        btnFg = _hovered ? Colors.white : c.textSecondary;
        btnChild = Icon(Icons.play_arrow_rounded, size: 19, color: btnFg);
    }

    final Color subColor = switch (tileState.kind) {
      _TileStatusKind.running => c.accent,
      _TileStatusKind.done => c.accent,
      _TileStatusKind.claimed => c.success,
      _TileStatusKind.warn => c.warn,
      _TileStatusKind.disabled => c.textMuted,
      _TileStatusKind.idle => c.textSecondary,
    };

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SoftCard(
        radius: 20,
        padding: EdgeInsets.zero,
        onTap: widget.onTapCard,
        child: Opacity(
          opacity: disabled ? 0.56 : 1.0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(isCompact ? 14 : 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: iconBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Icon(iconData, size: 19, color: iconFg),
                          ),
                          if (parsed.badge != null && !isCompact) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: parsed.isUrgent
                                    ? c.dangerSoft
                                    : (parsed.isExpiring
                                          ? c.warnSoft
                                          : (isChronicleBadge
                                                ? c.accentSoft
                                                : c.surfaceElevated)),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                parsed.badge!,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: parsed.isUrgent
                                      ? c.danger
                                      : (parsed.isExpiring
                                            ? c.warn
                                            : (isChronicleBadge
                                                  ? c.accent
                                                  : c.textSecondary)),
                                  height: 1.25,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: btnBg,
                              shape: BoxShape.circle,
                            ),
                            child: Material(
                              color: Colors.transparent,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: widget.anyRunning
                                    ? null
                                    : widget.onTapAction,
                                child: Center(child: btnChild),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            parsed.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: c.textPrimary,
                              height: 1.38,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: tileState.kind == _TileStatusKind.idle
                                      ? c.textMuted.withValues(alpha: 0.45)
                                      : subColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  (isCompact && parsed.badge != null)
                                      ? '${parsed.badge!} · ${tileState.subtitle}'
                                      : tileState.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w400,
                                    color: subColor,
                                    height: 1.35,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (tileState.kind == _TileStatusKind.running ||
                  tileState.kind == _TileStatusKind.done ||
                  tileState.kind == _TileStatusKind.claimed ||
                  tileState.kind == _TileStatusKind.warn)
                Container(height: 3, color: subColor.withValues(alpha: 0.72)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RunningFloatBar extends StatelessWidget {
  const _RunningFloatBar({
    required this.controller,
    required this.onOpenReport,
    required this.onStop,
  });

  final AppController controller;
  final VoidCallback onOpenReport;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(999),
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.16),
      child: InkWell(
        onTap: onOpenReport,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: c.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${controller.completedSteps}/${controller.totalSteps} · ${controller.currentActivityName.isEmpty ? '准备执行...' : controller.currentActivityName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              TextButton(
                onPressed: onOpenReport,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 32),
                ),
                child: const Text('看日志'),
              ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: onStop,
                style: FilledButton.styleFrom(
                  backgroundColor: c.dangerSoft,
                  foregroundColor: c.danger,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 32),
                ),
                child: const Text('停止'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 点击磁贴滑出的活动详情抽屉（步骤战报 + 开关 + 编辑/单跑/官网）
class _ActivityDetailSheet extends StatelessWidget {
  const _ActivityDetailSheet({
    required this.activity,
    required this.controller,
    required this.isSideDrawer,
    required this.onToggle,
    required this.onRunSingle,
    required this.onEdit,
    required this.onDelete,
    this.scrollController,
  });

  final ActivityConfig activity;
  final AppController controller;
  final bool isSideDrawer;
  final ValueChanged<bool> onToggle;
  final VoidCallback onRunSingle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final iconData = _channelIconFor(activity);
    final isFeatured = activity.steps.any(
      (s) => s.kind == StepKind.chronicle || s.kind == StepKind.helperAct,
    );
    final helperExchangeStep = activity.steps
        .where(
          (s) =>
              s.kind == StepKind.helperAct &&
              (s.helperAct?.exchangeCatalog.isNotEmpty ?? false),
        )
        .firstOrNull;
    final exchangeConfig = helperExchangeStep?.helperAct;
    final orderedExchange = exchangeConfig != null
        ? resolveOrderedExchangeCatalog(
            exchangeConfig.exchangeCatalog,
            controller.currentAccount.exchangePriorities[activity.id],
          )
        : const <ExchangePriorityItem>[];
    final stepResults = (controller.latestSummary?.results ?? const [])
        .where((r) => r.activityId == activity.id)
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: isSideDrawer
            ? const BorderRadius.horizontal(left: Radius.circular(24))
            : const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            if (!isSideDrawer)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isFeatured ? c.accentSoft : c.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      iconData,
                      color: isFeatured ? c.accent : c.textPrimary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activity.name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${activity.category} · ${activity.enabledStepCount}/${activity.steps.length} 个步骤',
                          style: TextStyle(fontSize: 12, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                children: [
                  if (activity.description.isNotEmpty) ...[
                    Text(
                      activity.description,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: activity.expiresAt != null
                          ? c.warnSoft
                          : c.canvas,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 16,
                          color: activity.expiresAt != null
                              ? c.warn
                              : c.textMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            formatActivityExpiryDescription(activity.expiresAt),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: activity.expiresAt != null
                                  ? c.warn
                                  : c.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Enable toggle row inside rounded box
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.canvas,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '参与「领取当前账号」',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.textPrimary,
                                ),
                              ),
                              Text(
                                activity.enabled ? '已加入自动领奖队列' : '已暂停自动执行',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: c.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(value: activity.enabled, onChanged: onToggle),
                      ],
                    ),
                  ),
                  if (exchangeConfig != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.canvas,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '兑换优先级（截断式）',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '必须兑满当前第一顺位（或售罄）才会兑换下一项',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: c.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              FilledButton.tonalIcon(
                                onPressed: () async {
                                  final saved =
                                      await ExchangePrioritySheet.show(
                                    context,
                                    activityName: activity.name,
                                    currencyName: exchangeConfig.currencyName,
                                    catalog: exchangeConfig.exchangeCatalog,
                                    truncateExchange:
                                        exchangeConfig.truncateExchange,
                                    initialPrefs: controller.currentAccount
                                        .exchangePriorities[activity.id],
                                  );
                                  if (saved == null) return;
                                  final res = await controller
                                      .saveExchangePriorities(
                                    activity.id,
                                    saved,
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(res.message)),
                                  );
                                },
                                icon: const Icon(
                                  Icons.low_priority_rounded,
                                  size: 16,
                                ),
                                label: const Text('调整'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Builder(
                            builder: (_) {
                              final enabledItems = orderedExchange
                                  .where((e) => e.enabled)
                                  .toList();
                              if (enabledItems.isEmpty) {
                                return Text(
                                  '已暂停自动兑换（仅积攒${exchangeConfig.currencyName}）',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.textMuted,
                                  ),
                                );
                              }
                              return Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (var i = 0;
                                      i < enabledItems.length && i < 4;
                                      i++)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: i == 0
                                            ? c.accentSoft
                                            : c.surface,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '${i + 1}. ${enabledItems[i].label}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: i == 0
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                          color: i == 0
                                              ? c.accent
                                              : c.textSecondary,
                                        ),
                                      ),
                                    ),
                                  if (enabledItems.length > 4)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.surface,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '共 ${enabledItems.length} 项',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: c.textMuted,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),

                  // Recent results or step list
                  Text(
                    stepResults.isNotEmpty ? '最近一次执行战报' : '包含的执行步骤',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (stepResults.isNotEmpty)
                    ...stepResults.map((r) {
                      final color = switch (r.outcome) {
                        StepOutcome.success => c.success,
                        StepOutcome.alreadyClaimed => c.textMuted,
                        StepOutcome.authExpired ||
                        StepOutcome.error => c.danger,
                        _ => c.warn,
                      };
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: c.canvas,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    r.stepName,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              r.message,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      );
                    })
                  else
                    ...activity.steps.map(
                      (s) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: c.canvas,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              s.enabled
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.pause_circle_outline_rounded,
                              size: 16,
                              color: s.enabled ? c.accent : c.textMuted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                s.name,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: s.enabled
                                      ? c.textPrimary
                                      : c.textMuted,
                                ),
                              ),
                            ),
                            Text(
                              s.kind.name.toUpperCase(),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: c.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Bottom Action Bar
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    onPressed:
                        controller.runInProgress || controller.accountBusy
                        ? null
                        : onRunSingle,
                    icon: const Icon(Icons.play_arrow_rounded, size: 19),
                    label: const Text('立即单独执行此活动'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onEdit,
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('编辑'),
                        ),
                      ),
                      if (activity.url.startsWith('http')) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => launchUrl(
                              Uri.parse(activity.url),
                              mode: LaunchMode.externalApplication,
                            ),
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 15,
                            ),
                            label: const Text('官网'),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        onPressed: onDelete,
                        tooltip: '删除活动',
                        style: IconButton.styleFrom(
                          foregroundColor: c.danger,
                          side: BorderSide(color: c.dangerSoft),
                        ),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 今日战报与实时日志抽屉
class _ReportSheetContent extends StatelessWidget {
  const _ReportSheetContent({
    required this.controller,
    required this.logFilter,
    required this.onFilterChanged,
    required this.isSideDrawer,
    required this.onRunAll,
    this.scrollController,
  });

  final AppController controller;
  final String logFilter;
  final ValueChanged<String> onFilterChanged;
  final bool isSideDrawer;
  final VoidCallback onRunAll;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final summary = controller.latestSummary;

    final filteredLogs = controller.logs.where((e) {
      if (logFilter == 'success') return e.level == RunLogLevel.success;
      if (logFilter == 'error') {
        return e.level == RunLogLevel.error || e.level == RunLogLevel.warn;
      }
      return true;
    }).toList();

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: isSideDrawer
            ? const BorderRadius.horizontal(left: Radius.circular(24))
            : const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            if (!isSideDrawer)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  Text(
                    '今日战报',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  if (controller.logs.isNotEmpty)
                    IconButton(
                      tooltip: '清空当前日志',
                      icon: Icon(
                        Icons.delete_sweep_outlined,
                        size: 20,
                        color: c.textSecondary,
                      ),
                      onPressed: controller.clearLogs,
                    ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // KPI Trio
            if (summary != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Row(
                  children: [
                    _KpiBox(
                      label: '领取成功',
                      value: '${summary.successCount}',
                      color: c.success,
                    ),
                    const SizedBox(width: 8),
                    _KpiBox(
                      label: '今日已领',
                      value: '${summary.alreadyClaimedCount}',
                      color: c.accent,
                    ),
                    const SizedBox(width: 8),
                    _KpiBox(
                      label: '异常/待检',
                      value: '${summary.errorCount}',
                      color: summary.errorCount > 0 ? c.danger : c.textMuted,
                    ),
                  ],
                ),
              ),

            // Rewards Strip
            if (summary != null && summary.rewards.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.successSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '本次收获（共 ${summary.rewards.length} 项）',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: c.success,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: summary.rewards
                            .take(12)
                            .map(
                              (r) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: c.surface,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  r,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
              ),

            // Filter pills
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  _MiniFilterPill(
                    label: '全部 (${controller.logs.length})',
                    active: logFilter == 'all',
                    onTap: () => onFilterChanged('all'),
                  ),
                  const SizedBox(width: 8),
                  _MiniFilterPill(
                    label: '成功',
                    active: logFilter == 'success',
                    onTap: () => onFilterChanged('success'),
                  ),
                  const SizedBox(width: 8),
                  _MiniFilterPill(
                    label: '异常',
                    active: logFilter == 'error',
                    onTap: () => onFilterChanged('error'),
                  ),
                ],
              ),
            ),

            // Log list or clean actionable empty state
            Expanded(
              child: filteredLogs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: c.canvas,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.receipt_long_outlined,
                                color: c.textMuted,
                                size: 24,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              controller.logs.isEmpty ? '本次尚未执行领奖' : '该筛选下暂无记录',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '执行一键领奖后，每步奖励与接口状态都会实时展示在这里',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.textMuted,
                              ),
                            ),
                            if (controller.logs.isEmpty) ...[
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed:
                                    controller.runInProgress ||
                                        controller.accountBusy
                                    ? null
                                    : onRunAll,
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: const Text('领取当前账号'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      itemCount: filteredLogs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final item =
                            filteredLogs[filteredLogs.length - 1 - idx];
                        final dotColor = switch (item.level) {
                          RunLogLevel.success => c.success,
                          RunLogLevel.warn => c.warn,
                          RunLogLevel.error => c.danger,
                          RunLogLevel.info => c.accent,
                        };
                        final time = item.timestamp.length >= 19
                            ? item.timestamp.substring(11, 19)
                            : item.timestamp;
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.canvas,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: dotColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      item.stepName?.isNotEmpty == true
                                          ? item.stepName!
                                          : (item.activityName ?? '系统状态'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    time,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: c.textMuted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.message,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiBox extends StatelessWidget {
  const _KpiBox({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: c.canvas,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11.5, color: c.textMuted)),
          ],
        ),
      ),
    );
  }
}

class _MiniFilterPill extends StatelessWidget {
  const _MiniFilterPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: active ? c.accentSoft : c.canvas,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? c.accent : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.canvas,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

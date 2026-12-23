import 'package:material_ui/material_ui.dart';

import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../account/account_page.dart';
import '../dashboard/dashboard_page.dart';
import '../sniffer/sniffer_page.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctrl = widget.controller;

    final pages = [
      DashboardPage(
        controller: ctrl,
        onGoToAccount: () => setState(() => _tabIndex = 2),
        onGoToSniffer: () => setState(() => _tabIndex = 1),
      ),
      if (_tabIndex == 1)
        ListenableBuilder(
          listenable: ctrl,
          builder: (_, _) => SnifferPage(key: ValueKey(ctrl.activeAccountId), controller: ctrl),
        )
      else
        const SizedBox.shrink(),
      ListenableBuilder(
        listenable: ctrl,
        builder: (_, _) => AccountPage(
          key: ValueKey(ctrl.activeAccountId),
          controller: ctrl,
          visible: _tabIndex == 2,
        ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 780;

        if (isDesktop) {
          return Scaffold(
            backgroundColor: c.canvas,
            body: Row(
              children: [
                _HarmonyRail(
                  controller: ctrl,
                  selectedIndex: _tabIndex,
                  onSelect: (idx) => setState(() => _tabIndex = idx),
                ),
                Expanded(
                  child: IndexedStack(
                    index: _tabIndex,
                    children: pages,
                  ),
                ),
              ],
            ),
          );
        }

        // Mobile / Android layout: clean SafeArea canvas + soft floating bottom bar
        return Scaffold(
          backgroundColor: c.canvas,
          body: SafeArea(
            bottom: false,
            child: IndexedStack(
              index: _tabIndex,
              children: pages,
            ),
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: SafeArea(
              top: false,
              child: NavigationBar(
                selectedIndex: _tabIndex,
                onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: '首页',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.add_circle_outline_rounded),
                    selectedIcon: Icon(Icons.add_circle_rounded),
                    label: '采集',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline_rounded),
                    selectedIcon: Icon(Icons.person_rounded),
                    label: '我的',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 华为智慧生活 / HarmonyOS 极简圆润窄导航栏（84px）
class _HarmonyRail extends StatelessWidget {
  const _HarmonyRail({
    required this.controller,
    required this.selectedIndex,
    required this.onSelect,
  });

  final AppController controller;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return Container(
      width: 84,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(right: BorderSide(color: c.border, width: 1)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 10),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final auth = controller.auth;
          final loggedIn = auth?.loggedIn == true;
          final nickname = auth?.account.nickname ?? '';
          final initial = nickname.isNotEmpty
              ? nickname.characters.first
              : (loggedIn ? 'Q' : '?');

          final modeIcon = switch (controller.settings.themeMode) {
            'dark' => Icons.dark_mode_rounded,
            'system' => Icons.brightness_auto_rounded,
            _ => Icons.light_mode_rounded,
          };
          final modeTip = switch (controller.settings.themeMode) {
            'dark' => '当前：护眼深色（点击切换）',
            'system' => '当前：跟随系统（点击切换）',
            _ => '当前：鸿蒙浅色（点击切换）',
          };

          return Column(
            children: [
              // App icon
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/icon.png',
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 22),

              _RailItem(
                icon: Icons.home_outlined,
                selectedIcon: Icons.home_rounded,
                label: '首页',
                selected: selectedIndex == 0,
                showDot: controller.isRunning,
                onTap: () => onSelect(0),
              ),
              const SizedBox(height: 8),
              _RailItem(
                icon: Icons.add_circle_outline_rounded,
                selectedIcon: Icons.add_circle_rounded,
                label: '采集',
                selected: selectedIndex == 1,
                showDot: controller.capturedRequests.isNotEmpty,
                onTap: () => onSelect(1),
              ),
              const SizedBox(height: 8),
              _RailItem(
                icon: Icons.person_outline_rounded,
                selectedIcon: Icons.person_rounded,
                label: '我的',
                selected: selectedIndex == 2,
                onTap: () => onSelect(2),
              ),

              const Spacer(),

              // Theme switcher pill
              Tooltip(
                message: modeTip,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.border, width: 1),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: controller.toggleThemeMode,
                      child: Center(
                        child: Icon(modeIcon, size: 18, color: c.textSecondary),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Account avatar button
              Tooltip(
                message: loggedIn
                    ? '${auth?.account.nickname ?? 'QQ'}（点击管理账号）'
                    : (auth?.hasAnyExpired == true
                        ? '登录态已过期（点击重新扫码）'
                        : '未登录 QQ（点击扫码）'),
                child: InkWell(
                  onTap: () => onSelect(2),
                  customBorder: const CircleBorder(),
                  child: Stack(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: loggedIn ? null : c.surfaceElevated,
                          gradient: loggedIn
                              ? LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color.lerp(c.accent, Colors.white, 0.22)!,
                                    c.accent,
                                  ],
                                )
                              : null,
                          shape: BoxShape.circle,
                          border: loggedIn
                              ? null
                              : Border.all(color: c.border, width: 1),
                          boxShadow: loggedIn
                              ? [
                                  BoxShadow(
                                    color: c.accent.withValues(alpha: 0.22),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ]
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          initial,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: loggedIn ? Colors.white : c.textMuted,
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: (loggedIn && auth?.hasHelperAuth == true)
                                ? c.success
                                : (auth?.hasAnyExpired == true
                                    ? c.danger
                                    : c.warn),
                            shape: BoxShape.circle,
                            border: Border.all(color: c.surface, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showDot = false,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: selected ? c.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: selected
            ? Border.all(color: c.accent.withValues(alpha: 0.16), width: 1)
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 62,
            height: 56,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      selected ? selectedIcon : icon,
                      size: 21,
                      color: selected ? c.accent : c.textSecondary,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: selected ? c.accent : c.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
                if (showDot)
                  Positioned(
                    top: 8,
                    right: 13,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

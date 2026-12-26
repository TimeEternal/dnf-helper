import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'ui/app_controller.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/shell/app_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DnfHelperApp());
}

class DnfHelperApp extends StatefulWidget {
  const DnfHelperApp({super.key});

  @override
  State<DnfHelperApp> createState() => _DnfHelperAppState();
}

class _DnfHelperAppState extends State<DnfHelperApp> {
  final AppController _controller = AppController();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_controller.onAppResumed()),
    );
    _controller.init();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'DNF 领奖助手',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _controller.themeMode,
          home: _controller.initialized
              ? AppShell(controller: _controller)
              : const _SplashView(),
        );
      },
    );
  }
}

class _SplashView extends StatelessWidget {
  const _SplashView();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset('assets/icon.png', width: 72, height: 72),
            ),
            const SizedBox(height: 16),
            Text(
              'DNF 领奖助手',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.4, color: c.gold),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

class WindowsStartupTile extends StatefulWidget {
  const WindowsStartupTile({super.key});

  @override
  State<WindowsStartupTile> createState() => _WindowsStartupTileState();
}

class _WindowsStartupTileState extends State<WindowsStartupTile> {
  static const _channel = MethodChannel('dnf_helper/windows_startup');
  late final AppLifecycleListener _lifecycle;
  bool _enabled = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() => _update('isEnabled');

  Future<void> _update(String method, [bool? enabled]) async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final value = await _channel.invokeMethod<bool>(method, enabled);
      if (value == null) throw StateError('Windows startup status unavailable');
      if (mounted) setState(() => _enabled = value);
    } catch (_) {
      if (mounted) {
        setState(() => _error = '无法更新 Windows 启动项，请重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: Icon(Icons.power_settings_new_rounded, color: c.accent),
      title: const Text('开机自动启动'),
      subtitle: Text(
        _error ?? '登录 Windows 后自动启动并驻留系统托盘',
        style: _error == null ? null : TextStyle(color: c.danger),
      ),
      value: _enabled,
      onChanged: _busy ? null : (value) => _update('setEnabled', value),
    );
  }
}

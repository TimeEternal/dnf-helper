import 'package:dnf_helper/ui/core/theme/app_theme.dart';
import 'package:dnf_helper/ui/features/account/windows_startup_tile.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Windows startup switch reports OS state and handles failures', (
    tester,
  ) async {
    const channel = MethodChannel('dnf_helper/windows_startup');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var enabled = false;
    var fail = false;
    final changes = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isEnabled') return enabled;
      if (call.method == 'setEnabled') {
        if (fail) throw PlatformException(code: 'startup_error');
        enabled = call.arguments as bool;
        changes.add(enabled);
        return enabled;
      }
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: WindowsStartupTile()),
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(changes, [true]);

    fail = true;
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(find.text('无法更新 Windows 启动项，请重试'), findsOneWidget);
    expect(changes, [true]);

    fail = false;
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(changes, [true, false]);
    expect(find.text('无法更新 Windows 启动项，请重试'), findsNothing);
  });
}

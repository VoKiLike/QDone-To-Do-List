import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/settings/presentation/pages/menu_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('qdone/launcher_icon');

Future<void> _open(WidgetTester tester, SharedPreferences prefs) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const CustomizationPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('Иконка приложения'),
    220,
    scrollable: find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sets the Android launcher alias and reads it on reopening', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final messages = <MethodCall>[];
    var launcher = 'original';
    final bridge = tester.binding.defaultBinaryMessenger;
    bridge.setMockMethodCallHandler(_channel, (call) async {
      messages.add(call);
      if (call.method == 'set') launcher = call.arguments as String;
      return launcher;
    });
    addTearDown(() => bridge.setMockMethodCallHandler(_channel, null));

    await _open(tester, prefs);
    final original = find.widgetWithText(ChoiceChip, 'Оригинал');
    final winter = find.widgetWithText(ChoiceChip, 'Зимняя');
    expect(tester.widget<ChoiceChip>(original).selected, isTrue);
    await tester.ensureVisible(winter);
    await tester.tap(winter);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(winter).selected, isTrue);
    expect(messages.last.method, 'set');
    expect(messages.last.arguments, 'winter');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _open(tester, prefs);
    expect(messages.last.method, 'get');
    expect(tester.widget<ChoiceChip>(winter).selected, isTrue);
    for (final (label, key) in [
      ('Чёрный куб', 'cube_black'),
      ('Белый куб', 'cube_white'),
    ]) {
      final chip = find.widgetWithText(ChoiceChip, label);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(messages.last.arguments, key);
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    }
  });

  testWidgets('keeps the previous selection if Android rejects the switch', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final bridge = tester.binding.defaultBinaryMessenger;
    bridge.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'set') {
        throw PlatformException(code: 'launcher_icon_change_failed');
      }
      return 'original';
    });
    addTearDown(() => bridge.setMockMethodCallHandler(_channel, null));
    await _open(tester, prefs);
    final inverse = find.widgetWithText(ChoiceChip, 'Инверсия');
    await tester.ensureVisible(inverse);
    await tester.tap(inverse);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(inverse).selected, isFalse);
    expect(
      find.text('Не удалось сменить иконку. Текущая иконка сохранена.'),
      findsOneWidget,
    );
  });
}

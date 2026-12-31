import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/settings/presentation/pages/menu_page.dart';
import 'package:qdone/features/settings/presentation/widgets/developer_details.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('qdone/about');
  late List<String> calls;
  var hasBrowser = true;

  setUp(() {
    calls = [];
    hasBrowser = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'version':
              return '9.1-preview.12 (42)';
            case 'openStudioWebsite':
            case 'openAppUpdates':
              expect(call.arguments, isNull); // Native host has a fixed target.
              return hasBrowser;
            default:
              fail('Unexpected ${call.method}');
          }
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'Menu → About uses the installed version and opens the site only on tap',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(theme: AppTheme.light(), home: const MenuPage()),
        ),
      );
      final about = find.text('О приложении');
      await tester.scrollUntilVisible(about, 120);
      await Scrollable.ensureVisible(tester.element(about), alignment: .5);
      await tester.pump();
      await tester.tap(about);
      // This route has an ambient ticker; do not wait indefinitely for no frames.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.text('Версия 9.1-preview.12 (42)'), findsOneWidget);
      expect(find.bySemanticsLabel('Разработчик: QBiX'), findsOneWidget);
      expect(calls, ['version']);
      final update = find.text('Проверить обновления на GitHub');
      await Scrollable.ensureVisible(tester.element(update), alignment: .5);
      await tester.pump();
      await tester.tap(update);
      await tester.pump();
      expect(calls, ['version', 'openAppUpdates']);
      final site = find.text('qbixteam.ru');
      await Scrollable.ensureVisible(tester.element(site), alignment: .5);
      await tester.pump();
      await tester.tap(site);
      await tester.pump();
      expect(calls, ['version', 'openAppUpdates', 'openStudioWebsite']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('update link has a selectable fallback without browser', (
    tester,
  ) async {
    hasBrowser = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: DeveloperDetails()),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, ['version']);
    await tester.tap(find.text('Проверить обновления на GitHub'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(
        SelectableText,
        'https://github.com/VoKiLike/QDone-To-Do-List/releases/latest',
      ),
      findsOneWidget,
    );
    expect(calls, ['version', 'openAppUpdates']);
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
  testWidgets(
    'without a browser the address stays selectable and no copy is implicit',
    (tester) async {
      hasBrowser = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.indigo(),
          home: const Scaffold(body: DeveloperDetails()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('qbixteam.ru'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(SelectableText, 'https://qbixteam.ru/'),
        findsOneWidget,
      );
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, ['version', 'openStudioWebsite']);
    },
  );
}

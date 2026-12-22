import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/widgets/neon_controls.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/features/calendar/presentation/pages/calendar_page.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru_RU'));

  testWidgets(
    'calendar actions change skin without changing the selected day',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final skin = ValueNotifier(InterfaceStyle.modern);
      addTearDown(skin.dispose);
      final base = AppTheme.light();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            tasksForRangeProvider.overrideWith((ref, range) => []),
          ],
          child: ValueListenableBuilder<InterfaceStyle>(
            valueListenable: skin,
            builder: (_, style, _) => MaterialApp(
              themeAnimationDuration: Duration.zero,
              theme: base.copyWith(
                extensions: [
                  ...base.extensions.values.where((e) => e is! QDoneAppearance),
                  QDoneAppearance(interfaceStyle: style),
                ],
              ),
              home: const CalendarPage(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.widgetWithText(QDoneActionKey, 'Сегодня'), findsOneWidget);
      expect(
        find.widgetWithText(QDoneActionKey, 'Запланировать задачу'),
        findsOneWidget,
      );
      await tester.tap(find.text('Сегодня'));
      await tester.pump(const Duration(milliseconds: 200));
      skin.value = InterfaceStyle.classic;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.widgetWithText(NeonActionButton, 'Сегодня'), findsOneWidget);
      expect(
        find.widgetWithText(NeonActionButton, 'Запланировать задачу'),
        findsOneWidget,
      );
      expect(find.byType(QDoneActionKey), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'action key holds a full hit target with large text and no motion',
    (tester) async {
      var count = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.indigo(),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                disableAnimations: true,
                textScaler: TextScaler.linear(2),
              ),
              child: Center(
                child: SizedBox(
                  width: 188,
                  child: QDoneActionKey(
                    label: 'Запланировать задачу',
                    icon: Icons.add_task_rounded,
                    primary: true,
                    onPressed: () => count++,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final key = find.byType(QDoneActionKey);
      final bounds = tester.getRect(key);
      expect(bounds.height, greaterThanOrEqualTo(52));
      final down = await tester.startGesture(bounds.center);
      await tester.pump();
      final scale = tester.widget<AnimatedScale>(
        find.descendant(of: key, matching: find.byType(AnimatedScale)),
      );
      expect(scale.scale, 1);
      expect(scale.duration, Duration.zero);
      expect(tester.getRect(key), bounds);
      expect(count, 0);
      await down.up();
      await tester.pump(const Duration(milliseconds: 250));
      expect(count, 1);
      expect(tester.takeException(), isNull);
    },
  );
}

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../support/painted_transition.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;

/// Only the native model prediction is stubbed; actual chat, card action,
/// controller and Drift database are exercised. Not an accuracy or device test.
class _KnownPrediction extends KeeperBridge {
  const _KnownPrediction(this.date);
  final String date;
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    if (text == "Вообще-то не совсем так") return {'intent': 'OTHER'};
    if (text == "Да") return {'intent': 'CONFIRM'};
    return {
      'intent': 'CREATE',
      'decision': 'CREATE',
      'spans': [
        for (final (label, value) in [
          ('TITLE', 'встреча'),
          ('DATE', date),
          ('TIME', '17:00'),
          ('CATEGORY', 'работа'),
          ('SUBTASK', 'подготовить план'),
          ('SUBTASK', 'распечатать схему'),
          if (text.contains('без напоминания')) ('REMINDER', 'без напоминания'),
        ])
          {
            'label': label,
            'text': value,
            'start': text.indexOf(value),
            'end': text.indexOf(value) + value.length,
          },
      ],
    };
  }
}

void main() {
  testWidgets(
    'chat to SQLite: unknown follow-up and typed confirmation do not write; explicit save of prior snapshot writes exactly once',
    (tester) async {
      tester.view.physicalSize = const Size(420, 930);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      await tester.runAsync(repo.initialize);
      final year = DateTime.now().year + 1;
      final date = '25.12.$year';
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
          keeperStatusProvider.overrideWith(
            (ref) async => KeeperAvailability.ready,
          ),
          localChatModelProvider.overrideWith(
            (ref) => KeeperLiteModel(_KnownPrediction(date)),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: LocalAssistantPage()),
          ),
        ),
      );
      await tester.pumpRouteFrames();
      final source =
          'Поставь задачу встреча, дата $date, время 17:00, место библиотека, категория работа, без напоминания, подзадача подготовить план, вторая подзадача распечатать схему';
      await tester.enterText(
        find.byKey(const ValueKey('assistant-note')),
        source,
      );
      await tester.pumpRouteFrames();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpRouteFrames();
      Future<void> say(String text) async {
        await tester.enterText(
          find.byKey(const ValueKey('assistant-note')),
          text,
        );
        await tester.pumpRouteFrames();
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pumpRouteFrames();
        expect(await repo.readAll(), isEmpty);
      }

      await say('Вообще-то не совсем так');
      final edit = find.byKey(const ValueKey('assistant-edit'));
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpRouteFrames();
      expect(find.byType(TaskFormSheet), findsOneWidget);
      expect(find.widgetWithText(TextField, 'встреча'), findsOneWidget);
      Navigator.of(tester.element(find.byType(TaskFormSheet))).pop();
      await tester.pumpRouteFrames();
      await say('Да');
      expect(find.text('Сохранить без поправки'), findsOneWidget);
      final save = find.byKey(const ValueKey('assistant-review'));
      expect(save, findsOneWidget);
      expect(await repo.readAll(), isEmpty);
      await tester.ensureVisible(save);
      await tester.pumpRouteFrames();
      await tester.tap(save);
      await tester.pumpRouteFrames();
      expect(find.byType(TaskFormSheet), findsNothing);
      final row = (await repo.readAll()).single;
      expect(row.title, 'встреча');
      expect(row.dueDate, DateTime(year, 12, 25));
      expect(row.dueTime, const TimeOfDay(hour: 17, minute: 0));
      expect(row.description, contains('библиотека'));
      expect(row.category.id, 'work');
      expect(row.subtasks.map((v) => v.title), [
        'подготовить план',
        'распечатать схему',
      ]);
      expect(row.reminders, isEmpty);
      expect(save, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

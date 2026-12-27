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
  Future<Map<Object?, Object?>> predict(String text, String context) async => {
    'intent': 'CREATE',
    'decision': 'CREATE',
    'spans': [
      for (final (label, value) in [
        ('TITLE', 'встреча'),
        ('DATE', date),
        ('TIME', '18:00'),
        ('CATEGORY', 'работа'),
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

void main() {
  testWidgets(
    'P1 chat -> preview -> two signals + fixed slots + typed attributes -> one SQLite row',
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
          'Поставь задачу встреча, дата $date, время 18:00, категория работа, повтор: ежедневно в 10:00 и 18:00, напомни за час и за 15 минут, приоритет высокий, расход энергии низкий';
      await tester.enterText(
        find.byKey(const ValueKey('assistant-note')),
        source,
      );
      await tester.pumpRouteFrames();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpRouteFrames();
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
      expect(row.dueTime, const TimeOfDay(hour: 18, minute: 0));
      expect(row.priority.name, 'high');
      expect(row.energyLevel.name, 'low');
      expect(row.category.id, 'work');
      expect(row.recurrenceRule.isEnabled, isTrue);
      expect(row.recurrenceRule.timesOfDay.map((v) => v.hour), [10, 18]);
      expect(
        row.reminders
            .map((r) => row.dueDateTime.difference(r.dateTime).inMinutes)
            .toSet(),
        {60, 15},
      );
      expect(find.byKey(const ValueKey('assistant-review')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

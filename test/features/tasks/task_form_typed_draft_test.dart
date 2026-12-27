import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_draft_validation.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';
import 'package:qdone/features/tasks/domain/services/task_mutation_service.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'subtask_storage_test.dart' show QuietScheduler;

void main() {
  test('shared recurrence and reminder validation rejects unsafe drafts', () {
    final due = DateTime(2030, 7, 15, 17);
    RecurrenceRule rule({List<int> days = const [], DateTime? end}) =>
        RecurrenceRule(
          type: RecurrenceType.weekly,
          isEnabled: true,
          selectedWeekdays: days,
          endDate: end,
        );
    expect(recurrenceDraftError(rule(days: [1, 3]), due), isNull);
    expect(recurrenceDraftError(rule(days: [3]), due), isNotNull);
    expect(recurrenceDraftError(rule(days: [3]), due, strict: false), isNull);
    expect(recurrenceDraftError(rule(days: [1, 1]), due), isNotNull);
    expect(recurrenceDraftError(rule(days: [1, 8]), due), isNotNull);
    expect(
      recurrenceDraftError(
        rule(end: due.subtract(const Duration(minutes: 1))),
        due,
      ),
      isNotNull,
    );
    expect(
      recurrenceDraftError(
        const RecurrenceRule(type: RecurrenceType.none, isEnabled: true),
        due,
      ),
      isNotNull,
    );
    expect(
      recurrenceDraftError(
        RecurrenceRule(
          type: RecurrenceType.weekly,
          isEnabled: true,
          startDate: DateTime(2030, 7, 22),
          selectedWeekdays: const [1],
        ),
        due,
      ),
      isNotNull,
    );
    expect(
      recurrenceDraftError(
        RecurrenceRule(
          type: RecurrenceType.custom,
          interval: 2,
          intervalUnit: RecurrenceIntervalUnit.weeks,
          startDate: DateTime(2030, 7, 8),
          selectedWeekdays: const [1],
          isEnabled: true,
        ),
        due,
      ),
      isNotNull,
    );
    expect(
      recurrenceDraftError(
        const RecurrenceRule(
          type: RecurrenceType.daily,
          timesOfDay: [TimeOfDay(hour: 19, minute: 0)],
          isEnabled: true,
        ),
        due,
      ),
      isNotNull,
    );
    expect(reminderDraftError([15, 60]), isNull);
    expect(reminderDraftError([]), isNull);
    expect(reminderDraftError([15, 15]), isNotNull);
    expect(reminderDraftError([-1]), isNotNull);
    expect(reminderDraftError([0, 15, 60]), isNotNull);
  });

  testWidgets(
    'typed schedule enters the real form and keeps exact SQLite slots and two reminders',
    (tester) async {
      tester.view.physicalSize = const Size(420, 930);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      final service = TaskMutationService(
        repository: repo,
        notificationScheduler: QuietScheduler(),
      );
      await tester.runAsync(repo.initialize);
      addTearDown(db.close);
      final start = DateTime(2030, 7, 1);
      final day = DateTime(2030, 7, 15);
      final end = DateTime(2030, 7, 31, 23, 59, 59);
      const slots = [
        TimeOfDay(hour: 8, minute: 30),
        TimeOfDay(hour: 19, minute: 0),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTitle: 'Полить цветы',
              initialDescription: 'На балконе',
              initialDate: day,
              initialTime: const TimeOfDay(hour: 8, minute: 30),
              initialPriority: TaskPriority.high,
              initialEnergy: EnergyLevel.low,
              initialRepeat: RecurrenceType.weekly,
              initialRecurrenceRule: RecurrenceRule(
                type: RecurrenceType.custom,
                intervalUnit: RecurrenceIntervalUnit.weeks,
                interval: 2,
                selectedWeekdays: const [1, 3],
                timesOfDay: slots,
                startDate: start,
                endDate: end,
                isEnabled: true,
              ),
              initialReminderOffsets: const [60, 15],
              initialSubtasks: const [
                TaskSubtask(id: 'a', title: 'Проверить почву'),
              ],
              onSubmit: (value) => service.addTask(
                title: value.title,
                description: value.description,
                dueDate: value.dueDate,
                dueTime: value.dueTime,
                priority: value.priority,
                category: value.category,
                energyLevel: value.energyLevel,
                recurrenceRule: value.recurrenceRule,
                reminderTimes: value.reminderTimes,
                subtasks: value.subtasks,
              ),
            ),
          ),
        ),
      );
      final monday = find.byKey(const ValueKey('repeat-week-1'));
      final friday = find.byKey(const ValueKey('repeat-week-5'));
      expect(tester.widget<FilterChip>(monday).selected, isTrue);
      await tester.ensureVisible(friday);
      await tester.tap(friday);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(friday).selected, isTrue);
      final picker = tester.widget<TaskFormMultipleTimesEditor>(
        find.byType(TaskFormMultipleTimesEditor),
      );
      expect(picker.times, slots);
      expect(
        tester
            .widget<TaskFormOffset>(
              find.byKey(const ValueKey('first-reminder')),
            )
            .minutes,
        60,
      );
      expect(
        tester
            .widget<TaskFormOffset>(
              find.byKey(const ValueKey('second-reminder')),
            )
            .minutes,
        15,
      );
      expect(await repo.readAll(), isEmpty);
      final create = find.text('Создать задачу');
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      final saved = (await repo.readAll()).single;
      expect(saved.title, 'Полить цветы');
      expect(saved.description, 'На балконе');
      expect(saved.priority, TaskPriority.high);
      expect(saved.energyLevel, EnergyLevel.low);
      expect(saved.subtasks.single.title, 'Проверить почву');
      expect(saved.recurrenceRule.intervalUnit, RecurrenceIntervalUnit.weeks);
      expect(saved.recurrenceRule.interval, 2);
      expect(saved.recurrenceRule.selectedWeekdays, [1, 3, 5]);
      expect(saved.recurrenceRule.startDate, start);
      expect(saved.recurrenceRule.endDate, end);
      expect(saved.recurrenceRule.timesOfDay, slots);
      expect(saved.dueTime, const TimeOfDay(hour: 8, minute: 30));
      expect(
        saved.reminders
            .map((r) => saved.dueDateTime.difference(r.dateTime).inMinutes)
            .toSet(),
        {60, 15},
      );
      final projected = const RecurrenceService().occurrencesForRange(
        task: saved,
        from: day,
        to: DateTime(2030, 7, 21),
      );
      expect(projected, [
        DateTime(2030, 7, 15, 8, 30),
        DateTime(2030, 7, 15, 19),
        DateTime(2030, 7, 17, 8, 30),
        DateTime(2030, 7, 17, 19),
        DateTime(2030, 7, 19, 8, 30),
        DateTime(2030, 7, 19, 19),
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'month-day filter and inclusive end date are editable; explicit reminder-off persists',
    (tester) async {
      TaskFormValue? saved;
      final day = DateTime(2030, 7, 15);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.indigo(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTitle: 'Проверка ежемесячных дел',
              initialDate: day,
              initialTime: const TimeOfDay(hour: 11, minute: 0),
              initialRecurrenceRule: RecurrenceRule(
                type: RecurrenceType.custom,
                intervalUnit: RecurrenceIntervalUnit.days,
                selectedMonthDays: const [15, 30],
                endDate: DateTime(2030, 8, 31, 23, 59, 59),
                isEnabled: true,
              ),
              initialReminderOffsets: const [],
              onSubmit: (value) async {
                saved = value;
              },
            ),
          ),
        ),
      );
      final add = find.byKey(const ValueKey('repeat-month-25'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      final remove = find.byTooltip('Убрать дату окончания повтора');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      final create = find.text('Создать задачу');
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(saved?.recurrenceRule.selectedMonthDays, [15, 25, 30]);
      expect(saved?.recurrenceRule.endDate, isNull);
      expect(saved?.reminderTimes, isEmpty);
    },
  );

  testWidgets(
    'uncorrected duplicate reminder times and invalid repeat days cannot submit',
    (tester) async {
      var count = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTitle: 'Проверка',
              initialDate: DateTime(2030, 7, 15),
              initialTime: const TimeOfDay(hour: 11, minute: 0),
              initialRecurrenceRule: const RecurrenceRule(
                type: RecurrenceType.weekly,
                selectedWeekdays: [3],
                isEnabled: true,
              ),
              initialReminderOffsets: const [15, 15],
              onSubmit: (_) async {
                count++;
              },
            ),
          ),
        ),
      );
      final create = find.text('Создать задачу');
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(
        find.text('Выберите разное время для двух напоминаний.'),
        findsOneWidget,
      );
      final remove = find.byTooltip('Убрать второе напоминание');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(
        find.text('Срок задачи не входит в выбранные дни повтора.'),
        findsOneWidget,
      );
      expect(count, 0);
    },
  );
}

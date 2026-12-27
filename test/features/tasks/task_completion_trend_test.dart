import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/services/task_completion_trend.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'SQLite aggregates only the actual marks for this parent and date window',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      final now = DateTime(2026, 12, 21, 17);
      final due = DateTime(2026, 11, 12, 8);

      Task task(String id) => Task(
        id: id,
        title: id,
        createdAt: due,
        dueDate: due,
        dueTime: const TimeOfDay(hour: 8, minute: 0),
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.daily,
          isEnabled: true,
        ),
        category: const TaskCategory(
          id: 'personal',
          name: 'Личное',
          colorValue: 0xff000000,
        ),
        // A legacy field is not a completion record.
        completedAt: DateTime(2026, 12, 20, 7),
      );
      await repo.upsert(task('own'));
      await repo.upsert(task('other'));

      Future<void> put(String id, int scheduled, int completion) async {
        await repo.putCompletion(
          TaskOccurrenceCompletion(
            id: '$id/$scheduled',
            key: (taskId: id, day: scheduled, minute: 480),
            completedAt: keyDate(completion, 600),
            completedDay: completion,
          ),
        );
      }

      await put('own', 20261210, 20261214); // Before the 7-day window.
      await put('own', 20261211, 20261215); // Scheduled earlier, marked within.
      await put('own', 20261212, 20261221);
      await put('own', 20261213, 20261221); // Two actual marks today.
      await put('own', 20261214, 20261222); // Future device date is excluded.
      await put('other', 20261211, 20261221);

      final day = await TaskCompletionTrend.load(
        repository: repo,
        taskId: 'own',
        cadence: CompletionCadence.day,
        now: now,
      );
      expect(day.periods.map((point) => point.count), [1, 0, 0, 0, 0, 0, 2]);
      expect(day.periods.last.end, DateTime.utc(2026, 12, 21));

      final week = await TaskCompletionTrend.load(
        repository: repo,
        taskId: 'own',
        cadence: CompletionCadence.week,
        now: now,
      );
      expect(week.periods.length, 6);
      expect(
        week.periods.map((p) => p.start.weekday),
        everyElement(DateTime.monday),
      );
      expect(week.periods.map((p) => p.count), [0, 0, 0, 0, 2, 2]);

      final month = await TaskCompletionTrend.load(
        repository: repo,
        taskId: 'own',
        cadence: CompletionCadence.month,
        now: DateTime(2027, 1, 5),
      );
      expect(month.periods.map((p) => p.count), [0, 0, 0, 0, 5, 0]);
      expect(month.periods[4].start, DateTime.utc(2026, 12, 1));
      expect(month.periods[4].end, DateTime.utc(2026, 12, 31));

      await repo.removeCompletion((taskId: 'own', day: 20261212, minute: 480));
      final afterUndo = await TaskCompletionTrend.load(
        repository: repo,
        taskId: 'own',
        cadence: CompletionCadence.day,
        now: now,
      );
      expect(afterUndo.total, 2);
      expect(afterUndo.periods.last.count, 1);
    },
  );

  test('chooses time units without assuming a completion target', () {
    for (final (type, unit, expected) in [
      (RecurrenceType.none, RecurrenceIntervalUnit.days, null),
      (
        RecurrenceType.daily,
        RecurrenceIntervalUnit.days,
        CompletionCadence.day,
      ),
      (
        RecurrenceType.weekly,
        RecurrenceIntervalUnit.days,
        CompletionCadence.week,
      ),
      (
        RecurrenceType.monthly,
        RecurrenceIntervalUnit.days,
        CompletionCadence.month,
      ),
      (
        RecurrenceType.yearly,
        RecurrenceIntervalUnit.days,
        CompletionCadence.year,
      ),
      (
        RecurrenceType.custom,
        RecurrenceIntervalUnit.hours,
        CompletionCadence.day,
      ),
      (
        RecurrenceType.custom,
        RecurrenceIntervalUnit.weeks,
        CompletionCadence.week,
      ),
      (
        RecurrenceType.custom,
        RecurrenceIntervalUnit.months,
        CompletionCadence.month,
      ),
    ]) {
      expect(
        CompletionCadence.forRule(
          RecurrenceRule(type: type, intervalUnit: unit, isEnabled: true),
        ),
        expected,
      );
    }
    expect(
      CompletionCadence.forRule(
        const RecurrenceRule(type: RecurrenceType.daily),
      ),
      isNull,
    );
  });
}

import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/calendar/presentation/controllers/calendar_mark_index.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/task_calendar_service.dart';
import 'package:qdone/features/tasks/presentation/utils/task_visual_tokens.dart';

void main() {
  test(
    'a reminder minute is not the deadline, even for an imported overdue state',
    () {
      // Includes ordinary days, US and European spring/autumn DST boundaries, leap day and New Year.
      for (final day in [
        DateTime(2026, 3, 8),
        DateTime(2026, 3, 29),
        DateTime(2026, 10, 25),
        DateTime(2026, 11, 1),
        DateTime(2028, 2, 29),
        DateTime(2026, 12, 31),
      ]) {
        final task = _row('id', day, 9).copyWith(status: TaskStatus.overdue);
        final cutoff = DateTime(day.year, day.month, day.day + 1);
        expect(task.overdueAt, cutoff);
        for (final now in [
          day,
          task.dueDateTime,
          task.dueDateTime.add(const Duration(seconds: 1)),
          cutoff.subtract(const Duration(microseconds: 1)),
          cutoff,
          cutoff.toUtc(),
        ]) {
          final status = now.isBefore(cutoff)
              ? TaskStatus.active
              : TaskStatus.overdue;
          expect(task.statusAt(now), status);
          expect(task.effectiveStatus(now).status, status);
          expect(TaskVisualTokens.statusOf(task, now), status);
        }
        for (final status in [TaskStatus.completed, TaskStatus.archived]) {
          final closed = task.copyWith(status: status);
          expect(closed.isOverdueAt(cutoff), isFalse);
          expect(closed.effectiveStatus(cutoff).status, status);
        }
        final archivedFlag = task.copyWith(isArchived: true);
        expect(
          archivedFlag.effectiveStatus(cutoff).status,
          TaskStatus.archived,
        );
        expect(archivedFlag.isOverdueAt(cutoff), isFalse);
      }
    },
  );

  test(
    'SQLite today, overdue and future remain disjoint at midnight; payload and alarms survive reopen',
    () async {
      final path = await Directory.systemTemp.createTemp('qdone-civil-day-');
      final file = File('${path.path}/tasks.sqlite');
      var db = QDoneDatabase(NativeDatabase(file));
      addTearDown(() async {
        await db.close();
        await path.delete(recursive: true);
      });
      final yesterday = DateTime(2026, 12, 30);
      final day = DateTime(2026, 12, 31);
      final tomorrow = DateTime(2027, 1, 1);
      final due = DateTime(2026, 12, 31, 9);
      final early = due.subtract(const Duration(minutes: 15));
      final task = _row('09', day, 9).copyWith(
        status: TaskStatus.overdue,
        reminders: [
          Reminder(id: 'first', taskId: '09', dateTime: early),
          Reminder(id: 'second', taskId: '09', dateTime: due),
        ],
      );
      await db.replaceTasks([
        _row('old', yesterday, 23),
        _row('00', day, 0),
        task,
        _row('23', day, 23, 59),
        _row('future', tomorrow, 0),
        _row(
          'done',
          yesterday,
          8,
        ).copyWith(status: TaskStatus.completed, completedAt: yesterday),
        _row('archive', yesterday, 10).copyWith(isArchived: true),
      ]);
      await db.close();
      db = QDoneDatabase(NativeDatabase(file));
      Future<void> check(
        DateTime now,
        List<String> old,
        List<String> current,
        List<String> future,
      ) async {
        final groups = {
          TaskSectionKind.overdue: old,
          TaskSectionKind.current: current,
          TaskSectionKind.future: future,
          TaskSectionKind.completed: ['done', 'archive'],
        };
        final counts = await db.counts(now);
        for (final group in groups.entries) {
          final ids = <String>[];
          TaskPageCursor? cursor;
          do {
            final page = await db.taskPage(
              section: group.key,
              now: now,
              cursor: cursor,
              limit: 1,
            );
            ids.addAll(page.tasks.map((t) => t.id));
            cursor = page.nextCursor;
          } while (cursor != null);
          expect(ids, group.value);
          expect(counts.forSection(group.key), ids.length);
        }
        expect(counts.total, 7);
        final summary = await db.dailySummary(now);
        expect(summary.overdue, old.length);
        expect(summary.remaining, current.length);
      }

      for (final now in [
        early,
        due,
        due.add(const Duration(seconds: 1)),
        tomorrow.subtract(const Duration(microseconds: 1)),
      ]) {
        await check(now, ['old'], ['00', '09', '23'], ['future']);
      }
      await check(tomorrow, ['old', '00', '09', '23'], ['future'], []);
      final stored = (await db.taskById('09'))!;
      expect(
        stored.status,
        TaskStatus.overdue,
        reason: 'Classification does not rewrite user data',
      );
      expect(stored.reminders.map((r) => r.dateTime), [early, due]);
      expect(
        (await db.notificationCandidates(
          from: early,
          to: due,
        )).map((t) => t.id),
        ['09'],
      );
      expect(
        await db.notificationCandidates(from: tomorrow, to: tomorrow),
        isEmpty,
      );
    },
  );

  test('SQL groups on 23/25-hour local dates stop at civil midnight', () async {
    final db = QDoneDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    for (final day in [DateTime(2026, 3, 29), DateTime(2026, 10, 25)]) {
      final nextDay = DateTime(day.year, day.month, day.day + 1);
      final lastInstant = nextDay.subtract(const Duration(microseconds: 1));
      await db.replaceTasks([
        _row('last', day, 23, 59),
        _row('next', nextDay, 0),
      ]);
      final before = await db.counts(lastInstant);
      final after = await db.counts(nextDay);
      expect([before.overdue, before.current, before.future], [0, 1, 1]);
      expect([after.overdue, after.current, after.future], [1, 1, 0]);
      expect((await db.dailySummary(lastInstant)).overdue, 0);
      expect((await db.dailySummary(nextDay)).overdue, 1);
      final page = await db.taskPage(
        section: TaskSectionKind.current,
        now: nextDay,
      );
      expect(page.tasks.map((t) => t.id), ['next']);
    }
  });

  test(
    'calendar dots and agenda agree for singles, past slots, completions and future projections',
    () {
      final day = DateTime(2026, 3, 29);
      final next = DateTime(2026, 3, 30);
      final yesterday = DateTime(2026, 3, 28);
      final repeat = _row('r', yesterday, 8).copyWith(
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.daily,
          isEnabled: true,
          timesOfDay: [
            TimeOfDay(hour: 8, minute: 0),
            TimeOfDay(hour: 10, minute: 0),
          ],
        ),
      );
      final done = repeat.copyWith(
        dueDate: day,
        status: TaskStatus.completed,
        isCompletedOccurrenceProjection: true,
      );
      final imported = _row('s', day, 7).copyWith(status: TaskStatus.overdue);
      final all = [repeat, done, imported];
      for (final now in [DateTime(2026, 3, 29, 18), next]) {
        final after = !now.isBefore(next);
        final marks = CalendarMarkIndex(all, now);
        final agenda = const TaskCalendarService().tasksForDay(
          all,
          day,
          now: now,
        );
        expect(agenda.map((t) => t.dueTime.hour), [7, 8, 10]);
        expect(agenda.map((t) => t.status), [
          after ? TaskStatus.overdue : TaskStatus.active,
          TaskStatus.completed,
          after ? TaskStatus.overdue : TaskStatus.active,
        ]);
        expect(
          marks.marks(day),
          after
              ? [CalendarMark.overdue, CalendarMark.completed]
              : [
                  CalendarMark.active,
                  CalendarMark.completed,
                  CalendarMark.recurring,
                ],
        );
        expect(marks.marks(yesterday), [CalendarMark.overdue]);
        expect(marks.marks(next), [CalendarMark.recurring]);
        expect(occurrenceKey(agenda[1]), occurrenceKey(done));
      }
    },
  );
}

Task _row(String id, DateTime day, int hour, [int minute = 0]) => Task(
  id: id,
  title: id,
  createdAt: day,
  dueDate: day,
  dueTime: TimeOfDay(hour: hour, minute: minute),
  category: const TaskCategory(id: 'p', name: 'Личное', colorValue: 0xff112233),
);

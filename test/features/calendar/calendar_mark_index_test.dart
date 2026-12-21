import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/calendar/presentation/controllers/calendar_mark_index.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';
import 'package:qdone/features/tasks/domain/services/task_calendar_service.dart';

class _Counter extends RecurrenceService {
  int yielded = 0;
  @override
  Iterable<DateTime> occurrencesInRange({
    required Task task,
    required DateTime from,
    required DateTime to,
  }) sync* {
    for (final d in super.occurrencesInRange(task: task, from: from, to: to)) {
      yielded++;
      yield d;
    }
  }
}

void main() {
  test(
    'six-week grid does not project a minute-by-minute agenda for every dot',
    () {
      final day = DateTime(2026, 1, 1);
      final dense = Task(
        id: 'minute',
        title: 'Тик',
        category: const TaskCategory(
          id: "personal",
          name: "Личное",
          colorValue: 0xff000000,
        ),
        createdAt: day,
        dueDate: day,
        dueTime: const TimeOfDay(hour: 0, minute: 0),
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.custom,
          intervalUnit: RecurrenceIntervalUnit.minutes,
          isEnabled: true,
        ),
      );
      final counter = _Counter();
      final index = CalendarMarkIndex(
        [dense],
        day.add(const Duration(hours: 12)),
        service: counter,
      );
      for (var i = 0; i < 42; i++) {
        final d = DateTime(day.year, day.month, day.day + i);
        expect(
          index.marks(d),
          i == 0
              ? [CalendarMark.overdue, CalendarMark.recurring]
              : [CalendarMark.recurring],
        );
        expect(identical(index.marks(d), index.marks(d)), isTrue);
      }
      expect(counter.yielded, 43);
      // V2 called tasksForDay to build each dot. Exercise that same path on
      // identical inputs; compare deterministic work, never host timings.
      final previous = _Counter();
      final old = TaskCalendarService(recurrenceService: previous);
      for (var i = 0; i < 42; i++) {
        old.tasksForDay([dense], DateTime(day.year, day.month, day.day + i));
      }
      expect(previous.yielded, 60480);
    },
  );
  test(
    'completed record suppresses a coincident recurring occurrence, not unrelated slots',
    () {
      final due = DateTime.now().add(const Duration(days: 2));
      final base = Task(
        id: 'daily',
        title: 'Урок',
        category: const TaskCategory(
          id: "personal",
          name: "Личное",
          colorValue: 0xff000000,
        ),
        createdAt: due,
        dueDate: due,
        dueTime: const TimeOfDay(hour: 9, minute: 0),
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.daily,
          isEnabled: true,
        ),
      );
      final history = base.copyWith(
        status: TaskStatus.completed,
        isCompletedOccurrenceProjection: true,
      );
      final tomorrow = DateTime(due.year, due.month, due.day + 1);
      final tasks = [base, history];
      final index = CalendarMarkIndex(tasks, DateTime.now());
      expect(index.marks(due), [CalendarMark.completed]);
      expect(index.marks(tomorrow), [CalendarMark.recurring]);
      expect(
        const TaskCalendarService().tasksForDay(tasks, due).single.isCompleted,
        isTrue,
      );
    },
  );
}

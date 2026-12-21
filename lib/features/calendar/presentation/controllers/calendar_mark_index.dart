import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

enum CalendarMark { overdue, active, completed, recurring }

/// Markers need presence, not a fully projected and sorted agenda per cell.
/// Non-recurring rows are indexed once. A recurrence stops after the first
/// uncompleted slot in each status interval, even on a minutely cadence.
class CalendarMarkIndex {
  CalendarMarkIndex(
    List<Task> tasks,
    this.now, {
    this.service = const RecurrenceService(),
  }) {
    for (final t in tasks) {
      if (t.isArchived || t.status == TaskStatus.archived) continue;
      if (!t.isCompleted &&
          t.recurrenceRule.isEnabled &&
          t.recurrenceRule.type != RecurrenceType.none) {
        _repeats.add(t);
      } else {
        (_singles[localDayKey(t.dueDate)] ??= []).add(t);
        if (t.isCompleted) _completed.add(occurrenceKey(t));
      }
    }
  }
  final RecurrenceService service;
  final DateTime now;
  final _singles = <int, List<Task>>{};
  final _completed = <TaskOccurrenceKey>{};
  final _repeats = <Task>[];
  final _cache = <int, List<CalendarMark>>{};
  List<CalendarMark> marks(DateTime day) =>
      _cache.putIfAbsent(localDayKey(day), () => _compute(day));
  List<CalendarMark> _compute(DateTime day) {
    final key = localDayKey(day);
    final found = <CalendarMark>{};
    for (final t in _singles[key] ?? const <Task>[]) {
      if (!t.isCompleted && _completed.contains(occurrenceKey(t))) continue;
      found.add(switch (t.status) {
        TaskStatus.completed => CalendarMark.completed,
        TaskStatus.overdue => CalendarMark.overdue,
        _ =>
          t.recurrenceRule.isEnabled
              ? CalendarMark.recurring
              : CalendarMark.active,
      });
    }
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(
      day.year,
      day.month,
      day.day + 1,
    ).subtract(const Duration(microseconds: 1));
    bool has(Task t, DateTime a, DateTime b) {
      if (a.isAfter(b)) return false;
      for (final d in service.occurrencesInRange(task: t, from: a, to: b)) {
        if (!_completed.contains((
          taskId: t.id,
          day: key,
          minute: d.hour * 60 + d.minute,
        ))) {
          return true;
        }
      }
      return false;
    }

    final cutoff = now.subtract(const Duration(microseconds: 1));
    for (final t in _repeats) {
      if (!found.contains(CalendarMark.overdue) &&
          has(t, start, cutoff.isBefore(end) ? cutoff : end)) {
        found.add(CalendarMark.overdue);
      }
      if (!found.contains(CalendarMark.recurring) &&
          has(t, now.isAfter(start) ? now : start, end)) {
        found.add(CalendarMark.recurring);
      }
      if (found.contains(CalendarMark.overdue) &&
          found.contains(CalendarMark.recurring)) {
        break;
      }
    }
    return List.unmodifiable(CalendarMark.values.where(found.contains));
  }
}

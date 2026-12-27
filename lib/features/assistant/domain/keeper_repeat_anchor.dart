import 'package:flutter/material.dart' show TimeOfDay;
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

/// Project only a uniquely specified *calendar* rule to its first future slot.
/// The real scheduler is the oracle; no "now" origin for elapsed/stride rules.
/// Ephemeral projection: this helper has no repository or notification client.
DateTime? keeperFirstSlot(
  RecurrenceRule r,
  DateTime now, {
  TimeOfDay? knownTime,
}) {
  if (!r.isEnabled ||
      r.intervalUnit.isElapsed ||
      (r.interval != 1 && r.startDate == null)) {
    return null;
  }
  final slots = r.timesOfDay.isEmpty
      ? [if (knownTime != null) knownTime]
      : r.timesOfDay;
  if (slots.isEmpty || r.type == RecurrenceType.none) return null;
  if (r.startDate == null &&
      (r.type == RecurrenceType.yearly ||
          ((r.type == RecurrenceType.monthly ||
                  r.intervalUnit == RecurrenceIntervalUnit.months) &&
              r.selectedMonthDays.isEmpty) ||
          ((r.type == RecurrenceType.weekly ||
                  r.intervalUnit == RecurrenceIntervalUnit.weeks) &&
              r.selectedWeekdays.isEmpty))) {
    return null;
  }
  final local = now.toLocal();
  final start = r.startDate ?? DateTime(local.year, local.month, local.day);
  final task = Task(
    id: 'draft-preview',
    title: '',
    createdAt: local,
    category: const TaskCategory(id: '', name: '', colorValue: 0),
    dueDate: start,
    dueTime: slots.first,
    recurrenceRule: r,
  );
  final end = DateTime(
    start.year > local.year ? start.year + 5 : local.year + 5,
    12,
    31,
    23,
    59,
  );
  final occurrences = const RecurrenceService().occurrencesInRange(
    task: task,
    from: local.add(const Duration(microseconds: 1)),
    to: end,
  );
  for (final at in occurrences) {
    // RecurrenceService normalizes a DST gap. Do not silently substitute
    // such a wall-clock time in a proposed card.
    if (slots.any((t) => t.hour == at.hour && t.minute == at.minute)) return at;
  }
  return null;
}

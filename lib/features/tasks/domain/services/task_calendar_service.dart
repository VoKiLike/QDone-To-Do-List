import 'package:flutter/material.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

class TaskCalendarService {
  const TaskCalendarService({
    this.recurrenceService = const RecurrenceService(),
  });

  final RecurrenceService recurrenceService;

  List<Task> tasksForDay(List<Task> tasks, DateTime day, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day, 23, 59, 59);
    final result = <Task>[];

    for (final task in tasks) {
      if (task.isArchived || task.status == TaskStatus.archived) {
        continue;
      }
      if (task.recurrenceRule.isEnabled &&
          task.recurrenceRule.type != RecurrenceType.none &&
          !task.isCompleted) {
        // Calendar cards display wall time, so don't display the repeated clock
        // hour twice when the device leaves daylight-saving time.
        final visibleMinutes = <int>{};
        final occurrences = recurrenceService
            .occurrencesInRange(task: task, from: start, to: end)
            .where((date) => visibleMinutes.add(date.hour * 60 + date.minute));
        result.addAll(
          occurrences.map(
            (occurrence) => task
                .copyWith(
                  dueDate: DateTime(
                    occurrence.year,
                    occurrence.month,
                    occurrence.day,
                  ),
                  dueTime: TimeOfDay(
                    hour: occurrence.hour,
                    minute: occurrence.minute,
                  ),
                )
                .effectiveStatus(reference),
          ),
        );
        continue;
      }

      if (_isSameDay(task.dueDate, day)) {
        result.add(task.effectiveStatus(reference));
      }
    }

    final unique = <TaskOccurrenceKey, Task>{};
    for (final task in result) {
      final key = occurrenceKey(task);
      if (!unique.containsKey(key) || task.isCompleted) unique[key] = task;
    }
    return unique.values.toList()
      ..sort((a, b) => a.dueDateTime.compareTo(b.dueDateTime));
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

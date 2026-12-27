import 'package:flutter/material.dart' show TimeOfDay;
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

/// Validation shared by the explicit task editor and the KEEPER review path.
/// Does not mutate user state, resolve a model proposal, or schedule alarms.
String? recurrenceDraftError(
  RecurrenceRule rule,
  DateTime due, {
  bool strict = true,
}) {
  if (strict && (rule.isEnabled == (rule.type == RecurrenceType.none))) {
    return 'Уточните, включён ли повтор задачи.';
  }
  if (!rule.isEnabled || rule.type == RecurrenceType.none) return null;
  if (rule.interval < 1 || rule.interval > 999) {
    return 'Укажите интервал повтора от 1 до 999.';
  }
  if (rule.selectedWeekdays.any((day) => day < 1 || day > 7) ||
      rule.selectedMonthDays.any((day) => day < 1 || day > 31) ||
      rule.selectedWeekdays.toSet().length != rule.selectedWeekdays.length ||
      rule.selectedMonthDays.toSet().length != rule.selectedMonthDays.length) {
    return 'Проверьте выбранные дни повтора.';
  }
  if (rule.timesOfDay.toSet().length != rule.timesOfDay.length ||
      rule.timesOfDay.any(
        (time) =>
            time.hour < 0 ||
            time.hour > 23 ||
            time.minute < 0 ||
            time.minute > 59,
      )) {
    return 'Проверьте время повтора: значения должны быть различными.';
  }
  if (rule.type == RecurrenceType.custom &&
      rule.intervalUnit.isElapsed &&
      rule.timesOfDay.isNotEmpty) {
    return 'Для минутного или часового повтора задайте время начала, а не список часов.';
  }
  if (strict &&
      ((rule.selectedWeekdays.isNotEmpty &&
              !rule.selectedWeekdays.contains(due.weekday)) ||
          (rule.selectedMonthDays.isNotEmpty &&
              !rule.selectedMonthDays.contains(due.day)))) {
    return 'Срок задачи не входит в выбранные дни повтора.';
  }
  final start = rule.startDate;
  final end = rule.endDate;
  if (end != null &&
      (end.isBefore(due) || (start != null && end.isBefore(start)))) {
    return 'Дата окончания повтора не может быть раньше срока или начала.';
  }
  if (strict) {
    // RecurrenceService uses local civil dates for its calendar anchor.
    // Time-precision and the expected first occurrence must agree with the
    // actual task due instant (including explicit cadence/selected clocks).
    if (start != null && due.isBefore(start)) {
      return 'Срок задачи не может быть раньше начала повтора.';
    }
    final draft = Task(
      id: 'validation-only',
      title: '',
      createdAt: due,
      category: const TaskCategory(id: '', name: '', colorValue: 0),
      dueDate: DateTime(due.year, due.month, due.day),
      dueTime: TimeOfDay.fromDateTime(due),
      recurrenceRule: rule,
    );
    if (!const RecurrenceService()
        .occurrencesInRange(task: draft, from: due, to: due)
        .contains(due)) {
      return 'Срок задачи не совпадает с расписанием повтора.';
    }
  }
  return null;
}

/// Null is represented by the caller's defaults; [] explicitly disables.
String? reminderDraftError(List<int> offsets) {
  if (offsets.length > 2 || offsets.any((n) => n < 0 || n > 525600)) {
    return 'Укажите не более двух допустимых интервалов напоминания.';
  }
  if (offsets.toSet().length != offsets.length) {
    return 'Выберите разное время для двух напоминаний.';
  }
  return null;
}

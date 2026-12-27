import 'package:flutter/material.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_draft_validation.dart';
import '../domain/keeper_reminder_spec.dart';
import '../domain/keeper_repeat_spec.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_attention.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';

/// Typed snapshot only. The model cannot change tasks or read the clock here.
class KeeperReview {
  KeeperReview.fromFields(
    KeeperFields fields, {
    DateTime? storedDue,
    this.historical = false,
  }) : needsTitle = fields.needsTitle,
       date = historical && storedDue != null
           ? DateTime(storedDue.year, storedDue.month, storedDue.day)
           : fields.resolvedDate,
       time = historical && storedDue != null
           ? TimeOfDay.fromDateTime(storedDue)
           : fields.resolvedTime,
       energy = fields.energy,
       priority = _priority(_clean(fields.values['PRIORITY'])),
       category = _category(fields.values['CATEGORY']),
       repeatRule = fields.repeatRule,
       repeat =
           fields.repeatRule?.type ?? _repeat(_clean(fields.values['REPEAT'])),
       reminderSpec = fields.reminderSpec,
       minutes = fields.reminderSpec == null
           ? KeeperReminderSpec.legacyMinutes(fields.values['REMINDER'])
           : fields.reminderSpec!.offsets.firstOrNull ?? -1 {
    void need(TaskFormField field, String tag) =>
        remaining[field] = fields.values[tag] ?? '';
    if (historical) return;
    for (final entry in fields.pending.entries) {
      final key = entry.key == 'REMINDER'
          ? TaskFormField.reminder
          : TaskFormField.repeat;
      remaining[key] = entry.value;
    }
    if (date == null) need(TaskFormField.date, 'DATE');
    if (time == null || (date != null && !validLocalClock(date!, time!))) {
      need(TaskFormField.time, 'TIME');
    }
    if (fields.values.containsKey('PRIORITY') && priority == null) {
      need(TaskFormField.priority, 'PRIORITY');
    }
    if (fields.values.containsKey('REPEAT') && repeat == null) {
      need(TaskFormField.repeat, 'REPEAT');
    }
    if (repeatRule != null && due != null) {
      final issue = recurrenceDraftError(repeatRule!, due!);
      if (issue != null) remaining[TaskFormField.repeat] = issue;
    }
    if (fields.values.containsKey('REMINDER') && minutes == null) {
      need(TaskFormField.reminder, 'REMINDER');
    }
  }
  factory KeeperReview.forSuggestion(
    TaskSuggestion suggestion, {
    bool historical = false,
  }) => KeeperReview.fromFields(
    suggestion.keeper!,
    storedDue: historical ? suggestion.localDue : null,
    historical: historical,
  );
  final bool historical, needsTitle;
  final DateTime? date;
  final TimeOfDay? time;
  final TaskPriority? priority;
  final EnergyLevel? energy;
  final TaskCategory? category;
  final RecurrenceType? repeat;
  final int? minutes;
  final RecurrenceRule? repeatRule;
  final KeeperReminderSpec? reminderSpec;
  String get repeatText => repeatRule == null
      ? (repeat ?? RecurrenceType.none).label
      : KeeperRepeatSpec.describe(repeatRule!);
  RecurrenceRule get effectiveRule {
    final t = repeat ?? RecurrenceType.none;
    final r =
        repeatRule ??
        RecurrenceRule(type: t, isEnabled: t != RecurrenceType.none);
    if (!r.isEnabled) return const RecurrenceRule();
    final t0 = time;
    return r.copyWith(
      startDate: r.startDate ?? date,
      timesOfDay:
          r.timesOfDay.isEmpty && !r.intervalUnit.isElapsed && t0 != null
          ? [t0]
          : r.timesOfDay,
    );
  }

  KeeperReminderSpec reminders(int fallback) {
    final lead = minutes ?? fallback;
    return reminderSpec ?? KeeperReminderSpec(lead < 0 ? [] : [lead]);
  }

  List<int> displayedOffsets(int fallback, DateTime now) {
    final r = reminders(fallback);
    final at = due;
    if (historical || at == null) return r.offsets;
    return [
      for (final t in r.times(
        due: at,
        now: now,
        recurring: (repeat ?? RecurrenceType.none) != RecurrenceType.none,
      ))
        at.difference(t).inMinutes,
    ];
  }

  final remaining = <TaskFormField, String>{};
  DateTime? get due =>
      date == null || time == null || !validLocalClock(date!, time!)
      ? null
      : DateTime(date!.year, date!.month, date!.day, time!.hour, time!.minute);
  bool canQuickSave(DateTime now) =>
      !historical &&
      !needsTitle &&
      remaining.isEmpty &&
      due != null &&
      due!.isAfter(now);

  /// Mirrors the one-shot scheduler: when the requested lead time has passed,
  /// the ordinary editor saves a reminder at the deadline, not in the past.
  int displayedReminder(int defaultMinutes, DateTime now) {
    final lead = minutes ?? defaultMinutes;
    final at = due;
    if (historical) return lead;
    if (lead < 0 ||
        at == null ||
        (repeat ?? RecurrenceType.none) != RecurrenceType.none) {
      return lead;
    }
    if (!at.isAfter(now)) return -1;
    return at.subtract(Duration(minutes: lead)).isBefore(now) ? 0 : lead;
  }

  static bool validLocalClock(DateTime date, TimeOfDay time) {
    final at = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    return at.year == date.year &&
        at.month == date.month &&
        at.day == date.day &&
        at.hour == time.hour &&
        at.minute == time.minute;
  }

  static String _clean(String? s) =>
      (s ?? '').toLowerCase().replaceAll('ё', 'е').trim();
  static TaskCategory? _category(String? raw) {
    if (raw == null) return null;
    final value = raw.trim();
    final known = switch (_clean(value)) {
      'работа' ||
      'рабочая' ||
      'рабочее' ||
      'рабочий' => TaskFormCategories.work,
      'учеба' || 'учебная' || 'учебное' => TaskFormCategories.study,
      'личное' || 'личная' || 'личный' => TaskFormCategories.personal,
      _ => null,
    };
    if (known != null) return known;
    final slug = _clean(value)
        .replaceAll(RegExp(r'[^a-zа-я0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return TaskCategory(
      id: 'custom-${slug.isEmpty ? value.hashCode.abs() : slug}',
      name: value,
      colorValue: 0xFF2DD4BF,
    );
  }

  static TaskPriority? _priority(String s) => switch (s) {
    'низкий' || 'низкая' || 'низкое' => TaskPriority.low,
    'средний' || 'средняя' || 'среднее' => TaskPriority.medium,
    'высокий' || 'высокая' || 'высокое' => TaskPriority.high,
    _ => null,
  };
  static RecurrenceType? _repeat(String s) => switch (s) {
    'без повтора' || 'без повторов' || 'один раз' => RecurrenceType.none,
    'ежедневно' || 'каждый день' => RecurrenceType.daily,
    'еженедельно' || 'каждую неделю' || 'раз в неделю' => RecurrenceType.weekly,
    'ежемесячно' || 'каждый месяц' || 'раз в месяц' => RecurrenceType.monthly,
    'ежегодно' || 'каждый год' || 'раз в год' => RecurrenceType.yearly,
    _ => null,
  };
}

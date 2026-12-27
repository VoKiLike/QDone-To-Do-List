import 'package:flutter/material.dart';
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
       repeat = _repeat(_clean(fields.values['REPEAT'])),
       minutes = _minutes(_clean(fields.values['REMINDER'])) {
    void need(TaskFormField field, String tag) =>
        remaining[field] = fields.values[tag] ?? '';
    if (historical) return;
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
  static int? _minutes(String s) {
    if (s == 'не напоминать' || s == 'без напоминания') return -1;
    if (s == 'в срок' || s == 'в момент задачи') return 0;
    final m = RegExp(
      r'^(?:за\s+)?(\d{1,6})\s*(мин(?:ут(?:у|ы)?)?|ч(?:ас(?:а|ов)?)?|д(?:ень|ня|ней))\.?$',
    ).firstMatch(s);
    if (m == null) return null;
    final n = int.parse(m[1]!);
    final u = m[2]!;
    final result =
        n *
        (u.startsWith('ч')
            ? 60
            : u.startsWith('д')
            ? 1440
            : 1);
    return result <= 525600 ? result : null;
  }
}

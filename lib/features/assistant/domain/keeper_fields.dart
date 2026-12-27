import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'keeper_reminder_spec.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:uuid/uuid.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

/// Unresolved model spans are input for review, not task parameters or a calendar.
class KeeperFields {
  KeeperFields({
    required this.source,
    required Map<String, String> values,
    String? id,
    this.revision = 1,
    this.locked = false,
    this.unappliedEdit = false,
    this.needsTitle = false,
    this.dateKey,
    this.timeKey,
    this.descriptionText,
    this.locationText,
    this.energy,
    this.repeatRule,
    this.reminderSpec,
    this.clarifyField,
    Map<String, String> pending = const {},
  }) : pending = Map.unmodifiable(pending),
       id = id ?? const Uuid().v4(),
       values = Map.unmodifiable(values) {
    if (source.isEmpty ||
        source.length > 2000 ||
        (clarifyField != null &&
            !{'DATE', 'TIME', 'REMINDER', 'REPEAT'}.contains(clarifyField)) ||
        pending.length > 2 ||
        pending.entries.any(
          (e) =>
              !const {'REPEAT', 'REMINDER'}.contains(e.key) ||
              e.value.trim().isEmpty ||
              e.value.length > 500,
        ) ||
        values.keys.any((key) => !labels.containsKey(key)) ||
        values.values.any((v) => v.isEmpty || v.length > 2000) ||
        (descriptionText?.length ?? 0) > 2000 ||
        (locationText?.length ?? 0) > 2000) {
      throw const FormatException('Некорректная карточка Кипера.');
    }
  }
  final String id;
  final int revision;
  final bool locked, needsTitle;

  /// The latest attempted edit was not applied; all fields on this snapshot
  /// are the previous proposal. Only an explicit tap may save these values.
  final bool unappliedEdit;
  bool get paused => locked && !unappliedEdit;
  final String source;
  final String? dateKey, timeKey;
  // Application-local note provenance, not model labels; absent in legacy drafts.
  final String? descriptionText, locationText;
  // App-side attribute; not a new token label in the installed KEEPER pack.
  final EnergyLevel? energy;
  // Optional application schema, independent of the installed inference pack.
  // Null = field not specified; disabled rule / [] = user explicitly chose off.
  final RecurrenceRule? repeatRule;
  final KeeperReminderSpec? reminderSpec;
  // A rejected edit may leave an older known value. Only a response to this
  // explicit question may replace it without repeating a field label.
  final String? clarifyField;
  // Unlike an unapplied edit to a valid receipt, these explicit instructions
  // on a NEW task have never been resolved. Never quick-save by dropping them.
  final Map<String, String> pending;
  DateTime? get resolvedDate {
    final s = dateKey;
    if (s == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return null;
    final d = DateTime.tryParse(s);
    return d != null && d.toIso8601String().startsWith('${s}T') ? d : null;
  }

  TimeOfDay? get resolvedTime {
    final s = timeKey;
    if (s == null || !RegExp(r'^\d{2}:\d{2}$').hasMatch(s)) return null;
    final h = int.parse(s.substring(0, 2)), m = int.parse(s.substring(3));
    if (h > 23 || m > 59) return null;
    final d = resolvedDate;
    if (d != null) {
      final wall = DateTime(d.year, d.month, d.day, h, m);
      if (wall.hour != h || wall.minute != m) return null;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  KeeperFields next({
    String? source,
    Map<String, String>? values,
    bool locked = false,
    bool unappliedEdit = false,
    bool? needsTitle,
    bool replaceSchedule = false,
    String? dateKey,
    String? timeKey,
    String? descriptionText,
    String? locationText,
    EnergyLevel? energy,
    RecurrenceRule? repeatRule,
    KeeperReminderSpec? reminderSpec,
    String? clarifyField,
    Map<String, String>? pending,
    bool replaceRepeat = false,
    bool replaceReminders = false,
  }) => KeeperFields(
    id: id,
    revision: revision + 1,
    pending: pending ?? this.pending,
    source: source ?? this.source,
    values: values ?? this.values,
    locked: locked,
    unappliedEdit: locked && unappliedEdit,
    needsTitle: needsTitle ?? this.needsTitle,
    clarifyField: locked && unappliedEdit
        ? clarifyField ?? this.clarifyField
        : null,
    dateKey: replaceSchedule ? dateKey : this.dateKey,
    timeKey: replaceSchedule ? timeKey : this.timeKey,
    descriptionText: descriptionText ?? this.descriptionText,
    locationText: locationText ?? this.locationText,
    energy: energy ?? this.energy,
    repeatRule: replaceRepeat ? repeatRule : repeatRule ?? this.repeatRule,
    reminderSpec: replaceReminders
        ? reminderSpec
        : reminderSpec ?? this.reminderSpec,
  );

  final Map<String, String> values;
  static const labels = {
    'DATE': 'Дата',
    'TIME': 'Время',
    'CATEGORY': 'Категория',
    'PRIORITY': 'Приоритет',
    'REPEAT': 'Повтор',
    'REMINDER': 'Напоминание',
  };
  Map<String, Object> toJson() => {
    'source': source,
    if (dateKey != null) 'dateKey': dateKey!,
    if (timeKey != null) 'timeKey': timeKey!,
    if (descriptionText != null) 'descriptionText': descriptionText!,
    if (locationText != null) 'locationText': locationText!,
    if (energy != null) 'energyLevel': energy!.name,
    if (repeatRule != null) 'repeatRule': repeatRule!.toJson(),
    if (reminderSpec != null) 'reminderOffsets': reminderSpec!.toJson(),
    if (clarifyField != null) 'clarifyField': clarifyField!,
    if (pending.isNotEmpty) 'pendingSchedule': pending,
    'values': values,
    'id': id,
    'revision': revision,
    'locked': locked,
    if (locked && unappliedEdit) 'unappliedEdit': true,
    if (needsTitle) 'needsTitle': true,
  };
  factory KeeperFields.fromJson(Map<String, dynamic> json) => KeeperFields(
    source: json['source'] as String,
    dateKey: json['dateKey'] as String?,
    timeKey: json['timeKey'] as String?,
    descriptionText: json['descriptionText'] as String?,
    locationText: json['locationText'] as String?,
    energy: switch (json['energyLevel']) {
      'low' => EnergyLevel.low,
      'medium' => EnergyLevel.medium,
      'high' => EnergyLevel.high,
      _ => null,
    },
    repeatRule: json['repeatRule'] == null
        ? null
        : _readRule(json['repeatRule']),
    reminderSpec: json.containsKey('reminderOffsets')
        ? KeeperReminderSpec.fromJson(json['reminderOffsets'])
        : null,
    clarifyField: json['clarifyField'] as String?,
    pending: json.containsKey('pendingSchedule')
        ? _readPending(json['pendingSchedule'])
        : const {},
    id: json['id'] as String?,
    revision: json['revision'] as int? ?? 1,
    locked: json['locked'] as bool? ?? false,
    unappliedEdit: json['locked'] == true && json['unappliedEdit'] == true,
    needsTitle: json['needsTitle'] as bool? ?? false,
    values: Map<String, String>.from(json['values'] as Map),
  );

  // The generic task importer is permissive for old backups; new chat metadata
  // is typed and must round-trip without silently dropping an invalid slot.
  static Map<String, String> _readPending(Object? raw) {
    if (raw is! Map ||
        raw.length > 2 ||
        raw.keys.any((k) => k is! String) ||
        raw.values.any((v) => v is! String)) {
      throw const FormatException('Некорректные уточнения черновика.');
    }
    return Map<String, String>.from(raw);
  }

  static RecurrenceRule _readRule(Object? raw) {
    if (raw is! Map ||
        raw['interval'] is! int ||
        (raw['interval'] as int) < 1 ||
        (raw['interval'] as int) > 999 ||
        !RecurrenceType.values.any((v) => v.name == raw['type']) ||
        !RecurrenceIntervalUnit.values.any(
          (v) => v.name == raw['intervalUnit'],
        ) ||
        raw['isEnabled'] != (raw['type'] != 'none')) {
      throw const FormatException('Некорректный повтор в черновике.');
    }
    for (final (key, max) in [
      ('selectedWeekdays', 7),
      ('selectedMonthDays', 31),
    ]) {
      final values = raw[key];
      if (values is! List ||
          values.length > max ||
          values.any((v) => v is! int || v < 1 || v > max) ||
          values.toSet().length != values.length) {
        throw const FormatException('Некорректный список дней повтора.');
      }
    }
    final times = raw['timesOfDay'];
    if (times is! List ||
        times.length > 1440 ||
        times.any(
          (v) =>
              v is! String ||
              !RegExp(r'^(?:[01]?\d|2[0-3]):[0-5]?\d$').hasMatch(v),
        )) {
      throw const FormatException('Некорректное время повтора.');
    }
    for (final k in ['startDate', 'endDate']) {
      final v = raw[k];
      if (v != null &&
          (v is! String || DateTime.tryParse(v)?.toIso8601String() != v)) {
        throw const FormatException('Некорректная дата повтора.');
      }
    }
    final r = RecurrenceRule.fromJson(Map<String, dynamic>.from(raw));
    if (r.timesOfDay.toSet().length != times.length) {
      throw const FormatException('Повторяющееся время повтора.');
    }
    return r;
  }
}

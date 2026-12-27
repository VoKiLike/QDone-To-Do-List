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
  }) : id = id ?? const Uuid().v4(),
       values = Map.unmodifiable(values) {
    if (source.isEmpty ||
        source.length > 2000 ||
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
  }) => KeeperFields(
    id: id,
    revision: revision + 1,
    source: source ?? this.source,
    values: values ?? this.values,
    locked: locked,
    unappliedEdit: locked && unappliedEdit,
    needsTitle: needsTitle ?? this.needsTitle,
    dateKey: replaceSchedule ? dateKey : this.dateKey,
    timeKey: replaceSchedule ? timeKey : this.timeKey,
    descriptionText: descriptionText ?? this.descriptionText,
    locationText: locationText ?? this.locationText,
    energy: energy ?? this.energy,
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
    id: json['id'] as String?,
    revision: json['revision'] as int? ?? 1,
    locked: json['locked'] as bool? ?? false,
    unappliedEdit: json['locked'] == true && json['unappliedEdit'] == true,
    needsTitle: json['needsTitle'] as bool? ?? false,
    values: Map<String, String>.from(json['values'] as Map),
  );
}

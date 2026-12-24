import 'package:flutter/material.dart' show TimeOfDay;
import 'package:uuid/uuid.dart';

/// Unresolved model spans are input for review, not task parameters or a calendar.
class KeeperFields {
  KeeperFields({
    required this.source,
    required Map<String, String> values,
    String? id,
    this.revision = 1,
    this.locked = false,
    this.needsTitle = false,
    this.dateKey,
    this.timeKey,
  }) : id = id ?? const Uuid().v4(),
       values = Map.unmodifiable(values) {
    if (source.isEmpty ||
        source.length > 2000 ||
        values.keys.any((key) => !labels.containsKey(key)) ||
        values.values.any((v) => v.isEmpty || v.length > 2000)) {
      throw const FormatException('Некорректная карточка Кипера.');
    }
  }
  final String id;
  final int revision;
  final bool locked, needsTitle;
  final String source;
  final String? dateKey, timeKey;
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
    bool? needsTitle,
    bool replaceSchedule = false,
    String? dateKey,
    String? timeKey,
  }) => KeeperFields(
    id: id,
    revision: revision + 1,
    source: source ?? this.source,
    values: values ?? this.values,
    locked: locked,
    needsTitle: needsTitle ?? this.needsTitle,
    dateKey: replaceSchedule ? dateKey : this.dateKey,
    timeKey: replaceSchedule ? timeKey : this.timeKey,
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
    'values': values,
    'id': id,
    'revision': revision,
    'locked': locked,
    if (needsTitle) 'needsTitle': true,
  };
  factory KeeperFields.fromJson(Map<String, dynamic> json) => KeeperFields(
    source: json['source'] as String,
    dateKey: json['dateKey'] as String?,
    timeKey: json['timeKey'] as String?,
    id: json['id'] as String?,
    revision: json['revision'] as int? ?? 1,
    locked: json['locked'] as bool? ?? false,
    needsTitle: json['needsTitle'] as bool? ?? false,
    values: Map<String, String>.from(json['values'] as Map),
  );
}

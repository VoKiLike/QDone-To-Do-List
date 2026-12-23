import 'package:uuid/uuid.dart';

/// Unresolved model spans are input for review, not task parameters or a calendar.
class KeeperFields {
  KeeperFields({
    required this.source,
    required Map<String, String> values,
    String? id,
    this.revision = 1,
    this.locked = false,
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
  final bool locked;
  final String source;
  KeeperFields next({
    String? source,
    Map<String, String>? values,
    bool locked = false,
  }) => KeeperFields(
    id: id,
    revision: revision + 1,
    source: source ?? this.source,
    values: values ?? this.values,
    locked: locked,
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
    'values': values,
    'id': id,
    'revision': revision,
    'locked': locked,
  };
  factory KeeperFields.fromJson(Map<String, dynamic> json) => KeeperFields(
    source: json['source'] as String,
    id: json['id'] as String?,
    revision: json['revision'] as int? ?? 1,
    locked: json['locked'] as bool? ?? false,
    values: Map<String, String>.from(json['values'] as Map),
  );
}

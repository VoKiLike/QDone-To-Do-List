import 'package:flutter/material.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';

class Task {
  const Task({
    required this.id,
    required this.title,
    this.description,
    required this.createdAt,
    required this.dueDate,
    required this.dueTime,
    this.completedAt,
    this.terminalCompletionEventId,
    this.status = TaskStatus.active,
    this.priority = TaskPriority.medium,
    required this.category,
    this.recurrenceRule = const RecurrenceRule(),
    this.reminders = const <Reminder>[],
    this.subtasks = const <TaskSubtask>[],
    this.energyLevel = EnergyLevel.medium,
    this.isArchived = false,
    this.isCompletedOccurrenceProjection = false,
  });

  final String id;
  final String title;
  final String? description;
  final DateTime createdAt;
  final DateTime dueDate;
  final TimeOfDay dueTime;
  final DateTime? completedAt;
  final String? terminalCompletionEventId;
  final TaskStatus status;
  final TaskPriority priority;
  final TaskCategory category;
  final RecurrenceRule recurrenceRule;
  final List<Reminder> reminders;
  final List<TaskSubtask> subtasks;
  final EnergyLevel energyLevel;
  final bool isArchived;

  /// A calendar view of a historical slot, not the current editable task row.
  /// This flag is never serialized into task payloads or backups.
  final bool isCompletedOccurrenceProjection;

  bool get isCompleted =>
      status == TaskStatus.completed || status == TaskStatus.archived;

  DateTime get dueDateTime => DateTime(
    dueDate.year,
    dueDate.month,
    dueDate.day,
    dueTime.hour,
    dueTime.minute,
  );

  /// The set time schedules a reminder, not the end of the task's day.
  /// Construct the next civil midnight rather than adding 24 hours (DST).
  DateTime get overdueAt =>
      DateTime(dueDate.year, dueDate.month, dueDate.day + 1);

  bool get isOverdue => isOverdueAt(DateTime.now());

  bool isOverdueAt(DateTime reference) =>
      !isArchived && !isCompleted && !reference.isBefore(overdueAt);

  TaskStatus statusAt([DateTime? now]) {
    if (isArchived || status == TaskStatus.archived) return TaskStatus.archived;
    if (status == TaskStatus.completed) return TaskStatus.completed;
    return isOverdueAt(now ?? DateTime.now())
        ? TaskStatus.overdue
        : TaskStatus.active;
  }

  /// Legacy/imported rows may have a cached, clock-derived overdue status.
  /// Reclassify on read, without changing stored data or a reminder deadline.
  Task effectiveStatus([DateTime? now]) {
    final resolved = statusAt(now);
    return status == resolved ? this : copyWith(status: resolved);
  }

  Task copyWith({
    String? id,
    String? title,
    String? description,
    DateTime? createdAt,
    DateTime? dueDate,
    TimeOfDay? dueTime,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    String? terminalCompletionEventId,
    bool clearTerminalCompletion = false,
    TaskStatus? status,
    TaskPriority? priority,
    TaskCategory? category,
    RecurrenceRule? recurrenceRule,
    List<Reminder>? reminders,
    List<TaskSubtask>? subtasks,
    EnergyLevel? energyLevel,
    bool? isArchived,
    bool? isCompletedOccurrenceProjection,
  }) {
    return Task(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      dueDate: dueDate ?? this.dueDate,
      dueTime: dueTime ?? this.dueTime,
      completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
      terminalCompletionEventId: clearTerminalCompletion
          ? null
          : terminalCompletionEventId ?? this.terminalCompletionEventId,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      category: category ?? this.category,
      recurrenceRule: recurrenceRule ?? this.recurrenceRule,
      reminders: reminders ?? this.reminders,
      subtasks: subtasks ?? this.subtasks,
      energyLevel: energyLevel ?? this.energyLevel,
      isArchived: isArchived ?? this.isArchived,
      isCompletedOccurrenceProjection:
          isCompletedOccurrenceProjection ??
          this.isCompletedOccurrenceProjection,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'description': description,
    'createdAt': createdAt.toIso8601String(),
    'dueDate': dueDate.toIso8601String(),
    'dueTime': '${dueTime.hour}:${dueTime.minute}',
    'completedAt': completedAt?.toIso8601String(),
    if (terminalCompletionEventId != null)
      'terminalCompletionEventId': terminalCompletionEventId,
    'status': status.name,
    'priority': priority.name,
    'category': category.toJson(),
    'recurrenceRule': recurrenceRule.toJson(),
    'reminders': reminders.map((reminder) => reminder.toJson()).toList(),
    if (subtasks.isNotEmpty)
      'subtasks': subtasks.map((step) => step.toJson()).toList(),
    'energyLevel': energyLevel.name,
    'isArchived': isArchived,
  };

  factory Task.fromJson(Map<String, dynamic> json) {
    final dueTime = _parseTimeOfDay(json['dueTime'] as String?);
    final category = json['category'];
    final recurrenceRule = json['recurrenceRule'];
    final reminders = json['reminders'];
    return Task(
      id:
          json['id'] as String? ??
          'task-${DateTime.now().microsecondsSinceEpoch}',
      title: json['title'] as String? ?? 'Без названия',
      description: json['description'] as String?,
      createdAt: _parseDateTime(json['createdAt'] as String?) ?? DateTime.now(),
      dueDate: _parseDateTime(json['dueDate'] as String?) ?? DateTime.now(),
      dueTime: dueTime,
      completedAt: _parseDateTime(json['completedAt'] as String?),
      terminalCompletionEventId: json['terminalCompletionEventId'] as String?,
      status: _enumByName(TaskStatus.values, json['status'], TaskStatus.active),
      priority: _enumByName(
        TaskPriority.values,
        json['priority'],
        TaskPriority.medium,
      ),
      category: TaskCategory.fromJson(
        category is Map
            ? Map<String, dynamic>.from(category)
            : const <String, dynamic>{},
      ),
      recurrenceRule: RecurrenceRule.fromJson(
        recurrenceRule is Map
            ? Map<String, dynamic>.from(recurrenceRule)
            : const <String, dynamic>{},
      ),
      reminders: (reminders is List ? reminders : const <Object?>[])
          .whereType<Map>()
          .map((item) => Reminder.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      subtasks: TaskSubtask.decodeList(json['subtasks']),
      energyLevel: _enumByName(
        EnergyLevel.values,
        json['energyLevel'],
        EnergyLevel.medium,
      ),
      isArchived: json['isArchived'] as bool? ?? false,
    );
  }
}

DateTime? _parseDateTime(String? value) {
  if (value == null || value.isEmpty) {
    return null;
  }
  return DateTime.tryParse(value);
}

TimeOfDay _parseTimeOfDay(String? value) {
  final parts = (value ?? '9:0').split(':');
  if (parts.length != 2) {
    return const TimeOfDay(hour: 9, minute: 0);
  }
  final hour = int.tryParse(parts.first);
  final minute = int.tryParse(parts.last);
  if (hour == null ||
      minute == null ||
      hour < 0 ||
      hour > 23 ||
      minute < 0 ||
      minute > 59) {
    return const TimeOfDay(hour: 9, minute: 0);
  }
  return TimeOfDay(hour: hour, minute: minute);
}

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name is! String) {
    return fallback;
  }
  for (final value in values) {
    if (value.name == name) {
      return value;
    }
  }
  return fallback;
}

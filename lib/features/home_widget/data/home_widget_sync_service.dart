import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

class HomeWidgetSyncService {
  const HomeWidgetSyncService();

  Future<void> sync({
    required List<Task> tasks,
    required UserSettings settings,
    DateTime? asOf,
  }) => publishSnapshot(
    buildSnapshot(
      tasks: tasks,
      settings: settings,
      asOf: asOf ?? DateTime.now(),
    ),
  );

  /// This single JSON value is the contract with the Android RemoteViews.
  /// A native redraw cannot observe today's date attached to yesterday's rows.
  String buildSnapshot({
    required List<Task> tasks,
    required UserSettings settings,
    required DateTime asOf,
  }) {
    final payload = buildWidgetPayload(
      tasks: tasks,
      settings: settings,
      asOf: asOf,
    );
    return jsonEncode(<String, Object>{
      'v': 1,
      'day': WidgetStorageContract.localDay(asOf),
      'tasks': [for (final row in payload.tasks) row.toJson()],
      'compact': settings.compactWidget,
      'showCompleted': settings.widgetShowsCompleted,
      'taskLimit': settings.widgetTaskLimit,
      'theme': settings.themeMode.name,
      'transparency': settings.widgetTransparency,
    });
  }

  /// Keep two future civil days ready for the Kotlin widget. One bounded
  /// repository read, not one SQLite query or Flutter engine per midnight.
  Future<String> buildRollingSnapshot({
    required TaskRepository taskRepository,
    required UserSettings settings,
    required DateTime asOf,
  }) async {
    final local = asOf.toLocal();
    final today = DateTime(local.year, local.month, local.day);
    final through = DateTime(
      local.year,
      local.month,
      local.day + 3,
    ).subtract(const Duration(microseconds: 1));
    final candidates = [
      ...await taskRepository.readForRange(today, through),
      if (settings.widgetShowsCompleted)
        ...await taskRepository.readCompletedPage(
          limit: settings.widgetTaskLimit.clamp(1, 10),
        ),
    ];
    return buildRollingSnapshotFromCandidates(
      candidates: candidates,
      settings: settings,
      asOf: asOf,
    );
  }

  /// Repository rows plus historical occurrence projections. For a live repeat
  /// the widget needs at most one row per task per day, so never materialize
  /// thousands of minute-level occurrences. Projected later occurrences are
  /// read-only; a tap cannot accidentally complete the task's current slot.
  String buildRollingSnapshotFromCandidates({
    required List<Task> candidates,
    required UserSettings settings,
    required DateTime asOf,
  }) {
    final local = asOf.toLocal();
    final days = [
      for (var offset = 0; offset < 3; offset++)
        DateTime(local.year, local.month, local.day + offset),
    ];
    final completedKeys = {
      for (final task in candidates)
        if (task.isCompleted) occurrenceKey(task),
    };
    final buckets = <String, Object>{};
    List<Map<String, dynamic>> currentRows = [];
    for (final day in days) {
      final isToday = DateUtils.isSameDay(day, local);
      final reference = isToday ? local : day;
      final nextDay = DateTime(day.year, day.month, day.day + 1);
      final end = nextDay.subtract(const Duration(microseconds: 1));
      final visible = <TaskOccurrenceKey, WidgetTask>{};
      for (final task in candidates) {
        if (task.isArchived || task.status == TaskStatus.archived) continue;
        final baseDue = task.dueDateTime;
        if (task.isCompleted) {
          if (settings.widgetShowsCompleted &&
              DateUtils.isSameDay(task.completedAt ?? baseDue, day)) {
            final row = WidgetTask.fromTask(task);
            final key = occurrenceKey(task);
            if (!(visible[key]?.canToggle ?? false)) visible[key] = row;
          }
          continue;
        }
        if (DateUtils.isSameDay(baseDue, day)) {
          visible[occurrenceKey(task)] = WidgetTask.fromTask(
            task.effectiveStatus(reference),
          );
          continue;
        }
        final rule = task.recurrenceRule;
        if (!rule.isEnabled || rule.type == RecurrenceType.none) continue;
        final from = baseDue.isAfter(day) ? baseDue : day;
        if (from.isAfter(end)) continue;
        for (final next in const RecurrenceService().occurrencesInRange(
          task: task,
          from: from,
          to: end,
        )) {
          final projection = task.copyWith(
            dueDate: DateTime(next.year, next.month, next.day),
            dueTime: TimeOfDay(hour: next.hour, minute: next.minute),
          );
          final key = occurrenceKey(projection);
          if (completedKeys.contains(key)) continue;
          visible[key] = WidgetTask.fromTask(
            projection.effectiveStatus(reference),
            canToggle: false,
          );
          break;
        }
      }
      final rows = visible.values.toList()
        ..sort((a, b) {
          if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
          final order = a.dueAt.compareTo(b.dueAt);
          return order == 0 ? a.id.compareTo(b.id) : order;
        });
      final serialized = rows
          .take(settings.widgetTaskLimit.clamp(1, 10))
          .map((row) => row.toJson())
          .toList();
      buckets[WidgetStorageContract.localDay(day)] = serialized;
      if (isToday) currentRows = serialized;
    }
    return jsonEncode(<String, Object>{
      // Older native readers can still display the current day.
      'v': 1,
      'day': WidgetStorageContract.localDay(local),
      'tasks': currentRows,
      'days': buckets,
      'compact': settings.compactWidget,
      'showCompleted': settings.widgetShowsCompleted,
      'taskLimit': settings.widgetTaskLimit,
      'theme': settings.themeMode.name,
      'transparency': settings.widgetTransparency,
    });
  }

  Future<void> publishSnapshot(String snapshot) async {
    if (await HomeWidget.saveWidgetData<String>(
          WidgetStorageContract.widgetSnapshotKey,
          snapshot,
        ) !=
        true) {
      throw StateError('Widget snapshot was not saved');
    }
    if (await HomeWidget.updateWidget(
          // The preview has another applicationId, not another Kotlin namespace.
          qualifiedAndroidName: 'com.volkoweb.qdone.QDoneWidgetProvider',
          iOSName: 'QDoneWidget',
        ) !=
        true) {
      throw StateError('Widget update was not requested');
    }
  }

  WidgetPayload buildWidgetPayload({
    required List<Task> tasks,
    required UserSettings settings,
    DateTime? asOf,
  }) {
    final today = (asOf ?? DateTime.now()).toLocal();
    final visibleTasks =
        tasks
            .where((task) => _isVisibleOnWidgetToday(task, settings, today))
            .map((task) => task.effectiveStatus(today))
            .toList()
          ..sort(_compareForWidget);

    final widgetTasks = visibleTasks.map(WidgetTask.fromTask).toList();
    if (settings.widgetShowsCompleted) {
      final recorded = visibleTasks
          .where((task) => task.isCompleted && task.recurrenceRule.isEnabled)
          .map((task) => task.id)
          .toSet();
      widgetTasks.addAll(
        tasks
            .where(
              (task) =>
                  !recorded.contains(task.id) &&
                  _isRecurringCompletionVisibleToday(task, today),
            )
            .map(WidgetTask.completedOccurrenceFromTask),
      );
    }

    return WidgetPayload(
      tasks: widgetTasks.take(settings.widgetTaskLimit.clamp(1, 10)).toList(),
    );
  }

  int _compareForWidget(Task a, Task b) {
    final aWeight = a.isCompleted ? 1 : 0;
    final bWeight = b.isCompleted ? 1 : 0;
    final weight = aWeight.compareTo(bWeight);
    return weight == 0 ? a.dueDateTime.compareTo(b.dueDateTime) : weight;
  }

  bool _isVisibleOnWidgetToday(
    Task task,
    UserSettings settings,
    DateTime today,
  ) {
    final dueToday = DateUtils.isSameDay(task.dueDate, today);
    if (!task.isCompleted) {
      return dueToday;
    }
    if (!settings.widgetShowsCompleted) {
      return false;
    }
    final completedAt = task.completedAt;
    return completedAt == null
        ? dueToday
        : DateUtils.isSameDay(completedAt, today);
  }

  bool _isRecurringCompletionVisibleToday(Task task, DateTime today) {
    return !task.isCompleted &&
        task.recurrenceRule.isEnabled &&
        task.completedAt != null &&
        DateUtils.isSameDay(task.completedAt, today);
  }
}

/// Used by the app's single-flight foreground sync. A failed refresh may have
/// already changed the stored data, so it must also invalidate the old value.
class WidgetSyncCheckpoint {
  String? _lastPublished;

  Future<void> publishIfChanged(
    String snapshot,
    Future<void> Function(String) publish,
  ) async {
    if (snapshot == _lastPublished) return;
    _lastPublished = null;
    await publish(snapshot);
    _lastPublished = snapshot;
  }
}

class WidgetPayload {
  const WidgetPayload({required this.tasks});

  final List<WidgetTask> tasks;
}

class WidgetTask {
  const WidgetTask({
    required this.id,
    required this.title,
    required this.time,
    required this.category,
    required this.status,
    required this.priority,
    required this.isCompleted,
    required this.dueAt,
    this.canToggle = true,
  });

  final String id;
  final String title;
  final String time;
  final String category;
  final String status;
  final String priority;
  final bool isCompleted;
  final DateTime dueAt;
  final bool canToggle;

  factory WidgetTask.fromTask(Task task, {bool canToggle = true}) {
    return WidgetTask(
      id: task.id,
      title: task.title,
      time: task.dueTime.format24,
      dueAt: task.dueDateTime,
      category: task.category.name,
      status: task.status.name,
      priority: task.priority.name,
      isCompleted: task.isCompleted,
      canToggle: canToggle && !task.isCompletedOccurrenceProjection,
    );
  }

  factory WidgetTask.completedOccurrenceFromTask(Task task) {
    return WidgetTask(
      id: task.id,
      title: task.title,
      time: task.completedAt?.format24 ?? task.dueTime.format24,
      dueAt: task.dueDateTime,
      category: task.category.name,
      status: TaskStatus.completed.name,
      priority: task.priority.name,
      isCompleted: true,
      canToggle: false,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': _bounded(title, 240),
    'time': time,
    'category': _bounded(category, 60),
    'status': status,
    'priority': priority,
    'isCompleted': isCompleted,
    'canToggle': canToggle,
    'dueAt': dueAt.millisecondsSinceEpoch,
    'dueKey': WidgetStorageContract.dueKey(dueAt),
  };
}

extension _TaskTimeFormat on TimeOfDay {
  String get format24 =>
      '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';
}

extension _DateTimeFormat on DateTime {
  String get format24 =>
      '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';
}

String _bounded(String text, int limit) =>
    text.length <= limit ? text : String.fromCharCodes(text.runes.take(limit));

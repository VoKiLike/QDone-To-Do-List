import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';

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
      'showOverdue': settings.widgetShowsOverdue,
      'taskLimit': settings.widgetTaskLimit,
      'theme': settings.widgetThemeName,
      'transparency': settings.widgetTransparency,
    });
  }

  /// Keep two future civil days ready, plus the first page of outstanding
  /// work. Midnight needs neither a SQLite query nor a Flutter engine.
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
    final limit = settings.widgetTaskLimit.clamp(
      1,
      UserSettings.maxWidgetTasks,
    );
    final candidates = [
      if (settings.widgetShowsOverdue)
        ...(await taskRepository.readSectionPage(
          TaskSectionKind.overdue,
          limit: limit,
        )).tasks,
      ...await taskRepository.readForRange(today, through),
      if (settings.widgetShowsCompleted)
        ...await taskRepository.readCompletedPage(limit: limit),
    ];
    return buildRollingSnapshotFromCandidates(
      candidates: candidates,
      settings: settings,
      asOf: asOf,
    );
  }

  /// Keep the real outstanding occurrence in future cached days, even for
  /// repeats. Only a completion or an edit advances that occurrence. Do not
  /// infer a completed slot at midnight or invent a second actionable row.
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
        final key = occurrenceKey(task);
        if (!completedKeys.contains(key) &&
            (DateUtils.isSameDay(baseDue, day) ||
                (settings.widgetShowsOverdue && task.isOverdueAt(reference)))) {
          visible[key] = WidgetTask.fromTask(task.effectiveStatus(reference));
        }
      }
      final rows = visible.values.toList()
        ..sort((a, b) {
          if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
          final order = a.dueAt.compareTo(b.dueAt);
          return order == 0 ? a.id.compareTo(b.id) : order;
        });
      final serialized = rows
          .where((row) => row.id.length <= 512)
          .take(settings.widgetTaskLimit.clamp(1, UserSettings.maxWidgetTasks))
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
      'showOverdue': settings.widgetShowsOverdue,
      'taskLimit': settings.widgetTaskLimit,
      'theme': settings.widgetThemeName,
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
    await redraw();
  }

  Future<void> redraw() async {
    if (await HomeWidget.updateWidget(
          // Production and Preview have distinct applicationIds, but the
          // implementation class remains in the same Kotlin namespace.
          qualifiedAndroidName: 'com.volkoweb.qdone.QDoneWidgetProvider',
          iOSName: 'QDoneWidget',
        ) !=
        true) {
      throw StateError('Widget update was not requested');
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (await HomeWidget.updateWidget(
            qualifiedAndroidName: 'com.volkoweb.qdone.QDoneVoiceWidgetProvider',
          ) !=
          true) {
        throw StateError('Voice widget update was not requested');
      }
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
      tasks: widgetTasks
          .where((row) => row.id.length <= 512)
          .take(settings.widgetTaskLimit.clamp(1, UserSettings.maxWidgetTasks))
          .toList(),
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
    if (task.isArchived || task.status == TaskStatus.archived) return false;
    final dueToday = DateUtils.isSameDay(task.dueDate, today);
    if (!task.isCompleted) {
      return dueToday ||
          (settings.widgetShowsOverdue && task.isOverdueAt(today));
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
    return !task.isArchived &&
        !task.isCompleted &&
        task.recurrenceRule.isEnabled &&
        task.completedAt != null &&
        DateUtils.isSameDay(task.completedAt, today);
  }
}

/// Used by the app's single-flight foreground sync. A failed refresh may have
/// already changed the stored data, so it must also invalidate the old value.
class WidgetSyncCheckpoint {
  String? _lastPublished;

  void invalidate() => _lastPublished = null;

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

/// Serialize snapshot read → store → launcher invalidation, not alarm repair.
class WidgetPublishQueue {
  Future<void> _tail = Future<void>.value();

  Future<void> run(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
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

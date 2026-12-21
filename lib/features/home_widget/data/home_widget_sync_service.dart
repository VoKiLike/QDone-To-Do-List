import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

class HomeWidgetSyncService {
  const HomeWidgetSyncService();

  Future<void> sync({
    required List<Task> tasks,
    required UserSettings settings,
  }) async {
    final payload = buildWidgetPayload(tasks: tasks, settings: settings);
    final lines = payload.tasks
        .map((task) => '${task.time} - ${task.title}')
        .join('\n');

    await HomeWidget.saveWidgetData<String>(
      WidgetStorageContract.widgetTasksTextKey,
      lines.isEmpty ? 'Нет ближайших задач' : lines,
    );
    await HomeWidget.saveWidgetData<String>(
      WidgetStorageContract.widgetTasksJsonKey,
      jsonEncode(payload.tasks.map((task) => task.toJson()).toList()),
    );
    await HomeWidget.saveWidgetData<double>(
      WidgetStorageContract.widgetTransparencyKey,
      settings.widgetTransparency,
    );
    await HomeWidget.saveWidgetData<bool>(
      WidgetStorageContract.widgetCompactKey,
      settings.compactWidget,
    );
    await HomeWidget.saveWidgetData<bool>(
      WidgetStorageContract.widgetShowCompletedKey,
      settings.widgetShowsCompleted,
    );
    await HomeWidget.saveWidgetData<int>(
      WidgetStorageContract.widgetTaskLimitKey,
      settings.widgetTaskLimit,
    );
    await HomeWidget.saveWidgetData<String>(
      WidgetStorageContract.widgetThemeKey,
      settings.themeMode.name,
    );
    await HomeWidget.updateWidget(
      androidName: 'QDoneWidgetProvider',
      iOSName: 'QDoneWidget',
    );
  }

  WidgetPayload buildWidgetPayload({
    required List<Task> tasks,
    required UserSettings settings,
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    final visibleTasks =
        tasks
            .where((task) => _isVisibleOnWidgetToday(task, settings, reference))
            .map((task) => task.effectiveStatus(reference))
            .toList()
          ..sort(_compareForWidget);

    final widgetTasks = visibleTasks
        .map((task) => WidgetTask.fromTask(task, now: reference))
        .toList();
    if (settings.widgetShowsCompleted) {
      widgetTasks.addAll(
        tasks
            .where(
              (task) => _isRecurringCompletionVisibleToday(task, reference),
            )
            .map(WidgetTask.completedOccurrenceFromTask),
      );
    }

    return WidgetPayload(
      tasks: widgetTasks.take(settings.widgetTaskLimit).toList(),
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
      return dueToday || task.isOverdueAt(today);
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
    required this.overdueAtMillis,
    this.canToggle = true,
  });

  final String id;
  final String title;
  final String time;
  final String category;
  final String status;
  final String priority;
  final bool isCompleted;
  final int overdueAtMillis;
  final bool canToggle;

  factory WidgetTask.fromTask(Task task, {DateTime? now}) {
    final effective = task.effectiveStatus(now);
    return WidgetTask(
      id: task.id,
      title: task.title,
      time: effective.status == TaskStatus.overdue
          ? 'Проср.'
          : task.dueTime.format24,
      category: task.category.name,
      status: effective.status.name,
      priority: task.priority.name,
      isCompleted: task.isCompleted,
      overdueAtMillis: task.overdueAt.millisecondsSinceEpoch,
    );
  }

  factory WidgetTask.completedOccurrenceFromTask(Task task) {
    return WidgetTask(
      id: task.id,
      title: task.title,
      time: task.completedAt?.format24 ?? task.dueTime.format24,
      category: task.category.name,
      status: TaskStatus.completed.name,
      priority: task.priority.name,
      isCompleted: true,
      overdueAtMillis: task.overdueAt.millisecondsSinceEpoch,
      canToggle: false,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'time': time,
    'category': category,
    'status': status,
    'priority': priority,
    'isCompleted': isCompleted,
    'overdueAtMillis': overdueAtMillis,
    'canToggle': canToggle,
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

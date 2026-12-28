import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_reviewed_action.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';
import 'package:uuid/uuid.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';

class TaskMutationService {
  TaskMutationService({
    required this.repository,
    required this.notificationScheduler,
    Uuid uuid = const Uuid(),
    RecurrenceService recurrenceService = const RecurrenceService(),
    DateTime Function()? clock,
  }) : _uuid = uuid,
       _recurrenceService = recurrenceService,
       _clock = clock ?? DateTime.now;

  final TaskRepository repository;
  final NotificationScheduleCoordinator notificationScheduler;
  final Uuid _uuid;
  final RecurrenceService _recurrenceService;
  final DateTime Function() _clock;

  Future<void> addTask({
    required String title,
    String? description,
    required DateTime dueDate,
    required TimeOfDay dueTime,
    TaskPriority priority = TaskPriority.medium,
    EnergyLevel energyLevel = EnergyLevel.medium,
    TaskCategory? category,
    RecurrenceRule recurrenceRule = const RecurrenceRule(),
    List<DateTime> reminderTimes = const <DateTime>[],
    List<TaskSubtask> subtasks = const [],
    String? creationId,
  }) async {
    final id = creationId ?? _uuid.v4();
    final task = Task(
      id: id,
      title: title.trim(),
      description: description?.trim().isEmpty ?? true
          ? null
          : description?.trim(),
      createdAt: DateTime.now(),
      dueDate: dueDate,
      dueTime: dueTime,
      priority: priority,
      category:
          category ??
          const TaskCategory(
            id: 'personal',
            name: 'Личное',
            colorValue: 0xFF8B5CF6,
          ),
      recurrenceRule: recurrenceRule,
      reminders: reminderTimes
          .map(
            (dateTime) =>
                Reminder(id: _uuid.v4(), taskId: id, dateTime: dateTime),
          )
          .toList(),
      energyLevel: energyLevel,
      subtasks: List.unmodifiable(subtasks),
    );
    if (creationId == null) {
      await _save(task);
      return;
    }
    // One app-generated ID per batch member. A process may have committed the
    // row but stopped before persisting its chat receipt. Never overwrite it.
    final inserted = await repository.completionTransaction(() async {
      if (await repository.getById(id) != null) return false;
      await repository.upsert(task);
      return true;
    });
    if (inserted) await _reconcileAfterCompletion();
  }

  Future<void> updateTask(Task task) => _save(task);

  Future<void> refreshScheduledNotifications() {
    return notificationScheduler.reconcile();
  }

  Future<void> editTask({
    required Task task,
    required String title,
    String? description,
    required DateTime dueDate,
    required TimeOfDay dueTime,
    required TaskPriority priority,
    required EnergyLevel energyLevel,
    required TaskCategory category,
    required RecurrenceRule recurrenceRule,
    required List<DateTime> reminderTimes,
    List<TaskSubtask>? subtasks,
    bool preserveReminderOffsets = false,
    bool keepSecondaryReminders = false,
  }) async {
    await repository.completionTransaction(() async {
      final latest = await _latestTask(task.id);
      if (latest == null) throw StateError('Задача уже удалена.');
      final targetDue = DateTime(
        dueDate.year,
        dueDate.month,
        dueDate.day,
        dueTime.hour,
        dueTime.minute,
      );
      final movedReminders = _moveTaskSchedule(latest, targetDue).reminders;
      final reminders = preserveReminderOffsets
          ? movedReminders
          : [
              for (var i = 0; i < reminderTimes.length; i++)
                Reminder(
                  id:
                      keepSecondaryReminders &&
                          i == 0 &&
                          movedReminders.isNotEmpty
                      ? movedReminders.first.id
                      : _uuid.v4(),
                  taskId: latest.id,
                  dateTime: reminderTimes[i],
                ),
              if (keepSecondaryReminders) ...movedReminders.skip(1),
            ];
      final checklist =
          subtasks == null || latest.isArchived || latest.isCompleted
          ? latest.subtasks
          : TaskSubtask.mergeDraft(task.subtasks, subtasks, latest.subtasks);
      await repository.upsert(
        latest.copyWith(
          title: title.trim(),
          description: description?.trim().isEmpty ?? true
              ? null
              : description?.trim(),
          dueDate: dueDate,
          dueTime: dueTime,
          priority: priority,
          energyLevel: energyLevel,
          category: category,
          recurrenceRule: recurrenceRule,
          reminders: reminders,
          subtasks: checklist,
        ),
      );
    });
    // The edit is already durable; a system alarm refresh failure must not
    // cause a retry of the just-committed form.
    await _reconcileAfterCompletion();
  }

  Future<TaskCompletionReceipt?> complete(
    Task shown, {
    bool awaitReminders = false,
    bool currentOccurrenceOnly = false,
    Future<void> Function()? onCommitted,
    bool Function(Task latest)? reviewGuard,
  }) async {
    final key = occurrenceKey(shown);
    final receipt = await repository.completionTransaction(() async {
      final latest = await _latestTask(shown.id);
      if (latest == null ||
          latest.isArchived ||
          latest.isCompleted ||
          await repository.completionFor(key) != null ||
          reviewGuard?.call(latest) == false) {
        return null;
      }
      final current = occurrenceKey(latest);
      final repeats =
          latest.recurrenceRule.isEnabled &&
          latest.recurrenceRule.type != RecurrenceType.none;
      if (key != current &&
          (currentOccurrenceOnly ||
              !repeats ||
              !_isProjectedSlot(latest, shown.dueDateTime))) {
        return null;
      }

      final now = _clock().toLocal();
      final done = TaskOccurrenceCompletion(
        id: _uuid.v4(),
        key: key,
        completedAt: now,
        completedDay: localDayKey(now),
      );
      await repository.putCompletion(done);
      final atCursor = key == current;
      var moved = latest;
      if (atCursor) {
        final next = repeats ? await _nextUnfinished(latest) : null;
        moved = next == null
            ? latest.copyWith(
                status: TaskStatus.completed,
                completedAt: now,
                terminalCompletionEventId: done.id,
                isArchived: false,
              )
            : _moveTaskSchedule(latest, next).copyWith(
                recurrenceRule: latest.recurrenceRule.copyWith(
                  startDate: latest.recurrenceRule.startDate ?? latest.dueDate,
                ),
                status: TaskStatus.active,
                completedAt: now,
                clearTerminalCompletion: true,
                isArchived: false,
              );
        await repository.upsert(moved);
      }
      return TaskCompletionReceipt(
        completed: done,
        before: latest,
        after: moved,
        movedPointer: atCursor,
      );
    });
    if (receipt != null) {
      await _afterOccurrenceCommitted(onCommitted, awaitReminders);
    }
    return receipt;
  }

  bool _isProjectedSlot(Task latest, DateTime slot) =>
      !slot.isBefore(latest.dueDateTime) &&
      _recurrenceService
          .occurrencesInRange(task: latest, from: slot, to: slot)
          .isNotEmpty;

  Future<DateTime?> _nextUnfinished(Task task) async {
    // Completing a projected later slot must not skip any unfinished earlier
    // slots. As the pointer eventually advances, skip only persisted events.
    var after = task.dueDateTime;
    while (true) {
      final next = _recurrenceService.nextOccurrenceAfter(
        task: task,
        after: after,
      );
      if (next == null) return null;
      final key = (
        taskId: task.id,
        day: localDayKey(next),
        minute: next.hour * 60 + next.minute,
      );
      if (await repository.completionFor(key) == null) return next;
      after = next;
    }
  }

  Future<bool> undoCompletion(TaskCompletionReceipt receipt) async {
    final undone = await repository.completionTransaction(() async {
      final key = receipt.completed.key;
      final mark = await repository.completionFor(key);
      final latest = await _latestTask(key.taskId);
      if (mark?.id != receipt.completed.id ||
          latest == null ||
          latest.isArchived ||
          latest.status == TaskStatus.archived) {
        return false;
      }
      if (receipt.movedPointer) {
        // If a later completion, archive or explicit move won, never overwrite
        // that state from an expired toast action.
        if (occurrenceKey(latest) != occurrenceKey(receipt.after) ||
            latest.status != receipt.after.status ||
            latest.completedAt != receipt.after.completedAt) {
          return false;
        }
        await repository.upsert(
          _moveTaskSchedule(latest, receipt.before.dueDateTime).copyWith(
            status: TaskStatus.active,
            completedAt: receipt.before.completedAt,
            clearCompletedAt: receipt.before.completedAt == null,
            clearTerminalCompletion: true,
          ),
        );
      }
      await repository.removeCompletion(key);
      return true;
    });
    if (undone) unawaited(_reconcileAfterCompletion());
    return undone;
  }

  Future<void> restore(
    Task shown, {
    bool awaitReminders = false,
    bool currentOccurrenceOnly = false,
    Future<void> Function()? onCommitted,
  }) async {
    await _restore(
      shown,
      awaitReminders: awaitReminders,
      currentOccurrenceOnly: currentOccurrenceOnly,
      onCommitted: onCommitted,
    );
  }

  Future<bool> _restore(
    Task shown, {
    bool awaitReminders = false,
    bool currentOccurrenceOnly = false,
    Future<void> Function()? onCommitted,
    bool Function(Task latest)? reviewGuard,
  }) async {
    final changed = await repository.completionTransaction(() async {
      final latest = await _latestTask(shown.id);
      if (latest == null || reviewGuard?.call(latest) == false) return false;
      final key = occurrenceKey(shown);
      final current = occurrenceKey(latest);
      if (currentOccurrenceOnly &&
          (key != current || !latest.isCompleted || latest.isArchived)) {
        return false;
      }
      if (key != current || !latest.isCompleted) {
        if (await repository.completionFor(key) == null ||
            reviewGuard?.call(latest) == false) {
          return false;
        }
        await repository.removeCompletion(key);
        if (shown.dueDateTime.isBefore(latest.dueDateTime) &&
            !latest.isArchived) {
          await repository.upsert(
            _moveTaskSchedule(latest, shown.dueDateTime).copyWith(
              status: TaskStatus.active,
              clearCompletedAt: true,
              clearTerminalCompletion: true,
            ),
          );
        }
        return true;
      }
      await _forgetTerminalCompletion(latest);
      await repository.upsert(
        latest.copyWith(
          status: TaskStatus.active,
          clearCompletedAt: true,
          clearTerminalCompletion: true,
          isArchived: false,
        ),
      );
      return true;
    });
    if (changed) {
      await _afterOccurrenceCommitted(onCommitted, awaitReminders);
    }
    return changed;
  }

  /// Never publish an optimistic completion. Conversely, never make the
  /// launcher wait on a full alarm sweep to display an already durable write.
  Future<void> _afterOccurrenceCommitted(
    Future<void> Function()? onCommitted,
    bool awaitReminders,
  ) async {
    try {
      if (onCommitted != null) await onCommitted();
    } finally {
      final work = _reconcileAfterCompletion();
      if (awaitReminders) {
        await work;
      } else {
        unawaited(work);
      }
    }
  }

  Future<void> _reconcileAfterCompletion() async {
    // The local commit already succeeded. An Android alarm failure must not
    // erase progress, but the background widget waits before it closes SQLite.
    try {
      await notificationScheduler.reconcile();
    } catch (error, stack) {
      developer.log(
        'Не удалось обновить напоминания после изменения задачи',
        name: 'qdone.notifications',
        error: error,
        stackTrace: stack,
      );
    }
  }

  Future<void> archive(Task task) async {
    await _archive(task);
  }

  Future<bool> _archive(
    Task task, {
    bool Function(Task latest)? reviewGuard,
  }) async {
    final changed = await repository.completionTransaction(() async {
      final latest = await _latestTask(task.id);
      if (latest == null || reviewGuard?.call(latest) == false) return false;
      await repository.upsert(
        latest.copyWith(
          status: TaskStatus.archived,
          completedAt: latest.completedAt ?? _clock(),
          isArchived: true,
        ),
      );
      return true;
    });
    if (changed) await _reconcileAfterCompletion();
    return changed;
  }

  Future<void> delete(Task task) async {
    await repository.delete(task.id);
    await notificationScheduler.reconcile();
  }

  Future<void> clearCompleted() async {
    await repository.clearCompleted();
    await notificationScheduler.reconcile();
  }

  Future<void> cancelAllNotifications() async {
    await notificationScheduler.clear();
  }

  Future<void> _forgetTerminalCompletion(Task task) async {
    final event = task.terminalCompletionEventId;
    if (event != null) {
      await repository.removeTerminalCompletion(task.id, event);
    } else if (task.status == TaskStatus.completed) {
      await repository.removeCompletion(occurrenceKey(task));
    }
  }

  Future<void> snooze(Task task, Duration duration) async {
    await _moveActive(
      task,
      (latest) => _snoozed(latest, _clock().add(duration)),
    );
  }

  Task _snoozed(Task latest, DateTime next) => latest.copyWith(
    dueDate: DateTime(next.year, next.month, next.day),
    recurrenceRule: _explicitMoveRule(latest, next),
    dueTime: TimeOfDay(hour: next.hour, minute: next.minute),
    reminders: [Reminder(id: _uuid.v4(), taskId: latest.id, dateTime: next)],
  );

  Future<void> reschedule(Task task, DateTime dateTime) async {
    await _moveActive(task, (latest) => _rescheduled(latest, dateTime));
  }

  Task _rescheduled(Task latest, DateTime due) => _moveTaskSchedule(
    latest,
    due,
  ).copyWith(recurrenceRule: _explicitMoveRule(latest, due));

  Future<bool> _moveActive(
    Task shown,
    Task Function(Task) move, {
    bool Function(Task latest)? reviewGuard,
  }) async {
    final changed = await repository.completionTransaction(() async {
      final latest = await _latestTask(shown.id);
      if (latest == null || reviewGuard?.call(latest) == false) return false;
      final moved = move(latest);
      // A reviewed move cannot reuse a completed occurrence. Check inside the
      // transaction, never as an independent preflight query.
      if (reviewGuard != null &&
          (await repository.completionFor(occurrenceKey(moved)) != null ||
              !reviewGuard(latest))) {
        return false;
      }
      if (latest.isCompleted) await _forgetTerminalCompletion(latest);
      await repository.upsert(
        moved.copyWith(
          status: TaskStatus.active,
          clearCompletedAt: true,
          clearTerminalCompletion: true,
          isArchived: false,
        ),
      );
      return true;
    });
    if (changed) await _reconcileAfterCompletion();
    return changed;
  }

  /// Exactly one reviewed current row. The UI guard and revision comparison
  /// execute inside the same repository transaction as ordinary mutations.
  Future<({bool applied, TaskCompletionReceipt? completion})> applyReviewed(
    TaskReviewedAction action, {
    required bool Function() isCurrent,
  }) async {
    bool guard(Task latest) =>
        isCurrent() &&
        action.matches(latest) &&
        action.validationError(_clock(), latest: latest) == null;
    if (!isCurrent()) return (applied: false, completion: null);
    final task = action.task;
    switch (action.operation) {
      case TaskReviewedOperation.complete:
        final receipt = await complete(
          task,
          currentOccurrenceOnly: true,
          reviewGuard: guard,
        );
        return (applied: receipt != null, completion: receipt);
      case TaskReviewedOperation.archive:
        final ok = await _archive(task, reviewGuard: guard);
        return (applied: ok, completion: null);
      case TaskReviewedOperation.restore:
        final ok = await _restore(task, reviewGuard: guard);
        return (applied: ok, completion: null);
      case TaskReviewedOperation.reschedule:
      case TaskReviewedOperation.snooze:
        final due = action.due;
        if (due == null) return (applied: false, completion: null);
        final ok = await _moveActive(
          task,
          (latest) => action.operation == TaskReviewedOperation.snooze
              ? _snoozed(latest, due)
              : _rescheduled(latest, due),
          reviewGuard: guard,
        );
        return (applied: ok, completion: null);
    }
  }

  Future<bool> toggleFromWidget(String taskId) async {
    final task = await repository.getById(taskId);
    if (task == null) {
      return false;
    }
    if (task.isCompleted) {
      await restore(task, awaitReminders: true);
      return true;
    }
    return await complete(task, awaitReminders: true) != null;
  }

  Future<void> _save(Task task) async {
    await repository.upsert(task);
    await _reconcileAfterCompletion();
  }

  RecurrenceRule _explicitMoveRule(Task task, DateTime to) {
    final rule = task.recurrenceRule;
    if (!rule.isEnabled || DateUtils.isSameDay(task.dueDate, to)) return rule;
    // Moving the schedule by hand explicitly chooses a new calendar anchor.
    return rule.copyWith(startDate: DateTime(to.year, to.month, to.day));
  }

  Task _moveTaskSchedule(Task task, DateTime nextDueDateTime) {
    final delta = nextDueDateTime.difference(task.dueDateTime);
    final movedReminders = task.reminders.map((reminder) {
      return Reminder(
        id: reminder.id,
        taskId: reminder.taskId,
        dateTime: reminder.dateTime.add(delta),
        isEnabled: reminder.isEnabled,
      );
    }).toList();
    return task.copyWith(
      dueDate: DateTime(
        nextDueDateTime.year,
        nextDueDateTime.month,
        nextDueDateTime.day,
      ),
      dueTime: TimeOfDay(
        hour: nextDueDateTime.hour,
        minute: nextDueDateTime.minute,
      ),
      reminders: movedReminders,
    );
  }

  Future<Task?> _latestTask(String taskId) => repository.getById(taskId);
}

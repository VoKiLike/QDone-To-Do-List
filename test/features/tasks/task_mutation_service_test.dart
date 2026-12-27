import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/task_mutation_service.dart';

void main() {
  test(
    'stable application-generated batch creation ID never overwrites a committed task',
    () async {
      final repo = _MemoryTaskRepository([]);
      final scheduler = _FakeScheduler();
      final service = _service(repo, scheduler);
      const id = 'a4d5fb75-5165-4380-b1a0-925ee46f6f7a';
      await service.addTask(
        title: 'Первая запись',
        dueDate: DateTime(2030, 1, 1),
        dueTime: const TimeOfDay(hour: 14, minute: 0),
        creationId: id,
      );
      await service.addTask(
        title: 'Повтор после сбоя',
        dueDate: DateTime(2030, 1, 2),
        dueTime: const TimeOfDay(hour: 15, minute: 0),
        creationId: id,
      );
      expect(repo.tasks.length, 1);
      expect(repo.tasks.single.id, id);
      expect(repo.tasks.single.title, 'Первая запись');
      expect(scheduler.reconciliations, 1);
    },
  );

  test(
    'widget publishes committed state before reconciling; duplicate has no effects',
    () async {
      final repository = _MemoryTaskRepository([_task(id: 'widget-day')]);
      final scheduler = _FakeScheduler();
      final service = _service(repository, scheduler);
      final original = repository.tasks.single;
      final observed = <bool>[];
      Future<void> redraw() async {
        expect(scheduler.reconciliations, observed.length);
        observed.add(repository.tasks.single.isCompleted);
      }

      await service.complete(
        original,
        awaitReminders: true,
        onCommitted: redraw,
      );
      await service.complete(
        original,
        awaitReminders: true,
        onCommitted: redraw,
      );
      await service.restore(
        repository.tasks.single,
        awaitReminders: true,
        onCommitted: redraw,
      );
      expect(observed, [true, false]);
      expect(scheduler.reconciliations, 2);
    },
  );

  test(
    'a failed launcher redraw does not skip alarm repair or revert the DB',
    () async {
      final repository = _MemoryTaskRepository([
        _task(id: 'widget-host-failed'),
      ]);
      final scheduler = _FakeScheduler();
      await expectLater(
        _service(repository, scheduler).complete(
          repository.tasks.single,
          awaitReminders: true,
          onCommitted: () async => throw StateError('unavailable launcher'),
        ),
        throwsStateError,
      );
      expect(repository.tasks.single.isCompleted, true);
      expect(scheduler.reconciliations, 1);
    },
  );

  test(
    'widget refuses a projected recurrence and a now-archived restore',
    () async {
      final task = _task(
        id: 'widget-day',
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.daily,
          isEnabled: true,
        ),
      );
      final repo = _MemoryTaskRepository([task]);
      final scheduler = _FakeScheduler();
      final service = _service(repo, scheduler);
      final advertised = task.copyWith(
        dueDate: task.dueDate.add(const Duration(days: 1)),
      );
      expect(
        await service.complete(advertised, currentOccurrenceOnly: true),
        isNull,
      );
      final shown = task.copyWith(
        status: TaskStatus.completed,
        completedAt: DateTime(2026, 5, 10, 9),
      );
      await repo.upsert(
        shown.copyWith(isArchived: true, status: TaskStatus.archived),
      );
      await service.restore(shown, currentOccurrenceOnly: true);
      expect(repo.tasks.single.isArchived, true);
      expect(scheduler.reconciliations, 0);
    },
  );

  test('reschedule restores archived task to active tracking', () async {
    final repository = _MemoryTaskRepository(<Task>[
      _task(
        id: 'archived',
        status: TaskStatus.archived,
        isArchived: true,
        completedAt: DateTime(2026, 5, 10),
      ),
    ]);
    final scheduler = _FakeScheduler();
    final service = _service(repository, scheduler);

    await service.reschedule(
      repository.tasks.single,
      DateTime(2026, 5, 12, 14, 30),
    );

    final task = repository.tasks.single;
    expect(task.status, TaskStatus.active);
    expect(task.isArchived, isFalse);
    expect(task.completedAt, isNull);
    expect(task.dueTime, const TimeOfDay(hour: 14, minute: 30));
    expect(scheduler.reconciliations, 1);
  });

  test('widget toggle restores completed task', () async {
    final repository = _MemoryTaskRepository(<Task>[
      _task(
        id: 'done',
        status: TaskStatus.completed,
        completedAt: DateTime(2026, 5, 10),
      ),
    ]);
    final scheduler = _FakeScheduler();

    final changed = await _service(
      repository,
      scheduler,
    ).toggleFromWidget('done');

    expect(changed, isTrue);
    expect(repository.tasks.single.status, TaskStatus.active);
    expect(repository.tasks.single.completedAt, isNull);
    expect(scheduler.reconciliations, 1);
  });

  test('complete preserves reminder intent', () async {
    final repository = _MemoryTaskRepository(<Task>[
      _taskWithReminder(id: 'reminded'),
    ]);
    final scheduler = _FakeScheduler();

    await _service(repository, scheduler).complete(repository.tasks.single);

    final task = repository.tasks.single;
    expect(task.status, TaskStatus.completed);
    expect(task.reminders, hasLength(1));
    expect(task.reminders.single.isEnabled, isTrue);
    expect(scheduler.reconciliations, 1);
  });

  test('completing recurring task advances to next occurrence', () async {
    final repository = _MemoryTaskRepository(<Task>[
      _task(
        id: 'daily',
        date: DateTime(2026, 5, 10),
        recurrenceRule: RecurrenceRule(
          type: RecurrenceType.daily,
          interval: 1,
          startDate: DateTime(2026, 5, 10),
          isEnabled: true,
        ),
      ),
    ]);

    await _service(
      repository,
      _FakeScheduler(),
    ).complete(repository.tasks.single);

    final task = repository.tasks.single;
    expect(task.status, TaskStatus.active);
    expect(task.completedAt, isNotNull);
    expect(task.dueDate, DateTime(2026, 5, 11));
  });

  test(
    'completing from app then widget preserves the original 31st in old backups',
    () async {
      final repository = _MemoryTaskRepository([
        _task(
          id: 'month-end',
          date: DateTime(2027, 1, 31),
          recurrenceRule: const RecurrenceRule(
            type: RecurrenceType.monthly,
            isEnabled: true,
          ),
        ),
      ]);
      final scheduler = _FakeScheduler();
      final service = _service(repository, scheduler);
      await service.complete(repository.tasks.single);
      expect(repository.tasks.single.dueDate, DateTime(2027, 2, 28));
      expect(await service.toggleFromWidget('month-end'), isTrue);
      expect(repository.tasks.single.dueDate, DateTime(2027, 3, 31));
      expect(repository.tasks.single.status, TaskStatus.active);
      expect(scheduler.reconciliations, 2);
      await service.reschedule(
        repository.tasks.single,
        DateTime(2027, 4, 12, 9),
      );
      await service.complete(repository.tasks.single);
      expect(repository.tasks.single.dueDate, DateTime(2027, 5, 12));
    },
  );

  test('delete removes latest task and reconciles schedule', () async {
    final repository = _MemoryTaskRepository(<Task>[
      _taskWithReminder(id: 'delete-me'),
    ]);
    final scheduler = _FakeScheduler();

    await _service(repository, scheduler).delete(_task(id: 'delete-me'));

    expect(repository.tasks, isEmpty);
    expect(scheduler.reconciliations, 1);
  });

  test('cancel all clears schedule through coordinator', () async {
    final scheduler = _FakeScheduler();

    await _service(
      _MemoryTaskRepository(const <Task>[]),
      scheduler,
    ).cancelAllNotifications();

    expect(scheduler.clears, 1);
  });
}

TaskMutationService _service(
  _MemoryTaskRepository repository,
  _FakeScheduler scheduler,
) {
  return TaskMutationService(
    repository: repository,
    notificationScheduler: scheduler,
  );
}

Task _task({
  required String id,
  DateTime? date,
  TaskStatus status = TaskStatus.active,
  bool isArchived = false,
  DateTime? completedAt,
  RecurrenceRule recurrenceRule = const RecurrenceRule(),
}) {
  return Task(
    id: id,
    title: id,
    createdAt: DateTime(2026, 5, 1),
    dueDate: date ?? DateTime(2026, 5, 10),
    dueTime: const TimeOfDay(hour: 9, minute: 0),
    completedAt: completedAt,
    status: status,
    category: const TaskCategory(
      id: 'personal',
      name: 'Личное',
      colorValue: 0xFF8B5CF6,
    ),
    recurrenceRule: recurrenceRule,
    isArchived: isArchived,
  );
}

Task _taskWithReminder({required String id}) {
  return _task(id: id).copyWith(
    dueDate: DateTime(2099, 5, 10),
    reminders: <Reminder>[
      Reminder(
        id: 'reminder-$id',
        taskId: id,
        dateTime: DateTime(2099, 5, 10, 8, 45),
      ),
    ],
  );
}

class _MemoryTaskRepository implements TaskRepository {
  _MemoryTaskRepository(List<Task> tasks) : tasks = List<Task>.of(tasks);

  final List<Task> tasks;

  @override
  Future<Task?> setSubtaskDone(String taskId, String subtaskId, bool done) =>
      throw UnimplementedError(
        'Checklist writes are covered against real SQLite.',
      );

  final _completionHistory = <TaskOccurrenceKey, TaskOccurrenceCompletion>{};
  @override
  Future<T> completionTransaction<T>(Future<T> Function() body) => body();
  @override
  Future<TaskOccurrenceCompletion?> completionFor(
    TaskOccurrenceKey key,
  ) async => _completionHistory[key];
  @override
  Future<void> putCompletion(TaskOccurrenceCompletion completion) async {
    _completionHistory[completion.key] = completion;
  }

  @override
  Future<void> removeCompletion(TaskOccurrenceKey key) async {
    _completionHistory.remove(key);
  }

  @override
  Future<void> removeTerminalCompletion(String taskId, String eventId) async {
    _completionHistory.removeWhere(
      (key, event) => key.taskId == taskId && event.id == eventId,
    );
  }

  @override
  Future<Map<int, int>> readTaskCompletionCounts(
    String taskId, {
    required int fromDay,
    required int toDay,
  }) async => const {};

  @override
  Future<List<TaskOccurrenceCompletion>> readCompletionHistory() async =>
      _completionHistory.values.toList();
  @override
  Future<void> restoreBackup(
    List<Task> tasks,
    List<TaskOccurrenceCompletion> completions,
  ) async {
    await saveAll(tasks);
    _completionHistory
      ..clear()
      ..addEntries(completions.map((c) => MapEntry(c.key, c)));
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<Task?> getById(String taskId) async {
    for (final task in tasks) {
      if (task.id == taskId) {
        return task;
      }
    }
    return null;
  }

  @override
  Future<List<Task>> readAll() async => List<Task>.of(tasks);

  @override
  Future<void> clearCompleted() async {
    tasks.removeWhere((task) => task.isCompleted);
  }

  @override
  Future<void> delete(String taskId) async {
    tasks.removeWhere((task) => task.id == taskId);
  }

  @override
  Future<void> saveAll(List<Task> tasks) async {
    this.tasks
      ..clear()
      ..addAll(tasks);
  }

  @override
  Future<void> upsert(Task task) async {
    final index = tasks.indexWhere((existing) => existing.id == task.id);
    if (index == -1) {
      tasks.add(task);
    } else {
      tasks[index] = task;
    }
  }

  @override
  Future<TaskCounts> readCounts() async => TaskCounts(
    current: tasks.where((task) => !task.isCompleted).length,
    completed: tasks.where((task) => task.isCompleted).length,
  );

  @override
  Future<TaskDailySummary> readDailySummary() async => const TaskDailySummary();

  @override
  Future<TaskPage> readSectionPage(
    TaskSectionKind section, {
    TaskPageCursor? cursor,
    int limit = TaskRepository.defaultPageSize,
  }) async => TaskPage(tasks: tasks.take(limit).toList());

  @override
  Future<List<Task>> readForDay(DateTime day) async => List<Task>.of(tasks);

  @override
  Future<List<Task>> readForRange(DateTime from, DateTime to) async =>
      List<Task>.of(tasks);

  @override
  Future<List<Task>> readNotificationCandidates(
    DateTime from,
    DateTime to,
  ) async => List<Task>.of(tasks);

  @override
  Future<List<Task>> readCompletedPage({
    int limit = 50,
    int offset = 0,
  }) async =>
      tasks.where((task) => task.isCompleted).skip(offset).take(limit).toList();

  @override
  Future<void> reloadExternal() async {}
}

class _FakeScheduler implements NotificationScheduleCoordinator {
  int reconciliations = 0;
  int clears = 0;

  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async {
    reconciliations++;
    return status();
  }

  @override
  Future<NotificationSchedulerStatus> clear() async {
    clears++;
    return status();
  }

  @override
  Future<NotificationSchedulerStatus> status() async {
    return const NotificationSchedulerStatus(
      scheduledCount: 0,
      maxScheduledCount: 48,
      lastSyncedAt: null,
    );
  }
}

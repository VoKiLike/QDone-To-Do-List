import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/home_widget/data/home_widget_sync_service.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late QDoneDatabase database;

  setUp(() {
    database = QDoneDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  test('clearCompleted keeps active tasks', () async {
    final repository = await _repository(database);
    final active = _task(id: 'active', status: TaskStatus.active);
    final completed = _task(id: 'completed', status: TaskStatus.completed);
    final archived = _task(id: 'archived', status: TaskStatus.archived);

    await repository.saveAll(<Task>[active, completed, archived]);
    await repository.clearCompleted();

    final tasks = await repository.readAll();
    expect(tasks.map((task) => task.id), <String>['active']);
  });

  test('empty installation stays empty without demo tasks', () async {
    final repository = await _repository(database);

    await repository.initialize();

    expect(await repository.readAll(), isEmpty);
  });

  test('imports legacy SharedPreferences once and removes source', () async {
    final legacyTasks = List<Task>.generate(
      40,
      (index) => _task(id: 'legacy-$index', status: TaskStatus.active),
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      WidgetStorageContract.tasksKey: jsonEncode(
        legacyTasks.map((task) => task.toJson()).toList(),
      ),
    });
    final preferences = await SharedPreferences.getInstance();
    final repository = LocalTaskRepository(
      database,
      TaskLocalDataSource(preferences),
    );

    await repository.initialize();
    await repository.initialize();

    expect(await repository.readAll(), hasLength(40));
    expect(preferences.containsKey(WidgetStorageContract.tasksKey), isFalse);
  });

  test('damaged legacy JSON rolls back and keeps source', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      WidgetStorageContract.tasksKey: '[{"id":',
    });
    final preferences = await SharedPreferences.getInstance();
    final repository = LocalTaskRepository(
      database,
      TaskLocalDataSource(preferences),
    );

    await expectLater(repository.initialize(), throwsFormatException);

    expect(await database.taskCount(), 0);
    expect(preferences.containsKey(WidgetStorageContract.tasksKey), isTrue);
  });

  test('stores 10000 tasks while section query returns one page', () async {
    final repository = await _repository(database);
    final tasks = List<Task>.generate(
      10000,
      (index) => _task(id: 'task-$index', status: TaskStatus.active),
    );

    await repository.saveAll(tasks);
    final page = await repository.readSectionPage(TaskSectionKind.overdue);
    final counts = await repository.readCounts();

    expect(await database.taskCount(), 10000);
    expect(page.tasks, hasLength(TaskRepository.defaultPageSize));
    expect(page.nextCursor, isNotNull);
    expect(counts.total, 10000);
  });

  test('stores subtasks separately from notification task payload', () async {
    final repository = await _repository(database);
    final task = _task(id: 'checklist', status: TaskStatus.active).copyWith(
      subtasks: const <TaskSubtask>[
        TaskSubtask(id: 'step-1', title: 'Первый шаг'),
        TaskSubtask(id: 'step-2', title: 'Второй шаг', isCompleted: true),
      ],
    );

    await repository.upsert(task);

    final restored = await repository.getById(task.id);
    final taskRow = await database.select(database.taskRecords).getSingle();
    final storedPayload = jsonDecode(taskRow.payload) as Map<String, dynamic>;

    expect(restored?.subtasks, hasLength(2));
    expect(restored?.subtasks.last.isCompleted, isTrue);
    expect(storedPayload, isNot(contains('subtasks')));
  });

  test('task remains current after its due time until the next day', () async {
    final task = _task(id: 'same-day', status: TaskStatus.active).copyWith(
      dueDate: DateTime(2026, 6, 11),
      dueTime: const TimeOfDay(hour: 8, minute: 0),
    );
    await database.upsertTask(task);

    final beforeMidnight = DateTime(2026, 6, 11, 23, 59, 59);
    final current = await database.taskPage(
      section: TaskSectionKind.current,
      now: beforeMidnight,
    );
    final overdue = await database.taskPage(
      section: TaskSectionKind.overdue,
      now: beforeMidnight,
    );

    expect(current.tasks.map((item) => item.id), contains('same-day'));
    expect(overdue.tasks, isEmpty);

    final afterMidnight = await database.taskPage(
      section: TaskSectionKind.overdue,
      now: DateTime(2026, 6, 12),
    );
    expect(afterMidnight.tasks.map((item) => item.id), contains('same-day'));
  });

  test(
    'widget candidates include a daily completion moved to tomorrow',
    () async {
      final repository = await _repository(database);
      final today = DateTime(2026, 6, 11);
      final recurring = _task(id: 'daily-completed', status: TaskStatus.active)
          .copyWith(
            dueDate: today.add(const Duration(days: 1)),
            completedAt: today.add(const Duration(hours: 18)),
            recurrenceRule: const RecurrenceRule(
              type: RecurrenceType.daily,
              interval: 1,
              isEnabled: true,
            ),
          );
      await repository.upsert(recurring);

      final candidates = await repository.readForWidget(today);
      final payload = const HomeWidgetSyncService().buildWidgetPayload(
        tasks: candidates,
        settings: const UserSettings(
          widgetTaskLimit: 5,
          widgetShowsCompleted: true,
        ),
        now: today.add(const Duration(hours: 20)),
      );

      expect(candidates.map((task) => task.id), contains('daily-completed'));
      expect(payload.tasks.single.id, 'daily-completed');
      expect(payload.tasks.single.isCompleted, isTrue);
      expect(payload.tasks.single.canToggle, isFalse);
    },
  );
}

Future<LocalTaskRepository> _repository(QDoneDatabase database) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final preferences = await SharedPreferences.getInstance();
  return LocalTaskRepository(database, TaskLocalDataSource(preferences));
}

Task _task({required String id, required TaskStatus status}) {
  return Task(
    id: id,
    title: id,
    createdAt: DateTime(2026, 1, 1),
    dueDate: DateTime(2026, 1, 2),
    dueTime: const TimeOfDay(hour: 9, minute: 0),
    status: status,
    category: const TaskCategory(
      id: 'personal',
      name: 'Личное',
      colorValue: 0xFF8B5CF6,
    ),
  );
}

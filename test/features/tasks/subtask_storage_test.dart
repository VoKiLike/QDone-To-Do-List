import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/features/settings/domain/qdone_backup.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/services/task_mutation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sampleDay = DateTime(2026, 12, 21);
Task exampleTask() => Task(
  id: 'demo-parent',
  title: 'Подготовить заметку',
  createdAt: sampleDay,
  dueDate: sampleDay,
  dueTime: const TimeOfDay(hour: 14, minute: 0),
  category: const TaskCategory(
    id: 'projects',
    name: 'Проект',
    colorValue: 0xFF42775C,
  ),
  reminders: [
    Reminder(
      id: 'first',
      taskId: 'demo-parent',
      dateTime: sampleDay.add(const Duration(hours: 13, minutes: 50)),
    ),
    Reminder(
      id: 'second',
      taskId: 'demo-parent',
      dateTime: sampleDay.add(const Duration(hours: 13)),
      isEnabled: false,
    ),
  ],
  subtasks: const [
    TaskSubtask(id: 'a', title: 'Набросать план'),
    TaskSubtask(id: 'b', title: 'Выбрать обложку'),
  ],
);

class QuietScheduler extends Fake implements NotificationScheduler {
  int count = 0;
  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async {
    count++;
    return const NotificationSchedulerStatus(
      scheduledCount: 0,
      maxScheduledCount: 48,
      lastSyncedAt: null,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late SharedPreferences prefs;
  late QDoneDatabase db;
  late LocalTaskRepository repo;
  late TaskMutationService service;
  late QuietScheduler scheduler;
  Future<void> start() async {
    db = QDoneDatabase(NativeDatabase(File('${dir.path}/qdone.sqlite')));
    repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
    service = TaskMutationService(
      repository: repo,
      notificationScheduler: scheduler,
      clock: () => sampleDay,
    );
    await repo.initialize();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dir = await Directory.systemTemp.createTemp('qdone-checklist-');
    scheduler = QuietScheduler();
    await start();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test(
    'checklist clicks persist on disk, never complete the parent or touch alarms',
    () async {
      final task = exampleTask(),
          other = exampleTask().copyWith(id: 'other', reminders: []);
      await repo.saveAll([task, other]);
      await Future.wait([
        repo.setSubtaskDone(task.id, 'a', true),
        repo.setSubtaskDone(task.id, 'b', true),
      ]);
      final after = (await repo.getById(task.id))!;
      expect(after.subtasks.every((s) => s.done), isTrue);
      expect(after.isCompleted, isFalse);
      expect((await db.dailySummary(sampleDay)).planPercent, 0);
      expect(await repo.readCompletionHistory(), isEmpty);
      expect(scheduler.count, 0);
      expect(
        (await repo.getById(other.id))!.subtasks.every((s) => !s.done),
        isTrue,
      );
      expect(
        after.reminders.map((r) => r.toJson()),
        task.reminders.map((r) => r.toJson()),
      );
      await db.close();
      await start();
      expect(
        (await repo.getById(task.id))!.subtasks.every((s) => s.done),
        isTrue,
      );
      await repo.setSubtaskDone(task.id, 'a', false);
      await service.complete((await repo.getById(task.id))!);
      expect((await repo.getById(task.id))!.subtasks.map((s) => s.done), [
        false,
        true,
      ]);
      expect(await repo.setSubtaskDone(task.id, 'a', true), isNull);
      expect((await repo.readCompletionHistory()).length, 1);
      expect((await db.dailySummary(sampleDay)).planPercent, 50);
    },
  );

  test(
    'archive keeps checklist read-only; restore enables it without losing marks',
    () async {
      final task = exampleTask();
      await repo.upsert(task);
      await repo.setSubtaskDone(task.id, 'a', true);
      await service.archive(task);
      expect(await repo.setSubtaskDone(task.id, 'b', true), isNull);
      expect((await repo.getById(task.id))!.subtasks.map((s) => s.done), [
        true,
        false,
      ]);
      await service.restore((await repo.getById(task.id))!);
      expect(
        (await repo.setSubtaskDone(
          task.id,
          'b',
          true,
        ))!.subtasks.every((s) => s.done),
        isTrue,
      );
      expect(await repo.readCompletionHistory(), isEmpty);
      await repo.delete(task.id);
      expect(await repo.setSubtaskDone(task.id, 'a', false), isNull);
      expect(await repo.getById(task.id), isNull);
    },
  );

  test(
    'stale form rename/delete/add merges non-conflicting checks; reminders retain IDs, disabled state and offset',
    () async {
      final original = exampleTask();
      await repo.upsert(original);
      await repo.setSubtaskDone(original.id, 'a', true);
      final next = sampleDay.add(const Duration(days: 2));
      await service.editTask(
        task: original,
        title: original.title,
        dueDate: next,
        dueTime: original.dueTime,
        priority: original.priority,
        energyLevel: original.energyLevel,
        category: original.category,
        recurrenceRule: original.recurrenceRule,
        reminderTimes: [],
        preserveReminderOffsets: true,
        subtasks: [
          original.subtasks.first.copyWith(title: 'Выбрать тему'),
          const TaskSubtask(id: 'c', title: 'Проверить макет'),
        ],
      );
      final saved = (await repo.getById(original.id))!;
      expect(saved.subtasks.map((s) => (s.id, s.title, s.done)), [
        ('a', 'Выбрать тему', true),
        ('c', 'Проверить макет', false),
      ]);
      expect(saved.reminders.map((r) => r.id), ['first', 'second']);
      expect(saved.reminders.map((r) => r.isEnabled), [true, false]);
      for (var i = 0; i < saved.reminders.length; i++) {
        expect(
          saved.dueDateTime.difference(saved.reminders[i].dateTime),
          original.dueDateTime.difference(original.reminders[i].dateTime),
        );
      }
    },
  );

  test(
    'read old JSON without any migration; validate new backups before replacing tasks',
    () async {
      final task = exampleTask();
      await db.upsertTask(task.copyWith(subtasks: []));
      final legacy = Map<String, dynamic>.from(task.toJson())
        ..remove('subtasks');
      await db.customStatement('UPDATE task_records SET payload=? WHERE id=?', [
        jsonEncode(legacy),
        task.id,
      ]);
      await db.close();
      await start();
      expect((await repo.getById(task.id))!.subtasks, isEmpty);
      final oldFile = jsonEncode({
        'schemaVersion': 2,
        'tasks': [legacy],
      });
      expect(QDoneBackup.decode(oldFile).tasks.single.subtasks, isEmpty);
      final updated = task.copyWith(
        subtasks: [task.subtasks[0].copyWith(done: true), task.subtasks[1]],
      );
      await repo.upsert(updated);
      await service.complete(updated);
      final raw = QDoneBackup.encode(
        tasks: await repo.readAll(),
        settings: const UserSettings(),
        completions: await repo.readCompletionHistory(),
      );
      expect(jsonDecode(raw)['schemaVersion'], QDoneBackup.schemaVersion);
      final restored = QDoneBackup.decode(raw);
      await repo.restoreBackup(restored.tasks, restored.completions);
      expect(
        (await repo.getById(task.id))!.subtasks.map((s) => (s.id, s.done)),
        [('a', true), ('b', false)],
      );
      expect((await repo.readCompletionHistory()).length, 1);
      final broken = jsonDecode(raw) as Map<String, dynamic>;
      final subs = broken['tasks'][0]['subtasks'] as List;
      subs.add(subs.first);
      expect(
        () => QDoneBackup.decode(jsonEncode(broken)),
        throwsFormatException,
      );
      expect((await repo.getById(task.id))!.subtasks.length, 2);
    },
  );
}

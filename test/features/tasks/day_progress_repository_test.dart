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
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/task_mutation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = DateTime(2026, 12, 21, 10);
  final yesterday = DateTime(2026, 12, 20);
  final tomorrow = DateTime(2026, 12, 22);
  late Directory dir;
  late File file;
  late SharedPreferences prefs;
  late QDoneDatabase db;
  late LocalTaskRepository repo;
  late DayScheduler scheduler;
  late TaskMutationService service;

  Future<void> start() async {
    db = QDoneDatabase(NativeDatabase(file));
    repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
    service = TaskMutationService(
      repository: repo,
      notificationScheduler: scheduler,
      clock: () => today,
    );
    await repo.initialize();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dir = await Directory.systemTemp.createTemp('qdone-day-test');
    file = File('${dir.path}/qdone.sqlite');
    scheduler = DayScheduler();
    await start();
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('visual math separates plan, bonus and the zero-denominator case', () {
    const before = TaskDailySummary(
      completed: 1,
      remaining: 1,
      extraCompleted: 1,
    );
    expect(
      [before.planPercent, before.totalPercent, before.extraFraction],
      [50, null, .5],
    );
    for (final (planned, extra, total) in [
      (2, 1, 150),
      (3, 1, 133),
      (5, 1, 120),
      (2, 3, 250),
    ]) {
      final done = TaskDailySummary(completed: planned, extraCompleted: extra);
      expect(done.planPercent, 100);
      expect(done.planFraction, 1);
      expect(done.totalPercent, total);
    }
    const none = TaskDailySummary(extraCompleted: 2);
    expect(
      [none.planPercent, none.extraFraction, none.totalPercent],
      [null, 0, null],
    );
    expect(none.planClosed, isFalse);
    expect(
      const TaskDailySummary(completed: 999, remaining: 1).planPercent,
      99,
    );
  });

  test(
    'persist exact schedule dates; 2 today + 1 overdue, reopen and undo',
    () async {
      final left = dayTask('left', today, 11),
          right = dayTask('right', today, 12),
          prior = dayTask('prior', yesterday);
      final future = dayTask('future', tomorrow);
      await repo.saveAll([left, right, prior, future]);
      expect((await db.dailySummary(today)).planPercent, 0);
      await service.complete(left);
      await service.complete(prior);
      var s = await db.dailySummary(today);
      expect(
        [
          s.planned,
          s.completed,
          s.extraCompleted,
          s.planPercent,
          s.totalPercent,
        ],
        [2, 1, 1, 50, null],
      );
      await service.complete(right);
      expect((await db.dailySummary(today)).totalPercent, 150);
      expect(
        await service.complete(right),
        isNull,
        reason: 'stale or duplicate tap is not a new event',
      );
      await db.close();
      await start();
      s = await db.dailySummary(today);
      expect([s.planPercent, s.extraCompleted, s.totalPercent], [100, 1, 150]);
      await service.restore(prior);
      expect((await db.dailySummary(today)).extraCompleted, 0);
      final ahead = await service.complete(future);
      expect((await db.dailySummary(today)).totalPercent, 150);
      expect(
        (await db.dailySummary(tomorrow)).planPercent,
        100,
        reason: 'the day it was planned for is already done',
      );
      expect(await service.undoCompletion(ahead!), isTrue);
      expect(await service.undoCompletion(ahead), isFalse);
      expect((await db.dailySummary(today)).extraCompleted, 0);
    },
  );

  test(
    'two simultaneous taps on a repeating slot are one event; calendar shows exact history',
    () async {
      final task = dayTask('repeat', today, 9).copyWith(
        recurrenceRule: RecurrenceRule(
          isEnabled: true,
          type: RecurrenceType.daily,
          startDate: keyDate(20261221),
          timesOfDay: const [
            TimeOfDay(hour: 9, minute: 0),
            TimeOfDay(hour: 18, minute: 0),
          ],
        ),
      );
      await repo.saveAll([task]);
      final two = await Future.wait([
        service.complete(task),
        service.complete(task),
      ]);
      expect(two.whereType<TaskCompletionReceipt>(), hasLength(1));
      expect((await repo.getById(task.id))?.dueTime.hour, 18);
      expect((await db.dailySummary(today)).planPercent, 50);
      final evening = (await repo.getById(task.id))!;
      await service.complete(evening);
      expect((await db.dailySummary(today)).planned, 2);
      expect((await db.dailySummary(today)).planPercent, 100);
      expect(localDayKey((await repo.getById(task.id))!.dueDate), 20261222);
      await db.close();
      await start();
      final calendar = await repo.readForDay(today);
      expect(calendar.map((t) => t.dueTime.hour), [9, 18]);
      expect(calendar.every((t) => t.status == TaskStatus.completed), isTrue);
      expect(calendar.every((t) => t.isCompletedOccurrenceProjection), isTrue);
      await service.restore(calendar.last);
      expect((await db.dailySummary(today)).planPercent, 50);
      expect((await repo.getById(task.id))?.dueTime.hour, 18);
    },
  );

  test(
    'a projected future recurrence does not skip an unfinished earlier slot',
    () async {
      final task = dayTask('repeat', today).copyWith(
        recurrenceRule: RecurrenceRule(
          isEnabled: true,
          type: RecurrenceType.daily,
          startDate: keyDate(20261221),
        ),
      );
      await repo.saveAll([task]);
      final later = task.copyWith(dueDate: tomorrow);
      final receipt = await service.complete(later);
      expect(receipt?.movedPointer, false);
      expect(
        occurrenceKey((await repo.getById(task.id))!),
        occurrenceKey(task),
      );
      expect((await db.dailySummary(today)).extraCompleted, 1);
      expect((await repo.readForDay(tomorrow)).single.isCompleted, isTrue);
      await service.complete(task);
      expect(localDayKey((await repo.getById(task.id))!.dueDate), 20261223);
      expect((await db.dailySummary(today)).totalPercent, 200);
    },
  );

  test(
    'additive SQLite upgrade preserves v1 data, and backup round-trip retains new history',
    () async {
      final pastDone = dayTask(
        'legacy-done',
        yesterday,
      ).copyWith(status: TaskStatus.completed, completedAt: today);
      final archiveOnly = dayTask('legacy-archive', yesterday).copyWith(
        status: TaskStatus.archived,
        isArchived: true,
        completedAt: today,
      );
      final oldRepeat = dayTask('legacy-repeat', tomorrow).copyWith(
        completedAt: today,
        recurrenceRule: const RecurrenceRule(
          isEnabled: true,
          type: RecurrenceType.daily,
        ),
      );
      final fresh = dayTask('today', today);
      await repo.saveAll([pastDone, archiveOnly, oldRepeat, fresh]);
      await db.setMetadata('migration-test-sentinel', 'unchanged');
      await db.customStatement('DROP TABLE task_completion_records');
      await db.customStatement('DROP INDEX idx_tasks_completed_at');
      await db.customStatement('PRAGMA user_version=1');
      await db.close();
      await start();
      expect(await db.metadata('migration-test-sentinel'), 'unchanged');
      expect(await repo.readAll(), hasLength(4));
      expect(
        await repo.readCompletionHistory(),
        isEmpty,
        reason: "do not invent slots from a legacy repeat's new date",
      );
      expect(
        (await db.dailySummary(today)).extraCompleted,
        1,
        reason: 'a mere archive is not a completion',
      );
      await service.complete(fresh);
      final backup = QDoneBackup.decode(
        QDoneBackup.encode(
          tasks: await repo.readAll(),
          settings: const UserSettings(),
          completions: await repo.readCompletionHistory(),
        ),
      );
      expect(backup.completions.single.key, occurrenceKey(fresh));
      await repo.restoreBackup([], []);
      expect(await repo.readCompletionHistory(), isEmpty);
      await repo.restoreBackup(backup.tasks, backup.completions);
      expect((await db.dailySummary(today)).totalPercent, 200);
      await repo.delete(fresh.id);
      expect(await repo.readCompletionHistory(), isEmpty);
    },
  );

  test(
    'failed task update rolls the occurrence receipt back in the same SQLite transaction',
    () async {
      final task = dayTask('blocked', today);
      await repo.saveAll([task]);
      await db.customStatement(
        "CREATE TRIGGER reject_progress_update BEFORE UPDATE ON task_records WHEN OLD.id='blocked' BEGIN SELECT RAISE(ABORT, 'fixture rejected'); END",
      );
      await expectLater(service.complete(task), throwsA(anything));
      expect((await db.dailySummary(today)).planPercent, 0);
      expect(await repo.readCompletionHistory(), isEmpty);
    },
  );

  test(
    'editing a done task preserves its original slot, and restore clears it',
    () async {
      final task = dayTask('edited', today);
      await repo.saveAll([task]);
      await service.complete(task);
      final saved = (await repo.getById(task.id))!;
      await service.updateTask(saved.copyWith(dueDate: tomorrow));
      expect((await db.dailySummary(today)).planPercent, 100);
      expect((await db.dailySummary(tomorrow)).planPercent, isNull);
      await service.restore((await repo.getById(task.id))!);
      expect(await repo.readCompletionHistory(), isEmpty);
      expect((await db.dailySummary(today)).planPercent, isNull);
      expect((await db.dailySummary(tomorrow)).planPercent, 0);
    },
  );

  test(
    'Android alarm coordinator failing does not undo a successful local event',
    () async {
      final task = dayTask('alarm-denied', today);
      await repo.saveAll([task]);
      scheduler.fails = true;
      expect(await service.complete(task), isNotNull);
      expect((await db.dailySummary(today)).planClosed, isTrue);
    },
  );
}

Task dayTask(String id, DateTime day, [int hour = 11]) => Task(
  id: id,
  title: id,
  createdAt: DateTime(2026, 1, 1),
  dueDate: keyDate(localDayKey(day)),
  dueTime: TimeOfDay(hour: hour, minute: 0),
  category: const TaskCategory(
    id: 'work',
    name: 'Проект',
    colorValue: 0xFF437766,
  ),
);

class DayScheduler implements NotificationScheduleCoordinator {
  bool fails = false;
  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async {
    if (fails) throw StateError('alarm unavailable');
    return status();
  }

  @override
  Future<NotificationSchedulerStatus> clear() => status();
  @override
  Future<NotificationSchedulerStatus> status() async =>
      const NotificationSchedulerStatus(
        scheduledCount: 0,
        maxScheduledCount: 48,
        lastSyncedAt: null,
      );
}

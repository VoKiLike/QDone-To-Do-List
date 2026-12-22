import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

part 'qdone_database.g.dart';

class TaskRecords extends Table {
  TextColumn get id => text()();
  TextColumn get payload => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get dueAt => dateTime()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  TextColumn get status => text()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  BoolColumn get hasRecurrence =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get recurrenceEnd => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

class ReminderRecords extends Table {
  TextColumn get id => text()();
  TextColumn get taskId => text()();
  DateTimeColumn get scheduledAt => dateTime()();
  BoolColumn get isEnabled => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

class NotificationScheduleRecords extends Table {
  IntColumn get notificationId => integer()();
  TextColumn get taskId => text()();
  TextColumn get reminderId => text().nullable()();
  DateTimeColumn get scheduledAt => dateTime()();
  TextColumn get fingerprint => text()();
  TextColumn get scheduleMode => text()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{notificationId};
}

class MetadataRecords extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{key};
}

@DataClassName('TaskCompletionRow')
class TaskCompletionRecords extends Table {
  TextColumn get taskId =>
      text().references(TaskRecords, #id, onDelete: KeyAction.cascade)();
  IntColumn get scheduledDay => integer()();
  IntColumn get scheduledMinute => integer()();
  TextColumn get eventId => text()();
  DateTimeColumn get completedAt => dateTime()();
  IntColumn get completedDay => integer()();

  @override
  Set<Column<Object>> get primaryKey => {taskId, scheduledDay, scheduledMinute};
}

@DriftDatabase(
  tables: <Type>[
    TaskRecords,
    ReminderRecords,
    NotificationScheduleRecords,
    MetadataRecords,
    TaskCompletionRecords,
  ],
)
class QDoneDatabase extends _$QDoneDatabase {
  QDoneDatabase(super.executor);

  QDoneDatabase.defaults()
    : super(
        driftDatabase(
          name: 'qdone',
          native: const DriftNativeOptions(shareAcrossIsolates: true),
        ),
      );

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_tasks_due_at '
        'ON task_records (due_at, id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_tasks_status_due '
        'ON task_records (status, is_archived, due_at, id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_tasks_recurrence '
        'ON task_records (has_recurrence, recurrence_end, due_at)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_reminders_scheduled '
        'ON reminder_records (is_enabled, scheduled_at, task_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_schedule_time '
        'ON notification_schedule_records (scheduled_at)',
      );
      await _createCompletionIndices();
    },
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await transaction(() async {
          await migrator.createTable(taskCompletionRecords);
          await _createCompletionIndices();
        });
      }
    },
  );

  Future<void> upsertTask(Task task) {
    return transaction(() async {
      await into(taskRecords).insertOnConflictUpdate(_taskCompanion(task));
      await (delete(
        reminderRecords,
      )..where((row) => row.taskId.equals(task.id))).go();
      if (task.reminders.isNotEmpty) {
        await batch((batch) {
          batch.insertAll(
            reminderRecords,
            task.reminders
                .map(
                  (reminder) => ReminderRecordsCompanion.insert(
                    id: reminder.id,
                    taskId: reminder.taskId,
                    scheduledAt: reminder.dateTime,
                    isEnabled: Value<bool>(reminder.isEnabled),
                  ),
                )
                .toList(),
            mode: InsertMode.insertOrReplace,
          );
        });
      }
    });
  }

  /// A check updates only this task's JSON inside the same transaction that
  /// reads it. No alarm rows, recurrence parameters or completion events move.
  Future<Task?> setSubtaskDone(String taskId, String subtaskId, bool done) =>
      transaction(() async {
        final task = await taskById(taskId);
        if (task == null || task.isCompleted || task.isArchived) return null;
        final index = task.subtasks.indexWhere((step) => step.id == subtaskId);
        if (index < 0) return null;
        if (task.subtasks[index].done == done) return task;
        final steps = task.subtasks.toList();
        steps[index] = steps[index].copyWith(done: done);
        final updated = task.copyWith(subtasks: List.unmodifiable(steps));
        await (update(
          taskRecords,
        )..where((row) => row.id.equals(taskId))).write(
          TaskRecordsCompanion(payload: Value(jsonEncode(updated.toJson()))),
        );
        return updated;
      });

  Future<void> replaceTasks(
    List<Task> tasks, {
    List<TaskOccurrenceCompletion> completions = const [],
  }) {
    return transaction(() async {
      await delete(taskCompletionRecords).go();
      await delete(notificationScheduleRecords).go();
      await delete(reminderRecords).go();
      await delete(taskRecords).go();
      if (tasks.isEmpty) {
        return;
      }
      await batch((batch) {
        batch.insertAll(
          taskRecords,
          tasks.map(_taskCompanion).toList(),
          mode: InsertMode.insertOrReplace,
        );
        batch.insertAll(
          reminderRecords,
          tasks
              .expand((task) => task.reminders)
              .map(
                (reminder) => ReminderRecordsCompanion.insert(
                  id: reminder.id,
                  taskId: reminder.taskId,
                  scheduledAt: reminder.dateTime,
                  isEnabled: Value<bool>(reminder.isEnabled),
                ),
              )
              .toList(),
          mode: InsertMode.insertOrReplace,
        );
      });
      if (completions.isNotEmpty) {
        final ids = tasks.map((task) => task.id).toSet();
        await batch(
          (batch) => batch.insertAll(
            taskCompletionRecords,
            completions
                .where((completion) => ids.contains(completion.key.taskId))
                .map(_completionCompanion),
            mode: InsertMode.insertOrIgnore,
          ),
        );
      }
    });
  }

  Future<List<Task>> allTasks() async {
    final rows =
        await (select(taskRecords)
              ..orderBy(<OrderingTerm Function(TaskRecords)>[
                (row) => OrderingTerm.asc(row.dueAt),
                (row) => OrderingTerm.asc(row.id),
              ]))
            .get();
    return rows.map(_taskFromRow).toList();
  }

  Future<TaskPage> taskPage({
    required TaskSectionKind section,
    required DateTime now,
    TaskPageCursor? cursor,
    int limit = TaskRepository.defaultPageSize,
  }) async {
    final local = now.toLocal();
    final todayStart = DateTime(local.year, local.month, local.day);
    final tomorrow = DateTime(local.year, local.month, local.day + 1);
    final query = select(taskRecords);
    final active =
        taskRecords.isArchived.equals(false) &
        taskRecords.status.isNotIn(<String>[
          TaskStatus.completed.name,
          TaskStatus.archived.name,
        ]);

    switch (section) {
      case TaskSectionKind.overdue:
        query.where(
          (_) => active & taskRecords.dueAt.isSmallerThanValue(todayStart),
        );
        break;
      case TaskSectionKind.current:
        query.where(
          (_) =>
              active &
              taskRecords.dueAt.isBiggerOrEqualValue(todayStart) &
              taskRecords.dueAt.isSmallerThanValue(tomorrow),
        );
        break;
      case TaskSectionKind.future:
        query.where(
          (_) => active & taskRecords.dueAt.isBiggerOrEqualValue(tomorrow),
        );
        break;
      case TaskSectionKind.completed:
        query.where(
          (_) =>
              taskRecords.isArchived.equals(true) |
              taskRecords.status.isIn(<String>[
                TaskStatus.completed.name,
                TaskStatus.archived.name,
              ]),
        );
        break;
    }

    if (cursor != null) {
      final afterCursor =
          taskRecords.dueAt.isBiggerThanValue(cursor.sortAt) |
          (taskRecords.dueAt.equals(cursor.sortAt) &
              taskRecords.id.isBiggerThanValue(cursor.id));
      query.where((_) => afterCursor);
    }

    query
      ..orderBy(<OrderingTerm Function(TaskRecords)>[
        (row) => OrderingTerm.asc(row.dueAt),
        (row) => OrderingTerm.asc(row.id),
      ])
      ..limit(limit + 1);
    final rows = await query.get();
    final hasMore = rows.length > limit;
    final visible = hasMore ? rows.take(limit).toList() : rows;
    final tasks = visible.map(_taskFromRow).toList();
    final last = visible.isEmpty ? null : visible.last;
    return TaskPage(
      tasks: tasks,
      nextCursor: hasMore && last != null
          ? TaskPageCursor(sortAt: last.dueAt, id: last.id)
          : null,
    );
  }

  Future<TaskCounts> counts(DateTime now) async {
    final local = now.toLocal();
    final todayStart = DateTime(local.year, local.month, local.day);
    final tomorrow = DateTime(local.year, local.month, local.day + 1);
    final active =
        taskRecords.isArchived.equals(false) &
        taskRecords.status.isNotIn(<String>[
          TaskStatus.completed.name,
          TaskStatus.archived.name,
        ]);
    return TaskCounts(
      overdue: await _count(
        active & taskRecords.dueAt.isSmallerThanValue(todayStart),
      ),
      current: await _count(
        active &
            taskRecords.dueAt.isBiggerOrEqualValue(todayStart) &
            taskRecords.dueAt.isSmallerThanValue(tomorrow),
      ),
      future: await _count(
        active & taskRecords.dueAt.isBiggerOrEqualValue(tomorrow),
      ),
      completed: await _count(
        taskRecords.isArchived.equals(true) |
            taskRecords.status.isIn(<String>[
              TaskStatus.completed.name,
              TaskStatus.archived.name,
            ]),
      ),
    );
  }

  Future<List<Task>> tasksForRange(DateTime from, DateTime to) async {
    final rows =
        await (select(taskRecords)
              ..where(
                (_) =>
                    taskRecords.isArchived.equals(false) &
                    (taskRecords.dueAt.isBetweenValues(from, to) |
                        (taskRecords.hasRecurrence.equals(true) &
                            taskRecords.dueAt.isSmallerOrEqualValue(to) &
                            (taskRecords.recurrenceEnd.isNull() |
                                taskRecords.recurrenceEnd.isBiggerOrEqualValue(
                                  from,
                                )))),
              )
              ..orderBy(<OrderingTerm Function(TaskRecords)>[
                (row) => OrderingTerm.asc(row.dueAt),
              ]))
            .get();
    return rows.map(_taskFromRow).toList();
  }

  Future<List<Task>> notificationCandidates({
    required DateTime from,
    required DateTime to,
  }) async {
    final rows = await customSelect(
      '''
      SELECT t.*
      FROM task_records t
      WHERE t.is_archived = 0
        AND t.status NOT IN (?, ?)
        AND (
          EXISTS (
            SELECT 1 FROM reminder_records r
            WHERE r.task_id = t.id
              AND r.is_enabled = 1
              AND r.scheduled_at BETWEEN ? AND ?
          )
          OR (
            t.has_recurrence = 1
            AND t.due_at <= ?
            AND (t.recurrence_end IS NULL OR t.recurrence_end >= ?)
            AND EXISTS (
              SELECT 1 FROM reminder_records r
              WHERE r.task_id = t.id AND r.is_enabled = 1
            )
          )
        )
      ORDER BY t.due_at ASC, t.id ASC
      ''',
      variables: <Variable<Object>>[
        Variable<String>(TaskStatus.completed.name),
        Variable<String>(TaskStatus.archived.name),
        Variable<DateTime>(from),
        Variable<DateTime>(to),
        Variable<DateTime>(to),
        Variable<DateTime>(from),
      ],
      readsFrom: <ResultSetImplementation>{taskRecords, reminderRecords},
    ).get();
    return rows
        .map(
          (row) => Task.fromJson(
            Map<String, dynamic>.from(
              jsonDecode(row.read<String>('payload')) as Map,
            ),
          ),
        )
        .toList();
  }

  Future<List<Task>> completedPage({int limit = 50, int offset = 0}) async {
    final rows =
        await (select(taskRecords)
              ..where(
                (_) =>
                    taskRecords.isArchived.equals(true) |
                    taskRecords.status.isIn(<String>[
                      TaskStatus.completed.name,
                      TaskStatus.archived.name,
                    ]),
              )
              ..orderBy(<OrderingTerm Function(TaskRecords)>[
                (row) => OrderingTerm.desc(row.completedAt),
                (row) => OrderingTerm.desc(row.dueAt),
              ])
              ..limit(limit, offset: offset))
            .get();
    return rows.map(_taskFromRow).toList();
  }

  Future<void> _createCompletionIndices() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_completion_scheduled_day ON task_completion_records (scheduled_day)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_completion_completed_day ON task_completion_records (completed_day, scheduled_day)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tasks_completed_at ON task_records (completed_at)',
    );
  }

  Expression<bool> _completionKey(TaskOccurrenceKey key) =>
      taskCompletionRecords.taskId.equals(key.taskId) &
      taskCompletionRecords.scheduledDay.equals(key.day) &
      taskCompletionRecords.scheduledMinute.equals(key.minute);

  Future<TaskOccurrenceCompletion?> completionFor(TaskOccurrenceKey key) async {
    final row = await (select(
      taskCompletionRecords,
    )..where((_) => _completionKey(key))).getSingleOrNull();
    return row == null ? null : _completionFromRow(row);
  }

  Future<void> putCompletion(TaskOccurrenceCompletion completion) async {
    await into(taskCompletionRecords).insert(_completionCompanion(completion));
  }

  Future<void> removeCompletion(TaskOccurrenceKey key) async {
    await (delete(
      taskCompletionRecords,
    )..where((_) => _completionKey(key))).go();
  }

  Future<void> removeTerminalCompletion(String taskId, String eventId) async {
    await (delete(taskCompletionRecords)..where(
          (row) => row.taskId.equals(taskId) & row.eventId.equals(eventId),
        ))
        .go();
  }

  Future<List<TaskOccurrenceCompletion>> allCompletions() async =>
      (await select(
        taskCompletionRecords,
      ).get()).map(_completionFromRow).toList();

  Future<Map<int, int>> taskCompletionCounts(
    String taskId, {
    required int fromDay,
    required int toDay,
  }) async {
    final day = taskCompletionRecords.completedDay;
    final count = taskCompletionRecords.eventId.count();
    final query = selectOnly(taskCompletionRecords)
      ..addColumns([day, count])
      ..where(
        taskCompletionRecords.taskId.equals(taskId) &
            day.isBetweenValues(fromDay, toDay),
      )
      ..groupBy([day]);
    return {
      for (final row in await query.get()) row.read(day)!: row.read(count)!,
    };
  }

  Future<Set<TaskOccurrenceKey>> completedKeysOnOrAfter(DateTime asOf) async {
    final rows =
        await (select(taskCompletionRecords)..where(
              (row) => row.scheduledDay.isBiggerOrEqualValue(localDayKey(asOf)),
            ))
            .get();
    return {for (final row in rows) _completionFromRow(row).key};
  }

  Future<List<Task>> completedOccurrencesForRange(
    DateTime from,
    DateTime to,
  ) async {
    final query =
        select(taskCompletionRecords).join([
          innerJoin(
            taskRecords,
            taskRecords.id.equalsExp(taskCompletionRecords.taskId),
          ),
        ])..where(
          taskCompletionRecords.scheduledDay.isBetweenValues(
                localDayKey(from),
                localDayKey(to),
              ) &
              taskRecords.isArchived.equals(false) &
              taskRecords.status.isNotValue(TaskStatus.archived.name),
        );
    final found = await query.get();
    return [for (final row in found) _completedProjection(row)];
  }

  Task _completedProjection(TypedResult row) {
    final base = _taskFromRow(row.readTable(taskRecords));
    final done = row.readTable(taskCompletionRecords);
    return base.copyWith(
      dueDate: keyDate(done.scheduledDay),
      dueTime: TimeOfDay(
        hour: done.scheduledMinute ~/ 60,
        minute: done.scheduledMinute % 60,
      ),
      completedAt: done.completedAt,
      isCompletedOccurrenceProjection:
          base.status != TaskStatus.completed ||
          occurrenceKey(base) != _completionFromRow(done).key,
      status: TaskStatus.completed,
    );
  }

  TaskCompletionRecordsCompanion _completionCompanion(
    TaskOccurrenceCompletion c,
  ) => TaskCompletionRecordsCompanion.insert(
    taskId: c.key.taskId,
    scheduledDay: c.key.day,
    scheduledMinute: c.key.minute,
    eventId: c.id,
    completedAt: c.completedAt,
    completedDay: c.completedDay,
  );

  TaskOccurrenceCompletion _completionFromRow(TaskCompletionRow c) =>
      TaskOccurrenceCompletion(
        id: c.eventId,
        key: (taskId: c.taskId, day: c.scheduledDay, minute: c.scheduledMinute),
        completedAt: c.completedAt,
        completedDay: c.completedDay,
      );

  Future<TaskDailySummary> dailySummary(DateTime now) => transaction(() async {
    final local = now.toLocal();
    final day = localDayKey(local);
    final start = keyDate(day);
    final tomorrow = DateTime(local.year, local.month, local.day + 1);
    final end = tomorrow.subtract(const Duration(microseconds: 1));
    final scheduledToday = await tasksForRange(start, end);
    final completionRows =
        await (select(taskCompletionRecords)..where(
              (row) =>
                  row.scheduledDay.equals(day) | row.completedDay.equals(day),
            ))
            .get();
    final completed = <TaskOccurrenceKey>{};
    final extra = <TaskOccurrenceKey>{};
    for (final mark in completionRows) {
      final key = _completionFromRow(mark).key;
      if (mark.scheduledDay == day) {
        completed.add(key);
      } else if (mark.completedDay == day) {
        extra.add(key);
      }
    }
    // Legacy standalone rows retain the actual date. An archived or advanced
    // repeating row does not convey which older occurrence was completed.
    final known = selectOnly(taskCompletionRecords)
      ..addColumns([taskCompletionRecords.taskId])
      ..where(taskCompletionRecords.taskId.equalsExp(taskRecords.id));
    final legacyExtra =
        await (select(taskRecords)..where(
              (row) =>
                  row.status.equals(TaskStatus.completed.name) &
                  row.isArchived.equals(false) &
                  row.completedAt.isBiggerOrEqualValue(start) &
                  row.completedAt.isSmallerThanValue(tomorrow) &
                  (row.dueAt.isSmallerThanValue(start) |
                      row.dueAt.isBiggerOrEqualValue(tomorrow)) &
                  notExistsQuery(known),
            ))
            .get();
    for (final row in legacyExtra) {
      extra.add(occurrenceKey(_taskFromRow(row)));
    }
    final pending = <TaskOccurrenceKey>{};
    const recurrence = RecurrenceService();
    Task? next;
    for (final task in scheduledToday) {
      if (task.status == TaskStatus.archived || task.isArchived) continue;
      if (task.status == TaskStatus.completed) {
        final key = occurrenceKey(task);
        if (localDayKey(task.dueDate) == day && !completed.contains(key)) {
          final tracked =
              await (selectOnly(taskCompletionRecords)
                    ..addColumns([taskCompletionRecords.taskId])
                    ..where(taskCompletionRecords.taskId.equals(task.id))
                    ..limit(1))
                  .getSingleOrNull();
          if (tracked == null) completed.add(key);
        }
        continue;
      }
      final occurs =
          task.recurrenceRule.isEnabled &&
              task.recurrenceRule.type != RecurrenceType.none
          ? recurrence.occurrencesInRange(task: task, from: start, to: end)
          : [task.dueDateTime];
      for (final slot in occurs) {
        final key = (
          taskId: task.id,
          day: day,
          minute: slot.hour * 60 + slot.minute,
        );
        if (localDayKey(slot) != day ||
            completed.contains(key) ||
            !pending.add(key)) {
          continue;
        }
        if (!slot.isBefore(now) &&
            (next == null || slot.isBefore(next.dueDateTime))) {
          next = task.copyWith(
            dueDate: start,
            dueTime: TimeOfDay.fromDateTime(slot),
          );
        }
      }
    }
    pending.removeAll(completed);
    return TaskDailySummary(
      completed: completed.length,
      remaining: pending.length,
      extraCompleted: extra.length,
      dayKey: day,
      nextTask: next,
      overdue: await _count(
        taskRecords.isArchived.equals(false) &
            taskRecords.status.isNotIn([
              TaskStatus.completed.name,
              TaskStatus.archived.name,
            ]) &
            taskRecords.dueAt.isSmallerThanValue(start),
      ),
    );
  });

  Future<Task?> taskById(String taskId) async {
    final row = await (select(
      taskRecords,
    )..where((item) => item.id.equals(taskId))).getSingleOrNull();
    return row == null ? null : _taskFromRow(row);
  }

  Future<int> taskCount() async {
    final count = taskRecords.id.count();
    final row = await (selectOnly(
      taskRecords,
    )..addColumns(<Expression<Object>>[count])).getSingle();
    return row.read(count) ?? 0;
  }

  Future<void> deleteTask(String taskId) {
    return transaction(() async {
      await (delete(
        notificationScheduleRecords,
      )..where((row) => row.taskId.equals(taskId))).go();
      await (delete(
        reminderRecords,
      )..where((row) => row.taskId.equals(taskId))).go();
      await (delete(
        taskCompletionRecords,
      )..where((row) => row.taskId.equals(taskId))).go();
      await (delete(taskRecords)..where((row) => row.id.equals(taskId))).go();
    });
  }

  Future<void> deleteCompletedTasks() {
    return transaction(() async {
      final completedIds =
          await (selectOnly(taskRecords)
                ..addColumns(<Expression<Object>>[taskRecords.id])
                ..where(
                  taskRecords.status.equals(TaskStatus.completed.name) |
                      taskRecords.status.equals(TaskStatus.archived.name) |
                      taskRecords.isArchived.equals(true),
                ))
              .map((row) => row.read(taskRecords.id)!)
              .get();
      if (completedIds.isEmpty) {
        return;
      }
      await (delete(
        notificationScheduleRecords,
      )..where((row) => row.taskId.isIn(completedIds))).go();
      await (delete(
        reminderRecords,
      )..where((row) => row.taskId.isIn(completedIds))).go();
      await (delete(
        taskRecords,
      )..where((row) => row.id.isIn(completedIds))).go();
    });
  }

  Future<String?> metadata(String key) async {
    final row = await (select(
      metadataRecords,
    )..where((item) => item.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setMetadata(String key, String value) {
    return into(metadataRecords).insertOnConflictUpdate(
      MetadataRecordsCompanion.insert(key: key, value: value),
    );
  }

  Future<void> clearSchedule() => delete(notificationScheduleRecords).go();

  Future<List<NotificationScheduleRecord>> notificationSchedule() {
    return (select(notificationScheduleRecords)
          ..orderBy(<OrderingTerm Function(NotificationScheduleRecords)>[
            (row) => OrderingTerm.asc(row.scheduledAt),
          ]))
        .get();
  }

  Future<void> replaceNotificationSchedule(
    List<NotificationScheduleRecordsCompanion> rows,
  ) {
    return transaction(() async {
      await delete(notificationScheduleRecords).go();
      if (rows.isNotEmpty) {
        await batch((batch) {
          batch.insertAll(
            notificationScheduleRecords,
            rows,
            mode: InsertMode.insertOrReplace,
          );
        });
      }
    });
  }

  Future<int> _count(Expression<bool> predicate) async {
    final count = taskRecords.id.count();
    final row =
        await (selectOnly(taskRecords)
              ..addColumns(<Expression<Object>>[count])
              ..where(predicate))
            .getSingle();
    return row.read(count) ?? 0;
  }

  TaskRecordsCompanion _taskCompanion(Task task) {
    return TaskRecordsCompanion.insert(
      id: task.id,
      payload: jsonEncode(task.toJson()),
      createdAt: task.createdAt,
      dueAt: task.dueDateTime,
      completedAt: Value<DateTime?>(task.completedAt),
      status: task.status.name,
      isArchived: Value<bool>(task.isArchived),
      hasRecurrence: Value<bool>(
        task.recurrenceRule.isEnabled &&
            task.recurrenceRule.type != RecurrenceType.none,
      ),
      recurrenceEnd: Value<DateTime?>(task.recurrenceRule.endDate),
    );
  }

  Task _taskFromRow(TaskRecord row) {
    return Task.fromJson(
      Map<String, dynamic>.from(jsonDecode(row.payload) as Map),
    );
  }
}

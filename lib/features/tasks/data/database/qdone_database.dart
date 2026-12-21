import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/task_calendar_service.dart';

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

class TaskSubtaskRecords extends Table {
  TextColumn get id => text()();
  TextColumn get taskId => text()();
  TextColumn get title => text()();
  IntColumn get position => integer()();
  BoolColumn get isCompleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get completedAt => dateTime().nullable()();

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

@DriftDatabase(
  tables: <Type>[
    TaskRecords,
    ReminderRecords,
    TaskSubtaskRecords,
    NotificationScheduleRecords,
    MetadataRecords,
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
  int get schemaVersion => 3;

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
        'CREATE INDEX IF NOT EXISTS idx_subtasks_task_position '
        'ON task_subtask_records (task_id, position)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_schedule_time '
        'ON notification_schedule_records (scheduled_at)',
      );
      await _createCompletionEventStore();
    },
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.createTable(taskSubtaskRecords);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_subtasks_task_position '
          'ON task_subtask_records (task_id, position)',
        );
      }
      if (from < 3) {
        await _createCompletionEventStore();
        await customStatement(
          '''
          INSERT OR IGNORE INTO task_completion_events (
            id,
            task_id,
            scheduled_for,
            completed_at,
            was_recurring
          )
          SELECT
            id || '@' || completed_at,
            id,
            due_at,
            completed_at,
            has_recurrence
          FROM task_records
          WHERE completed_at IS NOT NULL
            AND is_archived = 0
            AND status != ?
          ''',
          <Object?>[TaskStatus.archived.name],
        );
      }
    },
  );

  Future<void> upsertTask(Task task) {
    return transaction(() async {
      final previous = await (select(
        taskRecords,
      )..where((row) => row.id.equals(task.id))).getSingleOrNull();
      await into(taskRecords).insertOnConflictUpdate(_taskCompanion(task));
      await _syncCompletionEvent(previous: previous, task: task);
      await (delete(
        reminderRecords,
      )..where((row) => row.taskId.equals(task.id))).go();
      await (delete(
        taskSubtaskRecords,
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
      await _insertSubtasks(task);
    });
  }

  Future<void> replaceTasks(List<Task> tasks) {
    return transaction(() async {
      await delete(notificationScheduleRecords).go();
      await delete(reminderRecords).go();
      await delete(taskSubtaskRecords).go();
      await delete(taskRecords).go();
      await customStatement('DELETE FROM task_completion_events');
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
        batch.insertAll(
          taskSubtaskRecords,
          tasks.expand(_subtaskCompanions).toList(),
          mode: InsertMode.insertOrReplace,
        );
      });
      for (final task in tasks) {
        await _syncCompletionEvent(previous: null, task: task);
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
    return _hydrateTasks(rows);
  }

  Future<TaskPage> taskPage({
    required TaskSectionKind section,
    required DateTime now,
    TaskPageCursor? cursor,
    int limit = TaskRepository.defaultPageSize,
  }) async {
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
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
              taskRecords.dueAt.isSmallerOrEqualValue(todayEnd),
        );
        break;
      case TaskSectionKind.future:
        query.where(
          (_) => active & taskRecords.dueAt.isBiggerThanValue(todayEnd),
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
    final tasks = await _hydrateTasks(visible.toList());
    final last = visible.isEmpty ? null : visible.last;
    return TaskPage(
      tasks: tasks,
      nextCursor: hasMore && last != null
          ? TaskPageCursor(sortAt: last.dueAt, id: last.id)
          : null,
    );
  }

  Future<TaskCounts> counts(DateTime now) async {
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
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
            taskRecords.dueAt.isSmallerOrEqualValue(todayEnd),
      ),
      future: await _count(
        active & taskRecords.dueAt.isBiggerThanValue(todayEnd),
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
    return _hydrateTasks(rows);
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
    final tasks = rows
        .map(
          (row) => Task.fromJson(
            Map<String, dynamic>.from(
              jsonDecode(row.read<String>('payload')) as Map,
            ),
          ),
        )
        .toList();
    return _hydrateTaskValues(tasks);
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
    return _hydrateTasks(rows);
  }

  Future<List<Task>> completedOnDay(DateTime day, {int limit = 20}) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day, 23, 59, 59, 999);
    final rows =
        await (select(taskRecords)
              ..where(
                (_) =>
                    taskRecords.isArchived.equals(false) &
                    taskRecords.completedAt.isBetweenValues(start, end),
              )
              ..orderBy(<OrderingTerm Function(TaskRecords)>[
                (row) => OrderingTerm.desc(row.completedAt),
                (row) => OrderingTerm.asc(row.dueAt),
              ])
              ..limit(limit))
            .get();
    return _hydrateTasks(rows);
  }

  Future<TaskDailySummary> dailySummary(DateTime now) async {
    final start = DateTime(now.year, now.month, now.day);
    final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
    final candidates = await tasksForRange(start, end);
    final plannedTasks = const TaskCalendarService().tasksForDay(
      candidates,
      now,
    );
    final completionRows = await customSelect(
      '''
      SELECT task_id, scheduled_for
      FROM task_completion_events
      WHERE completed_at BETWEEN ? AND ?
      ORDER BY completed_at ASC
      ''',
      variables: <Variable<Object>>[
        Variable<DateTime>(start),
        Variable<DateTime>(end),
      ],
    ).get();
    final plannedKeys = plannedTasks
        .map((task) => _occurrenceKey(task.id, task.dueDateTime))
        .toSet();
    var completedPlanned = 0;
    for (final row in completionRows) {
      final scheduledFor = _dateTimeFromStoredValue(
        row.read<int>('scheduled_for'),
      );
      final key = _occurrenceKey(row.read<String>('task_id'), scheduledFor);
      if (!scheduledFor.isBefore(start) && !scheduledFor.isAfter(end)) {
        plannedKeys.add(key);
        completedPlanned++;
      }
    }
    final nextRow =
        await (select(taskRecords)
              ..where(
                (_) =>
                    taskRecords.isArchived.equals(false) &
                    taskRecords.status.isNotIn(<String>[
                      TaskStatus.completed.name,
                      TaskStatus.archived.name,
                    ]) &
                    taskRecords.dueAt.isBiggerThanValue(now),
              )
              ..orderBy(<OrderingTerm Function(TaskRecords)>[
                (row) => OrderingTerm.asc(row.dueAt),
              ])
              ..limit(1))
            .getSingleOrNull();
    return TaskDailySummary(
      completed: completionRows.length,
      remaining: plannedKeys.length > completedPlanned
          ? plannedKeys.length - completedPlanned
          : 0,
      planned: plannedKeys.length,
      overdue: await _count(
        taskRecords.isArchived.equals(false) &
            taskRecords.status.isNotIn(<String>[
              TaskStatus.completed.name,
              TaskStatus.archived.name,
            ]) &
            taskRecords.dueAt.isSmallerThanValue(start),
      ),
      nextTask: nextRow == null
          ? null
          : (await _hydrateTasks(<TaskRecord>[nextRow])).single,
    );
  }

  Future<Task?> taskById(String taskId) async {
    final row = await (select(
      taskRecords,
    )..where((item) => item.id.equals(taskId))).getSingleOrNull();
    return row == null ? null : (await _hydrateTasks(<TaskRecord>[row])).single;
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
      await customStatement(
        'DELETE FROM task_completion_events WHERE task_id = ?',
        <Object?>[taskId],
      );
      await (delete(
        notificationScheduleRecords,
      )..where((row) => row.taskId.equals(taskId))).go();
      await (delete(
        reminderRecords,
      )..where((row) => row.taskId.equals(taskId))).go();
      await (delete(
        taskSubtaskRecords,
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
      await customStatement(
        'DELETE FROM task_completion_events '
        'WHERE task_id IN (${List.filled(completedIds.length, '?').join(',')})',
        completedIds,
      );
      await (delete(
        notificationScheduleRecords,
      )..where((row) => row.taskId.isIn(completedIds))).go();
      await (delete(
        reminderRecords,
      )..where((row) => row.taskId.isIn(completedIds))).go();
      await (delete(
        taskSubtaskRecords,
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

  Future<void> _createCompletionEventStore() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS task_completion_events (
        id TEXT NOT NULL PRIMARY KEY,
        task_id TEXT NOT NULL,
        scheduled_for INTEGER NOT NULL,
        completed_at INTEGER NOT NULL,
        was_recurring INTEGER NOT NULL DEFAULT 0
      )
      ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_completion_events_completed '
      'ON task_completion_events (completed_at, task_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_completion_events_task '
      'ON task_completion_events (task_id, completed_at)',
    );
  }

  Future<void> _syncCompletionEvent({
    required TaskRecord? previous,
    required Task task,
  }) async {
    final previousCompletedAt = previous?.completedAt;
    final completedAt = task.completedAt;
    if (previousCompletedAt != null &&
        (completedAt == null || previousCompletedAt != completedAt)) {
      await customStatement(
        'DELETE FROM task_completion_events WHERE id = ?',
        <Object?>[_completionEventId(task.id, previousCompletedAt)],
      );
    }
    if (completedAt == null ||
        task.isArchived ||
        task.status == TaskStatus.archived ||
        previousCompletedAt == completedAt) {
      return;
    }
    final scheduledFor = previous?.dueAt ?? task.dueDateTime;
    await customInsert(
      '''
      INSERT OR REPLACE INTO task_completion_events (
        id,
        task_id,
        scheduled_for,
        completed_at,
        was_recurring
      ) VALUES (?, ?, ?, ?, ?)
      ''',
      variables: <Variable<Object>>[
        Variable<String>(_completionEventId(task.id, completedAt)),
        Variable<String>(task.id),
        Variable<DateTime>(scheduledFor),
        Variable<DateTime>(completedAt),
        Variable<int>(
          task.recurrenceRule.isEnabled &&
                  task.recurrenceRule.type != RecurrenceType.none
              ? 1
              : 0,
        ),
      ],
    );
  }

  String _completionEventId(String taskId, DateTime completedAt) {
    return '$taskId@${completedAt.microsecondsSinceEpoch}';
  }

  String _occurrenceKey(String taskId, DateTime scheduledFor) {
    return '$taskId@${scheduledFor.microsecondsSinceEpoch}';
  }

  DateTime _dateTimeFromStoredValue(int value) {
    final magnitude = value.abs();
    if (magnitude >= 100000000000000) {
      return DateTime.fromMicrosecondsSinceEpoch(value);
    }
    if (magnitude >= 100000000000) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return DateTime.fromMillisecondsSinceEpoch(value * 1000);
  }

  TaskRecordsCompanion _taskCompanion(Task task) {
    final payload = task.toJson()..remove('subtasks');
    return TaskRecordsCompanion.insert(
      id: task.id,
      payload: jsonEncode(payload),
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

  Future<List<Task>> _hydrateTasks(List<TaskRecord> rows) {
    return _hydrateTaskValues(rows.map(_taskFromRow).toList());
  }

  Future<List<Task>> _hydrateTaskValues(List<Task> tasks) async {
    if (tasks.isEmpty) {
      return tasks;
    }
    final taskIds = tasks.map((task) => task.id).toList();
    final rows =
        await (select(taskSubtaskRecords)
              ..where((row) => row.taskId.isIn(taskIds))
              ..orderBy(<OrderingTerm Function(TaskSubtaskRecords)>[
                (row) => OrderingTerm.asc(row.taskId),
                (row) => OrderingTerm.asc(row.position),
              ]))
            .get();
    final grouped = <String, List<TaskSubtask>>{};
    for (final row in rows) {
      grouped
          .putIfAbsent(row.taskId, () => <TaskSubtask>[])
          .add(
            TaskSubtask(
              id: row.id,
              title: row.title,
              isCompleted: row.isCompleted,
              completedAt: row.completedAt,
            ),
          );
    }
    return tasks
        .map((task) => task.copyWith(subtasks: grouped[task.id] ?? const []))
        .toList();
  }

  Future<void> _insertSubtasks(Task task) async {
    final rows = _subtaskCompanions(task).toList();
    if (rows.isEmpty) {
      return;
    }
    await batch((batch) {
      batch.insertAll(
        taskSubtaskRecords,
        rows,
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  Iterable<TaskSubtaskRecordsCompanion> _subtaskCompanions(Task task) sync* {
    for (var index = 0; index < task.subtasks.length; index++) {
      final subtask = task.subtasks[index];
      yield TaskSubtaskRecordsCompanion.insert(
        id: subtask.id,
        taskId: task.id,
        title: subtask.title,
        position: index,
        isCompleted: Value<bool>(subtask.isCompleted),
        completedAt: Value<DateTime?>(subtask.completedAt),
      );
    }
  }
}

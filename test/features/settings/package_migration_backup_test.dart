import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/settings/domain/qdone_backup.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';

void main() {
  test(
    'old production v4 export restores into isolated new installation',
    () async {
      final oldDb = QDoneDatabase(NativeDatabase.memory());
      final newDb = QDoneDatabase(NativeDatabase.memory());
      addTearDown(oldDb.close);
      addTearDown(newDb.close);
      final task = Task(
        id: 'legacy-id',
        title: 'Проверить стенд',
        description: 'Сохранить результат',
        createdAt: DateTime(2026, 12, 25),
        dueDate: DateTime(2026, 12, 29),
        dueTime: const TimeOfDay(hour: 16, minute: 47),
        priority: TaskPriority.high,
        energyLevel: EnergyLevel.low,
        category: const TaskCategory(
          id: 'lab',
          name: 'Лаборатория',
          colorValue: 123456,
        ),
        recurrenceRule: RecurrenceRule(
          type: RecurrenceType.custom,
          interval: 2,
          startDate: DateTime(2026, 12, 25),
          endDate: DateTime(2026, 12, 31),
          timesOfDay: const [
            TimeOfDay(hour: 16, minute: 47),
            TimeOfDay(hour: 20, minute: 15),
          ],
          isEnabled: true,
        ),
        reminders: [
          Reminder(
            id: 'r1',
            taskId: 'legacy-id',
            dateTime: DateTime(2026, 12, 29, 16, 17),
          ),
          Reminder(
            id: 'r2',
            taskId: 'legacy-id',
            dateTime: DateTime(2026, 12, 29, 16, 42),
            isEnabled: false,
          ),
        ],
        subtasks: [
          TaskSubtask(
            id: 'checked',
            title: 'Измерить',
            done: true,
            completedAt: DateTime(2026, 12, 27),
          ),
          const TaskSubtask(id: 'open', title: 'Упаковать'),
        ],
      );
      final archived = task.copyWith(
        id: 'archive',
        title: 'Архив',
        isArchived: true,
        status: TaskStatus.archived,
        reminders: const [],
        subtasks: const [],
      );
      final history = TaskOccurrenceCompletion(
        id: 'done-slot',
        key: (taskId: task.id, day: 20261227, minute: 1007),
        completedAt: DateTime.utc(2026, 12, 27, 15, 17, 10),
        completedDay: 20261227,
      );
      await oldDb.replaceTasks([task, archived], completions: [history]);
      const settings = UserSettings(
        dockStyle: DockStyle.frost,
        startupPage: StartupPage.calendar,
        widgetTaskLimit: 37,
        defaultReminderMinutes: 45,
        startupUseCustomBackground: true,
        startupBackgroundPaths: ['/old/private/path.jpg'],
        selectedStartupBackgroundPath: '/old/private/path.jpg',
      );
      final oldTasks = await oldDb.allTasks();
      // Existing v4 contract is application-ID independent and portable.
      final raw = QDoneBackup.encode(
        tasks: oldTasks,
        settings: settings,
        completions: [history],
      );
      expect(jsonDecode(raw)['schemaVersion'], 4);
      final imported = QDoneBackup.decode(raw);
      expect(await newDb.allTasks(), isEmpty);
      await newDb.replaceTasks(
        imported.tasks,
        completions: imported.completions,
      );
      final saved = {for (final t in await newDb.allTasks()) t.id: t.toJson()};
      expect(saved, {for (final t in oldTasks) t.id: t.toJson()});
      expect(imported.completions.single.toJson(), history.toJson());
      expect((await newDb.allCompletions()).single.toJson(), history.toJson());
      expect((await oldDb.allCompletions()).single.toJson(), history.toJson());
      final newSettings = imported.settingsFor(const UserSettings());
      expect(newSettings.startupPage, StartupPage.calendar);
      expect(newSettings.dockStyle, DockStyle.frost);
      expect(newSettings.widgetTaskLimit, 37);
      expect(newSettings.defaultReminderMinutes, 45);
      expect(newSettings.startupBackgroundPaths, isEmpty);
      expect(newSettings.startupUseCustomBackground, false);
      expect(saved['legacy-id']!['subtasks'], hasLength(2));
      expect(saved['legacy-id']!['reminders'], hasLength(2));
      // Export did not delete or mutate the source installation.
      expect(
        (await oldDb.allTasks()).map((t) => t.toJson()),
        oldTasks.map((t) => t.toJson()),
      );
    },
  );
}

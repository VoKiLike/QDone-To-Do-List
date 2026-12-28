import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/features/settings/data/local_settings_repository.dart';
import 'package:qdone/features/settings/data/settings_local_data_source.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'planner takes a bounded queue of actual minute occurrences without producing the remaining month',
    () async {
      final db = QDoneDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      final now = DateTime.now();
      final due = DateTime(now.year - 2, 1, 1, 8);
      await repo.upsert(
        Task(
          id: 'minute',
          title: 'Проверить перерыв',
          createdAt: due,
          dueDate: due,
          dueTime: const TimeOfDay(hour: 8, minute: 0),
          category: const TaskCategory(
            id: 'personal',
            name: 'Личное',
            colorValue: 0xff000000,
          ),
          recurrenceRule: const RecurrenceRule(
            type: RecurrenceType.custom,
            intervalUnit: RecurrenceIntervalUnit.minutes,
            timesOfDay: [TimeOfDay(hour: 8, minute: 0)],
            isEnabled: true,
          ),
          reminders: [Reminder(id: 'due', taskId: 'minute', dateTime: due)],
        ),
      );
      final notifications = _CapturingNotifications();
      final recurrence = _CountingRecurrence();
      final planner = NotificationScheduler(
        notificationService: notifications,
        taskRepository: repo,
        settingsRepository: LocalSettingsRepository(
          SettingsLocalDataSource(prefs),
        ),
        database: db,
        recurrenceService: recurrence,
      );
      final status = await planner.reconcile();
      final slots = notifications.slots;
      expect(
        status.scheduledCount,
        NotificationScheduler.maxNotificationsPerTask,
      );
      expect(recurrence.count, slots.length);
      expect(slots.first.isBefore(now), isFalse);
      for (var i = 1; i < slots.length; i++) {
        expect(slots[i].difference(slots[i - 1]), const Duration(minutes: 1));
      }
      expect(await db.notificationSchedule(), hasLength(slots.length));
    },
  );
}

class _CountingRecurrence extends RecurrenceService {
  int count = 0;
  @override
  Iterable<DateTime> occurrencesInRange({
    required Task task,
    required DateTime from,
    required DateTime to,
  }) sync* {
    for (final item in super.occurrencesInRange(
      task: task,
      from: from,
      to: to,
    )) {
      count++;
      if (count > NotificationScheduler.maxNotificationsPerTask) {
        fail('The planner expanded occurrences after reaching its budget');
      }
      yield item;
    }
  }
}

class _CapturingNotifications extends Fake implements NotificationService {
  final slots = <DateTime>[];
  @override
  Future<T> withScheduleLease<T>(Future<T> Function() work) => work();
  @override
  Future<void> setRefillHint(DateTime? nextGap) async {}
  @override
  Future<void> ensureInitialized() async {}
  @override
  Future<NotificationCapabilityStatus> capabilityStatus() async =>
      const NotificationCapabilityStatus(
        notificationsEnabled: true,
        exactAlarmsEnabled: true,
      );
  @override
  Future<List<PendingNotificationRequest>> pendingRequests() async => [];
  @override
  Future<void> cancelAllPendingNotifications() async {}
  @override
  Future<void> schedule(NotificationDelivery delivery) async {
    slots.add(delivery.scheduledAt);
  }
}

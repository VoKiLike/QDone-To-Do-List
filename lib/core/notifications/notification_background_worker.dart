import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/features/settings/data/local_settings_repository.dart';
import 'package:qdone/features/settings/data/settings_local_data_source.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

const String qdoneNotificationWorkerName =
    'qdone.notification_schedule.reconcile';
const String qdoneNotificationWorkerUniqueName =
    'qdone.notification_schedule.periodic';
const String qdoneNotificationFiredWorkerUniqueName =
    'qdone.notification_schedule.fired';

@pragma('vm:entry-point')
void qdoneNotificationCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    if (taskName != qdoneNotificationWorkerName) {
      return true;
    }
    final afterFire = inputData?['refillSource'] == 'postFire';
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    final preferences = await SharedPreferences.getInstance();
    final database = QDoneDatabase.defaults();
    try {
      final taskRepository = LocalTaskRepository(
        database,
        TaskLocalDataSource(preferences),
      );
      final scheduler = NotificationScheduler(
        notificationService: NotificationService(
          FlutterLocalNotificationsPlugin(),
        ),
        taskRepository: taskRepository,
        settingsRepository: LocalSettingsRepository(
          SettingsLocalDataSource(preferences),
        ),
        database: database,
        adjustRefill: const NotificationBackgroundWorker().setCadence,
        // Existing future PendingIntents are known from the just-fired native
        // ledger. Install only missing/changed entries. Boot/periodic workers
        // still re-arm the whole future ledger to repair OS loss.
        rearmOnFirstPass: !afterFire,
      );
      final status = await scheduler.reconcile();
      // Workmanager maps false to Android's backoff/retry. Do not retry
      // merely because the user disabled notifications or denied permission.
      // Event-triggered optimization has a bounded single attempt. The
      // periodic watchdog remains responsible for retry/backoff on rejection.
      return afterFire || status.failedCount == 0;
    } catch (_) {
      return afterFire;
    } finally {
      await database.close();
    }
  });
}

class NotificationBackgroundWorker {
  const NotificationBackgroundWorker();

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialize() async {
    if (!isSupported) {
      return;
    }
    await Workmanager().initialize(qdoneNotificationCallbackDispatcher);
  }

  Future<void> setCadence(Duration cadence) async {
    if (!isSupported) return;
    await _register(cadence, ExistingPeriodicWorkPolicy.update);
  }

  Future<void> configure({required bool enabled}) async {
    if (!isSupported) {
      return;
    }
    if (!enabled) {
      await Workmanager().cancelByUniqueName(qdoneNotificationWorkerUniqueName);
      await Workmanager().cancelByUniqueName(
        qdoneNotificationFiredWorkerUniqueName,
      );
      return;
    }
    // A cold start must not overwrite an existing dense-queue cadence.
    await _register(const Duration(hours: 12), ExistingPeriodicWorkPolicy.keep);
  }

  Future<void> _register(
    Duration frequency,
    ExistingPeriodicWorkPolicy policy,
  ) async {
    await Workmanager().registerPeriodicTask(
      qdoneNotificationWorkerUniqueName,
      qdoneNotificationWorkerName,
      frequency: frequency,
      existingWorkPolicy: policy,
      constraints: Constraints(networkType: NetworkType.notRequired),
    );
  }
}

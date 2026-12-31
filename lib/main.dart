import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/qdone_app.dart';
import 'package:qdone/core/notifications/notification_background_worker.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/features/home_widget/data/home_widget_sync_service.dart';
import 'package:qdone/features/assistant/presentation/voice_widget_popup.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/home_widget/data/widget_commit_signal.dart';
import 'package:qdone/features/settings/data/local_settings_repository.dart';
import 'package:qdone/features/settings/data/settings_local_data_source.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/services/task_mutation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

@pragma('vm:entry-point')
void qdoneVoicePopupMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceWidgetPopupApp());
}

@pragma('vm:entry-point')
Future<void> qdoneWidgetCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (uri == null || uri.scheme != 'qdone' || uri.host != 'toggle') return;

  final preferences = await SharedPreferences.getInstance();
  // home_widget can retain its headless engine between taps. Read the actual
  // settings file, not that isolate's previous slider/filter/theme values.
  await preferences.reload();
  final database = QDoneDatabase.defaults();
  final taskRepository = LocalTaskRepository(
    database,
    TaskLocalDataSource(preferences),
  );
  final settingsRepository = LocalSettingsRepository(
    SettingsLocalDataSource(preferences),
  );
  final notificationService = NotificationService(
    FlutterLocalNotificationsPlugin(),
  );
  try {
    final scheduler = NotificationScheduler(
      notificationService: notificationService,
      taskRepository: taskRepository,
      settingsRepository: settingsRepository,
      database: database,
    );
    var published = false;
    Future<void> refresh(DateTime asOf) async {
      if (published) return;
      await _widgetPublishQueue.run(() async {
        const service = HomeWidgetSyncService();
        await service.publishSnapshot(
          await service.buildRollingSnapshot(
            taskRepository: taskRepository,
            settings: await settingsRepository.read(),
            asOf: asOf,
          ),
        );
      });
      published = true;
      _trace('widget snapshot redraw requested');
    }

    Future<void> committed() async {
      _trace('widget sqlite committed');
      WidgetCommitSignal.notify();
      await refresh(DateTime.now());
    }

    _trace('widget callback received');
    await WidgetStorageContract.handleToggle(
      uri: uri,
      toggle: (id) async {
        final task = await taskRepository.getById(id);
        if (task == null || task.isArchived) return;
        final expectedDue = uri.queryParameters['due'];
        final expectedState = uri.queryParameters['done'];
        if (expectedDue != WidgetStorageContract.dueKey(task.dueDateTime) ||
            expectedState != (task.isCompleted ? '1' : '0')) {
          return;
        }
        final mutations = TaskMutationService(
          repository: taskRepository,
          notificationScheduler: scheduler,
        );
        // A second queued press must never invert the first press. Operations
        // are tied to the presented occurrence instead of re-reading a new one.
        if (task.isCompleted) {
          await mutations.restore(
            task,
            awaitReminders: true,
            currentOccurrenceOnly: true,
            onCommitted: committed,
          );
        } else {
          await mutations.complete(
            task,
            awaitReminders: true,
            currentOccurrenceOnly: true,
            onCommitted: committed,
          );
        }
      },
      refresh: refresh,
    );
  } finally {
    await database.close();
  }
}

// Do not let an older headless snapshot finish writing after a newer tap.
final _widgetPublishQueue = WidgetPublishQueue();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Explicit on older Android/EMUI; Android 15+ already enforces this for
  // modern targets. Keep the system clock and gesture controls visible.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const <String>[
      'Orbitron',
    ], await rootBundle.loadString('assets/fonts/OFL-Orbitron.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Onest',
    ], await rootBundle.loadString('assets/fonts/OFL-Onest.txt'));
    yield LicenseEntryWithLineBreaks(
      const ['QDone Russian imperative forms (Wiktionary / Kaikki)'],
      '${await rootBundle.loadString("assets/linguistics/NOTICE.md")}\n\n${await rootBundle.loadString("assets/linguistics/CC-BY-SA-4.0.txt")}',
    );
  });
  final preferences = await SharedPreferences.getInstance();
  final notificationService = NotificationService(
    FlutterLocalNotificationsPlugin(),
  );

  // SharedPreferences has already loaded. Resolve only the normal launcher
  // fallback before mounting the router; never replay it on resume.
  final settingsRepository = LocalSettingsRepository(
    SettingsLocalDataSource(preferences),
  );
  final startupSettings = await settingsRepository.read();
  runApp(
    ProviderScope(
      overrides: <Override>[
        sharedPreferencesProvider.overrideWithValue(preferences),
        settingsRepositoryProvider.overrideWithValue(settingsRepository),
        notificationServiceProvider.overrideWithValue(notificationService),
      ],
      child: QDoneApp(router: createAppRouter(startupSettings.startupPage)),
    ),
  );

  unawaited(
    HomeWidget.registerInteractivityCallback(qdoneWidgetCallback)
        .then((_) => _trace('home widget callback registered'))
        .catchError((_) => false),
  );

  WidgetsBinding.instance.addPostFrameCallback((_) {
    _trace('first frame');
    unawaited(_configureNotificationWorker(preferences));
    Timer(const Duration(seconds: 2), () {
      unawaited(notificationService.ensureInitialized().catchError((_) {}));
    });
  });
}

// Opening a local task list must not wait on Android background registration.
Future<void> _configureNotificationWorker(SharedPreferences preferences) async {
  const worker = NotificationBackgroundWorker();
  try {
    await worker.initialize();
    final settings = await LocalSettingsRepository(
      SettingsLocalDataSource(preferences),
    ).read();
    await worker.configure(enabled: settings.notificationsEnabled);
  } catch (error, stack) {
    developer.log(
      'Background registration unavailable at startup',
      name: 'qdone.startup',
      error: error,
      stackTrace: stack,
    );
  }
}

void _trace(String name) {
  if (kDebugMode || kProfileMode) {
    developer.Timeline.instantSync('qdone.$name');
  }
}

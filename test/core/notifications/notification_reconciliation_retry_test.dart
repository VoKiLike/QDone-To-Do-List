import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/task_mutation_service.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QDoneDatabase database;
  late LocalTaskRepository repository;
  late _AndroidAlarms alarms;
  late NotificationScheduler scheduler;
  late TaskMutationService mutations;
  late DateTime clock;
  late List<Duration> cadences;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    database = QDoneDatabase(NativeDatabase.memory());
    repository = LocalTaskRepository(database, TaskLocalDataSource(prefs));
    alarms = _AndroidAlarms();
    clock = DateTime.now();
    cadences = [];
    scheduler = NotificationScheduler(
      notificationService: alarms,
      taskRepository: repository,
      settingsRepository: LocalSettingsRepository(
        SettingsLocalDataSource(prefs),
      ),
      database: database,
      clock: () => clock,
      adjustRefill: (frequency) async => cadences.add(frequency),
    );
    mutations = TaskMutationService(
      repository: repository,
      notificationScheduler: scheduler,
    );
  });

  tearDown(() => database.close());

  Future<void> add(
    String title, {
    TaskPriority priority = TaskPriority.medium,
  }) {
    final due = DateTime.now().add(const Duration(days: 1));
    return mutations.addTask(
      title: title,
      dueDate: DateTime(due.year, due.month, due.day),
      dueTime: TimeOfDay.fromDateTime(due),
      reminderTimes: [due],
      priority: priority,
    );
  }

  DateTime minuteFromNow(Duration delay) {
    final t = DateTime.now().add(delay);
    return DateTime(t.year, t.month, t.day, t.hour, t.minute);
  }

  test(
    'a lead inside the horizon is installed even when its repeat is outside',
    () async {
      final due = minuteFromNow(const Duration(days: 31));
      final alert = due.subtract(const Duration(days: 2));
      await mutations.addTask(
        title: 'Напомнить заранее',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.weekly,
          isEnabled: true,
        ),
        reminderTimes: [alert],
      );
      expect(alarms.pending.values.map((n) => n.scheduledAt), [alert]);
      expect((await database.notificationSchedule()).single.scheduledAt, alert);
    },
  );

  test(
    'different leads interleave, including a fifth hourly repeat without relaunch',
    () async {
      final due = minuteFromNow(const Duration(hours: 6));
      await mutations.addTask(
        title: 'Часовой повтор',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.custom,
          intervalUnit: RecurrenceIntervalUnit.hours,
          isEnabled: true,
        ),
        reminderTimes: [due.subtract(const Duration(minutes: 130)), due],
      );
      final times = alarms.pending.values.map((n) => n.scheduledAt).toList()
        ..sort();
      expect(times.take(5), [
        due.subtract(const Duration(minutes: 130)),
        due.subtract(const Duration(minutes: 70)),
        due.subtract(const Duration(minutes: 10)),
        due,
        due.add(const Duration(minutes: 50)),
      ]);
      expect(await database.notificationSchedule(), hasLength(48));
    },
  );

  test(
    'an independent morning reminder survives a dense overnight repeat even if no worker runs',
    () async {
      final start = minuteFromNow(const Duration(minutes: 5));
      final nextDay = start.add(const Duration(days: 1));
      // Inside the next 24 hours, but outside the first 48 minute slots.
      final morning = start.add(const Duration(hours: 9));
      await mutations.addTask(
        title: 'Плотный повтор',
        dueDate: start,
        dueTime: TimeOfDay.fromDateTime(start),
        reminderTimes: [start],
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.custom,
          intervalUnit: RecurrenceIntervalUnit.minutes,
          isEnabled: true,
        ),
      );
      await mutations.addTask(
        title: 'Утренний план',
        dueDate: morning,
        dueTime: TimeOfDay.fromDateTime(morning),
        reminderTimes: [morning],
      );
      expect(alarms.pending, hasLength(48));
      final reserved = alarms.pending.values.singleWhere(
        (a) => a.title == 'Утренний план',
      );
      expect(reserved.scheduledAt, morning);
      expect(
        reserved.androidScheduleMode,
        AndroidScheduleMode.exactAllowWhileIdle,
      );
      expect(reserved.scheduledAt.isBefore(nextDay), isTrue);
      expect(cadences.last, const Duration(minutes: 15));
      final installs = alarms.attempts.length;
      await scheduler.reconcile();
      expect(alarms.attempts.length, installs);
    },
  );

  test(
    'changing a status glyph replaces the same future alarm, never its time or id',
    () async {
      await add('Точная задача');
      final before = alarms.pending.entries.single;
      for (final icon in [
        'ic_stat_qdone_winter',
        'ic_stat_qdone_cube_inverse',
        'ic_stat_qdone_cube',
      ]) {
        alarms.smallIcon = icon;
        await scheduler.reconcile();
        expect(alarms.pending.keys, [before.key]);
        expect(
          alarms.pending.values.single.scheduledAt,
          before.value.scheduledAt,
        );
        expect(alarms.pending.values.single.smallIcon, icon);
      }
      expect(alarms.cancelled, isEmpty);
      expect(alarms.attempts, hasLength(4));
      await scheduler.reconcile();
      expect(alarms.attempts, hasLength(4));
    },
  );

  test(
    'Android-delayed alert survives reopen; cancellation still follows edits',
    () async {
      alarms.exactAllowed = false;
      final due = minuteFromNow(const Duration(minutes: 5));
      await mutations.addTask(
        title: 'Открыть дверь',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        reminderTimes: [due],
      );
      final id = alarms.pending.keys.single;
      clock = due.add(const Duration(minutes: 20));
      await scheduler.reconcile();
      expect(alarms.pending.keys, [id]);
      expect(alarms.attempts, hasLength(1)); // no replay on reopen
      expect((await database.notificationSchedule()).single.notificationId, id);

      final task = (await repository.readAll()).single;
      await mutations.archive(task);
      expect(alarms.pending, isEmpty);
      expect(alarms.cancelled, contains(id));
    },
  );

  test(
    'a delivered notification is not dismissed from the Android shade on refresh',
    () async {
      final due = minuteFromNow(const Duration(minutes: 5));
      await mutations.addTask(
        title: 'Доставлено',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        reminderTimes: [due],
      );
      final id = alarms.pending.keys.single;
      alarms.pending.remove(id); // Android has already posted it.
      clock = due.add(const Duration(minutes: 1));
      expect((await scheduler.reconcile()).scheduledCount, 0);
      expect(alarms.cancelled, isNot(contains(id)));
      expect(alarms.attempts, hasLength(1));
    },
  );

  test(
    'revocation between check and installation falls back to inexact once',
    () async {
      alarms.denyExactOnInstall = true;
      await add('Гонка разрешения');
      final installed = alarms.pending.values.single;
      expect(
        installed.androidScheduleMode,
        AndroidScheduleMode.inexactAllowWhileIdle,
      );
      expect((await scheduler.status()).failedCount, 0);
      expect(
        (await database.notificationSchedule()).single.scheduleMode,
        'inexactAllowWhileIdle',
      );
      alarms.exactAllowed = false;
      await scheduler.reconcile();
      expect(alarms.attempts, hasLength(2));
    },
  );

  test(
    'an isolated short-interval repeat gets 48 alarms and adaptive refill',
    () async {
      final due = minuteFromNow(const Duration(minutes: 2));
      await mutations.addTask(
        title: 'Интервал',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        reminderTimes: [due],
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.custom,
          intervalUnit: RecurrenceIntervalUnit.minutes,
          isEnabled: true,
        ),
      );
      expect(alarms.pending, hasLength(48));
      expect(cadences, [const Duration(minutes: 15)]);
      await scheduler.reconcile();
      expect(cadences, hasLength(1));
    },
  );

  test(
    'post-fire refresh tops up a dense repeat without replay or mass rearm',
    () async {
      final due = minuteFromNow(const Duration(minutes: 2));
      await mutations.addTask(
        title: 'Плотная серия',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        reminderTimes: [due],
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.custom,
          intervalUnit: RecurrenceIntervalUnit.minutes,
          isEnabled: true,
        ),
      );
      expect(alarms.pending, hasLength(48));
      expect(alarms.refillHint, isNotNull);
      final fired = alarms.pending.values.reduce(
        (a, b) => a.scheduledAt.isBefore(b.scheduledAt) ? a : b,
      );
      final initialAttempts = alarms.attempts.length;
      alarms.pending.remove(fired.id);
      clock = fired.scheduledAt.add(const Duration(seconds: 1));
      final prefs = await SharedPreferences.getInstance();
      final afterFire = NotificationScheduler(
        notificationService: alarms,
        taskRepository: repository,
        settingsRepository: LocalSettingsRepository(
          SettingsLocalDataSource(prefs),
        ),
        database: database,
        clock: () => clock,
        rearmOnFirstPass: false,
      );
      expect((await afterFire.reconcile()).scheduledCount, 48);
      expect(alarms.pending, hasLength(48));
      expect(alarms.pending.keys, isNot(contains(fired.id)));
      expect(alarms.cancelled, isNot(contains(fired.id)));
      expect(alarms.attempts, hasLength(initialAttempts + 1));
      expect(
        alarms.pending.values.map((n) => n.scheduledAt),
        contains(due.add(const Duration(minutes: 48))),
      );
      await afterFire.reconcile();
      expect(alarms.attempts, hasLength(initialAttempts + 1));
    },
  );

  test(
    'reserve protects second reminder series without sacrificing independent tasks',
    () async {
      final due = minuteFromNow(const Duration(hours: 4));
      final early = due.subtract(const Duration(hours: 3));
      await mutations.addTask(
        title: 'Два сигнала повтора',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        reminderTimes: [early, due],
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.custom,
          intervalUnit: RecurrenceIntervalUnit.minutes,
          isEnabled: true,
        ),
      );
      final morning = minuteFromNow(const Duration(hours: 8));
      await mutations.addTask(
        title: 'Отдельная задача',
        dueDate: morning,
        dueTime: TimeOfDay.fromDateTime(morning),
        reminderTimes: [morning],
      );
      expect(alarms.pending, hasLength(48));
      final owner = (await repository.readAll()).singleWhere(
        (task) => task.title == 'Два сигнала повтора',
      );
      final dueSeries = owner.reminders.singleWhere((r) => r.dateTime == due);
      final installed = await database.notificationSchedule();
      expect(
        installed.any(
          (r) => r.reminderId == dueSeries.id && r.scheduledAt == due,
        ),
        isTrue,
      );
      expect(
        alarms.pending.values.any(
          (n) => n.title == 'Отдельная задача' && n.scheduledAt == morning,
        ),
        isTrue,
      );
      expect(alarms.refillHint, isNotNull);
      expect(
        alarms.refillHint!.isBefore(morning),
        isTrue,
        reason: 'near omitted lead determines the hint, not far reserved alarm',
      );
    },
  );

  test(
    'sparse queue and disabled permissions publish no refill hint',
    () async {
      await add('Одна задача');
      expect(alarms.refillHint, isNull);
      alarms.allowed = false;
      await scheduler.reconcile();
      expect(alarms.refillHint, isNull);
      expect(alarms.pending, isEmpty);
    },
  );

  test(
    'fresh process re-arms a future ledger entry without clearing the shade',
    () async {
      await add('Грядущая');
      final original = alarms.pending.keys.single;
      final prefs = await SharedPreferences.getInstance();
      // Android may drop real PendingIntents while the plugin ledger survives.
      // The test spy keeps its ledger entry: another install must be attempted.
      final restarted = NotificationScheduler(
        notificationService: alarms,
        taskRepository: repository,
        settingsRepository: LocalSettingsRepository(
          SettingsLocalDataSource(prefs),
        ),
        database: database,
        clock: () => clock,
      );
      await restarted.reconcile();
      expect(alarms.attempts, ['Грядущая', 'Грядущая']);
      expect(alarms.pending.keys, [original]);
      expect(alarms.clearCalls, 1); // only the original legacy cleanup
      expect(alarms.cancelled, isEmpty);
    },
  );

  test(
    'a queue occupied by delayed OS entries does not switch back to a slow refill',
    () async {
      alarms.exactAllowed = false;
      final due = minuteFromNow(const Duration(minutes: 5));
      await mutations.addTask(
        title: 'Разные отметки',
        dueDate: due,
        dueTime: TimeOfDay.fromDateTime(due),
        reminderTimes: [
          for (var i = 0; i < 47; i++) due.add(Duration(seconds: i)),
          due.add(const Duration(minutes: 1)),
          due.add(const Duration(days: 1)),
        ],
      );
      clock = due.add(const Duration(seconds: 48));
      await scheduler.reconcile();
      expect((await scheduler.status()).scheduledCount, 48);
      expect(cadences, [const Duration(minutes: 15)]);
    },
  );

  test(
    'an in-flight pass cannot swallow a later edit or a forced repair',
    () async {
      final gate = alarms.pauseNextInstall();
      final firstSave = add('Старое название');
      await gate.entered.future; // the first pass already took its DB snapshot

      final task = (await repository.readAll()).single;
      await repository.upsert(task.copyWith(title: 'Новое название'));
      final refresh = mutations.refreshScheduledNotifications();
      final repair = scheduler.reconcile(forceReset: true);
      final anotherRefresh = scheduler.reconcile();
      gate.release.complete();

      await firstSave;
      await refresh;
      expect((await repair).scheduledCount, 1);
      expect((await anotherRefresh).scheduledCount, 1);
      expect(alarms.pending.values.single.title, 'Новое название');
      expect(alarms.capabilityChecks, 2); // one follow-up, not three
      expect(alarms.clearCalls, 2); // first-time cleanup + explicit repair
    },
  );

  test('clear is an ordering barrier between two reconcile requests', () async {
    final gate = alarms.pauseNextInstall();
    final firstSave = add('Запись');
    await gate.entered.future;

    final beforeClear = scheduler.reconcile();
    final cleared = scheduler.clear();
    final afterClear = scheduler.reconcile();
    gate.release.complete();

    await firstSave;
    expect((await beforeClear).scheduledCount, 1);
    expect((await cleared).scheduledCount, 0);
    expect((await afterClear).scheduledCount, 1);
    expect(alarms.clearCalls, 2);
    expect(alarms.capabilityChecks, 3);
    expect(alarms.attempts, ['Запись', 'Запись']);
    expect(alarms.pending, hasLength(1));
  });

  test(
    'task-list refresh forwards edits and forced repairs while busy',
    () async {
      final controller = TasksController(repository, scheduler);
      addTearDown(controller.dispose);
      await add('Исходная');
      final task = (await repository.readAll()).single;
      await repository.upsert(task.copyWith(title: 'Изменение 1'));
      final gate = alarms.pauseNextInstall();
      controller.scheduleNotificationRefresh();
      await gate.entered.future;
      await repository.upsert(task.copyWith(title: 'Изменение 2'));
      controller.scheduleNotificationRefresh(force: true);
      controller.scheduleNotificationRefresh();
      gate.release.complete();

      // A serial barrier waits for the fire-and-forget controller calls but
      // cannot read or repair the changed task on their behalf.
      await scheduler.clear();
      expect(alarms.attempts, ['Исходная', 'Изменение 1', 'Изменение 2']);
      expect(alarms.capabilityChecks, 3);
      expect(alarms.clearCalls, 3); // legacy, forced follow-up, explicit clear
    },
  );

  test(
    'partial install saves the task and retries only the rejected alarm',
    () async {
      await add('Принято');
      final lastGood = (await scheduler.status()).lastSyncedAt;
      expect(lastGood, isNotNull);
      alarms.rejectTitle = 'Отказ';

      // Same mutation service as the task editor. A delivery failure must not
      // make an already committed task look unsaved or invite duplicate saves.
      await add('Отказ');
      expect(await repository.readAll(), hasLength(2));
      final status = await scheduler.status();
      expect(status.failedCount, 1);
      expect(status.scheduledCount, 1);
      expect(status.lastSyncedAt, lastGood);
      expect(await database.notificationSchedule(), hasLength(1));
      expect(alarms.pending.values.single.title, 'Принято');

      alarms.rejectTitle = null;
      final recovered = await scheduler.reconcile();
      expect(recovered.failedCount, 0);
      expect(recovered.scheduledCount, 2);
      expect((await scheduler.status()).failedCount, 0);
      expect(alarms.attempts, ['Принято', 'Отказ', 'Отказ']);
    },
  );

  test(
    'revoking system permission clears alarms; granting it restores inexact delivery',
    () async {
      await add('Важное', priority: TaskPriority.high);
      expect(
        alarms.pending.values.single.androidScheduleMode,
        AndroidScheduleMode.exactAllowWhileIdle,
      );
      final lastGood = (await scheduler.status()).lastSyncedAt;

      alarms.allowed = false;
      final blocked = await scheduler.reconcile();
      expect(blocked.permissionDenied, isTrue);
      expect(
        blocked.failedCount,
        0,
      ); // permission is not a transient install error
      expect((await scheduler.status()).permissionDenied, isTrue);
      expect(blocked.lastSyncedAt, lastGood);
      expect(alarms.pending, isEmpty);
      expect(await database.notificationSchedule(), isEmpty);

      alarms.allowed = true;
      alarms.exactAllowed = false;
      final restored = await scheduler.reconcile();
      expect(restored.scheduledCount, 1);
      expect((await scheduler.status()).permissionDenied, isFalse);
      expect(
        alarms.pending.values.single.androidScheduleMode,
        AndroidScheduleMode.inexactAllowWhileIdle,
      );
    },
  );

  test(
    'a platform read error does not poison the next queued repair',
    () async {
      final gate = _Gate();
      alarms.failReadingOnce = gate;
      final first = scheduler.reconcile();
      final failed = expectLater(first, throwsA(isA<PlatformException>()));
      await gate.entered.future;
      final repair = scheduler.reconcile(forceReset: true);
      gate.release.complete();
      await failed;
      expect((await repair).failedCount, 0);
      expect(alarms.clearCalls, 2);
    },
  );
}

class _Gate {
  final entered = Completer<void>();
  final release = Completer<void>();

  Future<void> wait() {
    entered.complete();
    return release.future;
  }
}

// Only the operating system boundary is replaced. Task mutations, SQLite
// candidate queries, the registry and persistent sync metadata are real.
class _AndroidAlarms extends NotificationService {
  _AndroidAlarms() : super(FlutterLocalNotificationsPlugin());

  final pending = <int, NotificationDelivery>{};
  final attempts = <String>[];
  String? rejectTitle;
  bool denyExactOnInstall = false;
  final cancelled = <int>[];
  bool allowed = true;
  bool exactAllowed = true;
  String smallIcon = 'ic_stat_qdone';
  int capabilityChecks = 0;
  int clearCalls = 0;
  DateTime? refillHint;
  _Gate? _nextInstall;
  _Gate? failReadingOnce;

  _Gate pauseNextInstall() => _nextInstall = _Gate();

  @override
  Future<void> setRefillHint(DateTime? nextGap) async {
    refillHint = nextGap;
  }

  @override
  Future<void> ensureInitialized() async {}

  @override
  Future<NotificationCapabilityStatus> capabilityStatus() async {
    capabilityChecks++;
    return NotificationCapabilityStatus(
      notificationsEnabled: allowed,
      exactAlarmsEnabled: exactAllowed,
      smallIcon: smallIcon,
    );
  }

  @override
  Future<List<PendingNotificationRequest>> pendingRequests() async {
    final gate = failReadingOnce;
    failReadingOnce = null;
    if (gate != null) {
      await gate.wait();
      throw PlatformException(code: 'system_unavailable');
    }
    return [
      for (final value in pending.values)
        PendingNotificationRequest(
          value.id,
          value.title,
          value.body,
          value.payload,
        ),
    ];
  }

  @override
  Future<void> schedule(NotificationDelivery delivery) async {
    final gate = _nextInstall;
    _nextInstall = null;
    if (gate != null) await gate.wait();
    attempts.add(delivery.title);
    if (denyExactOnInstall &&
        delivery.androidScheduleMode ==
            AndroidScheduleMode.exactAllowWhileIdle) {
      throw PlatformException(code: 'exact_alarms_not_permitted');
    }
    if (delivery.title == rejectTitle) {
      throw PlatformException(code: 'schedule_rejected');
    }
    pending[delivery.id] = delivery;
  }

  @override
  Future<void> cancel(int notificationId) async {
    cancelled.add(notificationId);
    pending.remove(notificationId);
  }

  @override
  Future<void> cancelAllPendingNotifications() async {
    clearCalls++;
    pending.clear();
  }
}

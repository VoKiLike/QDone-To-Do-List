import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/features/settings/domain/settings_repository.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

abstract interface class NotificationScheduleCoordinator {
  Future<NotificationSchedulerStatus> reconcile({bool forceReset = false});
  Future<NotificationSchedulerStatus> clear();
  Future<NotificationSchedulerStatus> status();
}

class NotificationScheduler implements NotificationScheduleCoordinator {
  NotificationScheduler({
    required NotificationService notificationService,
    required TaskRepository taskRepository,
    required SettingsRepository settingsRepository,
    required QDoneDatabase database,
    RecurrenceService recurrenceService = const RecurrenceService(),
    DateTime Function()? clock,
    this.adjustRefill,
    bool rearmOnFirstPass = true,
  }) : _notificationService = notificationService,
       _taskRepository = taskRepository,
       _settingsRepository = settingsRepository,
       _database = database,
       _recurrenceService = recurrenceService,
       _clock = clock ?? DateTime.now,
       _freshInstance = rearmOnFirstPass;

  static const int maxPendingNotifications = 48;
  // A single hourly task must not run dry after four hours. The global
  // ceiling still protects AlarmManager; reserve independent near-term tasks.
  static const int maxNotificationsPerTask = maxPendingNotifications;
  static const Duration pendingGrace = Duration(hours: 24);
  static const Duration planningHorizon = Duration(days: 30);
  static const String resetMetadataKey = 'notifications.reset.v3';
  static const String lastSyncMetadataKey = 'notifications.last_sync.v2';
  static const String scheduledCountMetadataKey =
      'notifications.scheduled_count.v2';

  static const _failedCountKey = 'notifications.failed_count.v1';
  static const _permissionDeniedKey = 'notifications.permission_denied.v1';

  final NotificationService _notificationService;
  final TaskRepository _taskRepository;
  final SettingsRepository _settingsRepository;
  final QDoneDatabase _database;
  final RecurrenceService _recurrenceService;
  final DateTime Function() _clock;
  final Future<void> Function(Duration)? adjustRefill;
  static const _refillCadenceKey = 'notifications.refill_minutes.v1';
  static const _iconKey = 'notifications.small_icon.v1';
  // A writer may save a task after the running pass has read its candidates.
  // Never attach that writer to an already-running snapshot. Callers that
  // arrive before the next snapshot can safely share one pass and one reset.
  Future<void> _tail = Future<void>.value();
  _QueuedReconciliation? _queued;
  // pendingNotificationRequests is the plugin's persisted ledger, not an
  // AlarmManager inventory. Re-arm valid future PendingIntents once per new
  // scheduler (including the headless watchdog), then diff normal UI edits.
  bool _freshInstance;

  @override
  Future<NotificationSchedulerStatus> reconcile({bool forceReset = false}) {
    final queued = _queued;
    if (queued != null) {
      queued.forceReset = queued.forceReset || forceReset;
      return queued.result;
    }
    final batch = _QueuedReconciliation(forceReset);
    _queued = batch;
    batch.result = _enqueue(() {
      if (identical(_queued, batch)) {
        _queued = null;
      }
      return _reconcile(forceReset: batch.forceReset);
    });
    return batch.result;
  }

  Future<NotificationSchedulerStatus> _enqueue(
    Future<NotificationSchedulerStatus> Function() work,
  ) {
    final result = _tail.then(
      (_) => _notificationService.withScheduleLease(work),
    );
    // Propagate an error to this caller, not to unrelated work behind it.
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<NotificationSchedulerStatus> _reconcile({
    required bool forceReset,
  }) async {
    await _taskRepository.initialize();
    await _notificationService.ensureInitialized();
    await _settingsRepository.reloadExternal();
    final settings = await _settingsRepository.read();
    if (!settings.notificationsEnabled) {
      return _clear();
    }

    final mustReset =
        forceReset || await _database.metadata(resetMetadataKey) != 'complete';
    if (mustReset) {
      await _notificationService.cancelAllPendingNotifications();
      await _database.clearSchedule();
      await _database.setMetadata(resetMetadataKey, 'complete');
    }

    final now = _clock();
    final horizon = now.add(planningHorizon);
    final capability = await _notificationService.capabilityStatus();
    if (!capability.notificationsEnabled) {
      return _clear(permissionDenied: true);
    }

    final done = await _database.completedKeysOnOrAfter(
      now.subtract(pendingGrace),
    );
    final tasks = await _taskRepository.readNotificationCandidates(
      now,
      horizon,
    );
    // A dense repeat can occupy all 48 slots before the next morning. A
    // delayed WorkManager refresh must not be required for a different task's
    // first alarm in the next 24 h. Keep two bounded prefixes (not all events).
    final desired = <_PlannedNotification>[];
    final protected = <_PlannedNotification>[];
    final secondaryProtected = <_PlannedNotification>[];
    final reserveUntil = now.add(const Duration(hours: 24));
    for (final task in tasks) {
      final last = desired.length == maxPendingNotifications
          ? desired.last.scheduledAt
          : horizon;
      final cutoff = last.isBefore(reserveUntil) ? reserveUntil : last;
      final sequence = _planForTask(
        task,
        from: now,
        to: cutoff,
        exactAlarmsEnabled: capability.exactAlarmsEnabled,
        completedOccurrences: done,
      ).toList();
      if (sequence.isEmpty) continue;
      if (!sequence.first.scheduledAt.isAfter(reserveUntil)) {
        protected.add(sequence.first);
        _boundQueue(protected);
        // Preserve the first signal of every independent task first. Reserve
        // the nearest signal of its other reminder series only in remaining
        // slots, so a dense early lead cannot hide a second due-time reminder.
        for (final reminder in task.reminders) {
          if (!reminder.isEnabled || reminder.id == sequence.first.reminderId) {
            continue;
          }
          final next = _planForTask(
            task.copyWith(reminders: [reminder]),
            from: now,
            to: reserveUntil,
            exactAlarmsEnabled: capability.exactAlarmsEnabled,
            completedOccurrences: done,
            maxCount: 1,
          ).iterator;
          if (next.moveNext()) {
            secondaryProtected.add(next.current);
            _boundQueue(secondaryProtected);
          }
        }
      }
      desired.addAll(sequence);
      _boundQueue(desired);
    }

    final pending = await _notificationService.pendingRequests();
    final pendingById = <int, PendingNotificationRequest>{
      for (final request in pending) request.id: request,
    };
    final stored = await _database.notificationSchedule();
    final storedById = <int, NotificationScheduleRecord>{
      for (final row in stored) row.notificationId: row,
    };
    // The plugin registry removes a one-shot only when Android actually
    // fires it. A past deadline does not mean delivery: Doze can legitimately
    // leave an inexact alarm pending. Never cancel it just for being late.
    // Revalidate against live task state so edits/completions still cancel.
    final cache = <String, Task?>{for (final task in tasks) task.id: task};
    final retained = <_PlannedNotification>[];
    for (final row in stored) {
      if (!pendingById.containsKey(row.notificationId) ||
          !row.scheduledAt.isBefore(now) ||
          row.scheduledAt.isBefore(now.subtract(pendingGrace))) {
        continue;
      }
      if (!cache.containsKey(row.taskId)) {
        cache[row.taskId] = await _taskRepository.getById(row.taskId);
      }
      final owner = cache[row.taskId];
      if (owner == null) continue;
      // Drift stores epoch seconds, whereas imported alarms can use millis.
      final end = row.scheduledAt
          .add(const Duration(seconds: 1))
          .subtract(const Duration(microseconds: 1));
      for (final old in _planForTask(
        owner,
        from: row.scheduledAt,
        to: end,
        exactAlarmsEnabled:
            row.scheduleMode == AndroidScheduleMode.exactAllowWhileIdle.name,
        completedOccurrences: done,
      )) {
        if (old.id == row.notificationId &&
            old.fingerprint == row.fingerprint &&
            old.scheduledAt.isBefore(now)) {
          retained.add(old);
          break;
        }
      }
    }
    final freeSlots = maxPendingNotifications - retained.length;
    final reserved = protected.take(freeSlots).toList();
    final reservedIds = reserved.map((item) => item.id).toSet();
    for (final item in secondaryProtected) {
      if (reserved.length >= freeSlots) break;
      if (reservedIds.add(item.id)) reserved.add(item);
    }
    final bounded = [
      ...reserved,
      ...desired
          .where((item) => !reservedIds.contains(item.id))
          .take(freeSlots - reserved.length),
    ]..sort(_byTime);
    final glyphChanged =
        await _database.metadata(_iconKey) != capability.smallIcon;
    final desiredIds = {
      for (final item in [...retained, ...bounded]) item.id,
    };
    // cancel(id) also dismisses visible shade notifications. A row absent
    // from the pending registry already fired; remove only its DB record.
    for (final id in pendingById.keys.where((id) => !desiredIds.contains(id))) {
      await _notificationService.cancel(id);
    }

    final scheduled = [...retained];
    var failedCount = 0;
    for (var item in bounded) {
      final previous = storedById[item.id];
      final unchanged =
          !_freshInstance &&
          !glyphChanged &&
          previous?.fingerprint == item.fingerprint &&
          pendingById.containsKey(item.id);
      if (!unchanged) {
        try {
          // The plugin replaces the same PendingIntent/id. Do not first
          // cancel a working alarm if re-registration might be rejected.
          try {
            await _notificationService.schedule(
              item.delivery.withIcon(capability.smallIcon),
            );
          } on PlatformException catch (error) {
            if (item.androidScheduleMode !=
                    AndroidScheduleMode.exactAllowWhileIdle ||
                error.code != 'exact_alarms_not_permitted') {
              rethrow;
            }
            item = item.asInexact();
            await _notificationService.schedule(
              item.delivery.withIcon(capability.smallIcon),
            );
          }
        } catch (_) {
          failedCount++;
          continue;
        }
      }
      scheduled.add(item);
    }

    if (failedCount == 0 && glyphChanged) {
      await _database.setMetadata(_iconKey, capability.smallIcon);
    }
    final status = await _record(scheduled, failedCount: failedCount);
    // WorkManager refills, it never delivers the alert. For a dense 48-slot
    // queue shorten the watchdog; for ordinary workloads avoid frequent wakes.
    final saturated = desired.isNotEmpty && desired.length >= freeSlots;
    var remaining = !saturated
        ? planningHorizon
        : bounded.isEmpty
        ? Duration.zero
        : bounded.last.scheduledAt.difference(now);
    // If reserving tomorrow's independent alarm displaced a nearer frequent
    // repeat, refill according to that earlier gap, not the last reserved date.
    for (final item in desired) {
      if (!desiredIds.contains(item.id)) {
        final gap = item.scheduledAt.difference(now);
        if (gap < remaining) remaining = gap;
        break;
      }
    }
    // Just one advisory timestamp, never a second task/alarm store. The
    // native post-fire hook can wake WorkManager early when capacity is useful.
    await _notificationService.setRefillHint(
      failedCount > 0
          ? now
          : saturated
          ? now.add(remaining.isNegative ? Duration.zero : remaining)
          : null,
    );
    final cadence = failedCount > 0 || remaining <= const Duration(hours: 2)
        ? const Duration(minutes: 15)
        : remaining <= const Duration(hours: 24)
        ? const Duration(hours: 1)
        : const Duration(hours: 12);
    final adjust = adjustRefill;
    if (adjust != null &&
        await _database.metadata(_refillCadenceKey) != '${cadence.inMinutes}') {
      // If registration fails leave this unacknowledged for the next run;
      // existing installed OS alarms remain valid.
      await adjust(cadence);
      await _database.setMetadata(_refillCadenceKey, '${cadence.inMinutes}');
    }
    _freshInstance = false;
    return status;
  }

  @override
  Future<NotificationSchedulerStatus> clear() {
    // Clear is an ordering barrier: a later reconcile must not join a batch
    // queued before it, and an in-flight reconcile must not reinstall alarms.
    _queued = null;
    return _enqueue(_clear);
  }

  Future<NotificationSchedulerStatus> _clear({
    bool permissionDenied = false,
  }) async {
    await _notificationService.ensureInitialized();
    await _notificationService.cancelAllPendingNotifications();
    await _notificationService.setRefillHint(null);
    await _database.setMetadata(_refillCadenceKey, '');
    return _record(const [], permissionDenied: permissionDenied);
  }

  @override
  Future<NotificationSchedulerStatus> status() => _database.transaction(
    () async {
      final count =
          int.tryParse(
            await _database.metadata(scheduledCountMetadataKey) ?? '',
          ) ??
          (await _database.notificationSchedule()).length;
      return NotificationSchedulerStatus(
        scheduledCount: count,
        maxScheduledCount: maxPendingNotifications,
        lastSyncedAt: await _lastSuccessfulSync(),
        failedCount:
            int.tryParse(await _database.metadata(_failedCountKey) ?? '') ?? 0,
        permissionDenied:
            await _database.metadata(_permissionDeniedKey) == 'true',
      );
    },
  );

  Future<DateTime?> _lastSuccessfulSync() async =>
      DateTime.tryParse(await _database.metadata(lastSyncMetadataKey) ?? '');

  Future<NotificationSchedulerStatus> _record(
    List<_PlannedNotification> scheduled, {
    int failedCount = 0,
    bool permissionDenied = false,
  }) => _database.transaction(() async {
    await _database.replaceNotificationSchedule(
      scheduled
          .map(
            (item) => NotificationScheduleRecordsCompanion.insert(
              notificationId: Value<int>(item.id),
              taskId: item.taskId,
              reminderId: Value<String?>(item.reminderId),
              scheduledAt: item.scheduledAt,
              fingerprint: item.fingerprint,
              scheduleMode: item.androidScheduleMode.name,
            ),
          )
          .toList(),
    );
    await _database.setMetadata(
      scheduledCountMetadataKey,
      '${scheduled.length}',
    );
    await _database.setMetadata(_failedCountKey, '$failedCount');
    await _database.setMetadata(_permissionDeniedKey, '$permissionDenied');
    // Keep the last complete sync when Android rejects any installation.
    DateTime? lastSuccess;
    if (failedCount == 0 && !permissionDenied) {
      lastSuccess = DateTime.now();
      await _database.setMetadata(
        lastSyncMetadataKey,
        lastSuccess.toIso8601String(),
      );
    } else {
      lastSuccess = await _lastSuccessfulSync();
    }
    return NotificationSchedulerStatus(
      scheduledCount: scheduled.length,
      maxScheduledCount: maxPendingNotifications,
      lastSyncedAt: lastSuccess,
      failedCount: failedCount,
      permissionDenied: permissionDenied,
    );
  });

  Iterable<_PlannedNotification> _planForTask(
    Task task, {
    required DateTime from,
    required DateTime to,
    required bool exactAlarmsEnabled,
    required Set<TaskOccurrenceKey> completedOccurrences,
    int maxCount = maxNotificationsPerTask,
  }) sync* {
    final reminders =
        task.reminders.where((reminder) => reminder.isEnabled).toList()
          ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    if (reminders.isEmpty || task.isCompleted || task.isArchived) {
      return;
    }

    // A deadline is independent of task priority. Use the user's exact
    // alarm grant for every explicitly requested reminder.
    final exact = exactAlarmsEnabled;
    final scheduleMode = exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    final recurrence = task.recurrenceRule;
    if (!recurrence.isEnabled || recurrence.type == RecurrenceType.none) {
      var count = 0;
      for (final reminder in reminders) {
        if (reminder.dateTime.isBefore(from) || reminder.dateTime.isAfter(to)) {
          continue;
        }
        yield _planned(
          task,
          reminder: reminder,
          scheduledAt: reminder.dateTime,
          scheduleMode: scheduleMode,
        );
        count++;
        if (count == maxCount) {
          return;
        }
      }
      return;
    }

    // The limit applies to alarm times, not task occurrence times. A lead
    // can bring an occurrence beyond the horizon into the planning window;
    // leads longer than a recurrence interval can interleave with other ones.
    final earliest = <_PlannedNotification>[];
    for (final reminder in reminders) {
      final offset = _reminderOffset(task, reminder);
      final cutoff = earliest.length == maxCount
          ? earliest.last.scheduledAt
          : to;
      final occurrences = _recurrenceService.occurrencesInRange(
        task: task,
        from: from.subtract(offset),
        to: cutoff.subtract(offset),
      );
      // Each reminder's sequence is chronological, so only the bounded prefix from
      // any one sequence can belong to the bounded global prefix.
      final unfinished = occurrences.where(
        (slot) => !completedOccurrences.contains((
          taskId: task.id,
          day: localDayKey(slot),
          minute: slot.hour * 60 + slot.minute,
        )),
      );
      for (final occurrence in unfinished.take(maxCount)) {
        earliest.add(
          _planned(
            task,
            reminder: reminder,
            scheduledAt: occurrence.add(offset),
            scheduleMode: scheduleMode,
          ),
        );
      }
      earliest.sort((a, b) {
        final time = a.scheduledAt.compareTo(b.scheduledAt);
        return time != 0 ? time : a.id.compareTo(b.id);
      });
      if (earliest.length > maxCount) {
        earliest.removeRange(maxCount, earliest.length);
      }
    }
    yield* earliest;
  }

  _PlannedNotification _planned(
    Task task, {
    required Reminder reminder,
    required DateTime scheduledAt,
    required AndroidScheduleMode scheduleMode,
  }) {
    final seed = '${task.id}:${reminder.id}:${scheduledAt.toIso8601String()}';
    final id = _stableId(seed);
    // Include the epoch as well as local labels: after a time-zone change a
    // floating 09:00 has a different instant even if its display is unchanged.
    final contentKey =
        '$seed:${scheduledAt.microsecondsSinceEpoch}:'
        '${task.title}:${task.description}:${task.priority.name}';
    final fingerprint = _fingerprint(contentKey, scheduleMode);
    return _PlannedNotification(
      id: id,
      taskId: task.id,
      reminderId: reminder.id,
      scheduledAt: scheduledAt,
      fingerprint: fingerprint,
      contentKey: contentKey,
      androidScheduleMode: scheduleMode,
      delivery: NotificationDelivery(
        id: id,
        title: task.title,
        body: task.description ?? 'Напоминание QDONE',
        scheduledAt: scheduledAt,
        payload: 'qdone:v2:${task.id}:$fingerprint',
        androidScheduleMode: scheduleMode,
      ),
    );
  }

  Duration _reminderOffset(Task task, Reminder reminder) {
    final offset = reminder.dateTime.difference(task.dueDateTime);
    return offset.isNegative ? offset : Duration.zero;
  }
}

int _byTime(_PlannedNotification a, _PlannedNotification b) {
  final time = a.scheduledAt.compareTo(b.scheduledAt);
  return time != 0 ? time : a.id.compareTo(b.id);
}

void _boundQueue(List<_PlannedNotification> queue) {
  queue.sort(_byTime);
  final ids = <int>{};
  queue.removeWhere((item) => !ids.add(item.id));
  if (queue.length > NotificationScheduler.maxPendingNotifications) {
    queue.removeRange(
      NotificationScheduler.maxPendingNotifications,
      queue.length,
    );
  }
}

String _fingerprint(String key, AndroidScheduleMode mode) =>
    _stableId('$key:${mode.name}').toString();

int _stableId(String value) {
  return value.codeUnits.fold<int>(17, (hash, code) {
        return (37 * hash + code) & 0x7fffffff;
      }) %
      2147483647;
}

class NotificationSchedulerStatus {
  const NotificationSchedulerStatus({
    required this.scheduledCount,
    required this.maxScheduledCount,
    required this.lastSyncedAt,
    this.failedCount = 0,
    this.permissionDenied = false,
  });

  final int scheduledCount;
  final int maxScheduledCount;
  final DateTime? lastSyncedAt;
  final int failedCount;
  final bool permissionDenied;
}

class _QueuedReconciliation {
  _QueuedReconciliation(this.forceReset);

  bool forceReset;
  late final Future<NotificationSchedulerStatus> result;
}

class _PlannedNotification {
  const _PlannedNotification({
    required this.id,
    required this.taskId,
    required this.reminderId,
    required this.scheduledAt,
    required this.fingerprint,
    required this.contentKey,
    required this.androidScheduleMode,
    required this.delivery,
  });

  final int id;
  final String taskId;
  final String? reminderId;
  final DateTime scheduledAt;
  final String fingerprint;
  final String contentKey;
  final AndroidScheduleMode androidScheduleMode;

  _PlannedNotification asInexact() {
    const mode = AndroidScheduleMode.inexactAllowWhileIdle;
    final hash = _fingerprint(contentKey, mode);
    return _PlannedNotification(
      id: id,
      taskId: taskId,
      reminderId: reminderId,
      scheduledAt: scheduledAt,
      fingerprint: hash,
      contentKey: contentKey,
      androidScheduleMode: mode,
      delivery: NotificationDelivery(
        id: id,
        title: delivery.title,
        body: delivery.body,
        scheduledAt: scheduledAt,
        payload: 'qdone:v2:$taskId:$hash',
        androidScheduleMode: mode,
      ),
    );
  }

  final NotificationDelivery delivery;
}

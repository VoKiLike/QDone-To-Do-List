import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService(this._plugin);

  static const String taskChannelId = 'qdone_tasks_v2';
  static final Int64List _taskVibrationPattern = Int64List.fromList(<int>[
    0,
    120,
    80,
    180,
  ]);

  static final AndroidNotificationChannel taskChannel =
      AndroidNotificationChannel(
        taskChannelId,
        'Задачи QDONE',
        description: 'Напоминания о задачах, повторах и умном откладывании.',
        importance: Importance.high,
        enableVibration: true,
        vibrationPattern: _taskVibrationPattern,
      );

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _initialization;
  bool _initialized = false;

  Future<void> ensureInitialized() {
    if (_initialized) {
      return Future<void>.value();
    }
    final pending = _initialization;
    if (pending != null) {
      return pending;
    }
    final initialization = _initialize().catchError((Object error) {
      _initialization = null;
      throw error;
    });
    _initialization = initialization;
    return initialization;
  }

  Future<void> _initialize() async {
    const android = AndroidInitializationSettings('ic_stat_qdone');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: darwin),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(taskChannel);
    _initialized = true;
    _initialization = null;
  }

  Future<bool> requestPermissions() async {
    await ensureInitialized();
    final android = await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    final ios = await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    return android ?? ios ?? true;
  }

  Future<bool> requestExactAlarmPermission() async {
    await ensureInitialized();
    final plugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (plugin == null) {
      return true;
    }
    await plugin.requestExactAlarmsPermission();
    return await plugin.canScheduleExactNotifications() ?? false;
  }

  Future<NotificationCapabilityStatus> capabilityStatus() async {
    await ensureInitialized();
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final posting = await androidPlugin?.areNotificationsEnabled() ?? true;
    final channels = await androidPlugin?.getNotificationChannels();
    final channelEnabled = !(channels ?? const <AndroidNotificationChannel>[])
        .any((c) => c.id == taskChannelId && c.importance == Importance.none);
    return NotificationCapabilityStatus(
      notificationsEnabled: posting && channelEnabled,
      postPermissionEnabled: posting,
      channelEnabled: channelEnabled,
      smallIcon: await _readSmallIcon(),
      exactAlarmsEnabled:
          await androidPlugin?.canScheduleExactNotifications() ?? true,
    );
  }

  static const _scheduleChannel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  /// Serializes whole passes across foreground, widget and WorkManager
  /// Flutter engines sharing the native plugin ledger. The native lease is
  /// automatically dropped when a worker's engine is destroyed.
  Future<T> withScheduleLease<T>(Future<T> Function() work) async {
    if (!Platform.isAndroid) return work();
    final token = await _scheduleChannel.invokeMethod<int>(
      'qdoneAcquireScheduleLease',
    );
    if (token == null) {
      throw StateError('Notification schedule lease unavailable');
    }
    try {
      return await work();
    } finally {
      final released = await _scheduleChannel.invokeMethod<bool>(
        'qdoneReleaseScheduleLease',
        token,
      );
      if (released != true) {
        throw StateError('Notification schedule lease lost');
      }
    }
  }

  /// Advisory native wake hint only; no task text or alarm commands. If this
  /// optional hint cannot be persisted, periodic/boot reconciliation remains.
  Future<void> setRefillHint(DateTime? nextGap) async {
    if (!Platform.isAndroid) return;
    try {
      await _scheduleChannel.invokeMethod<bool>(
        'qdoneSetRefillHint',
        nextGap?.millisecondsSinceEpoch ?? 0,
      );
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  static const _settingsChannel = MethodChannel('qdone/notification_settings');

  /// OS-version and per-install prompt history. Read only in the foreground,
  /// never by the headless scheduler.
  Future<NotificationPromptInfo> notificationPromptInfo() async {
    final info = await _settingsChannel.invokeMapMethod<String, bool>(
      'promptInfo',
    );
    if (info == null) {
      throw StateError('Notification prompt information unavailable');
    }
    return NotificationPromptInfo(
      runtime: info['runtime'] == true,
      attempted: info['attempted'] == true,
      rationale: info['rationale'] == true,
      granted: info['granted'] == true,
    );
  }

  Future<bool> markNotificationPromptAttempt() async =>
      await _settingsChannel.invokeMethod<bool>('markPromptAttempt') ?? false;

  /// Contextual action only. Never open Settings at startup or from a worker.
  Future<bool> openAndroidNotificationSettings() async {
    try {
      return await const MethodChannel(
            'qdone/notification_settings',
          ).invokeMethod<bool>('open', {'channelId': taskChannelId}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<List<PendingNotificationRequest>> pendingRequests() async {
    await ensureInitialized();
    return _plugin.pendingNotificationRequests();
  }

  // Written atomically by the launcher selector, read once per reconciliation.
  // This also works inside the headless WorkManager engine, without an Activity.
  Future<String> _readSmallIcon() async {
    if (!Platform.isAndroid) return 'ic_stat_qdone';
    try {
      final dir = await getApplicationSupportDirectory();
      final key = await File(
        '${dir.path}/qdone-launcher-v2.key',
      ).readAsString();
      return smallIconForChoice(key);
    } catch (_) {
      return 'ic_stat_qdone';
    }
  }

  static String smallIconForChoice(String? key) => switch (key) {
    'winter' => 'ic_stat_qdone_winter',
    'cube_white' => 'ic_stat_qdone_cube',
    'cube_black' => 'ic_stat_qdone_cube_inverse',
    'inverse' => 'ic_stat_qdone_inverse',
    _ => 'ic_stat_qdone',
  };

  Future<void> schedule(NotificationDelivery delivery) async {
    await ensureInitialized();
    await _plugin.zonedSchedule(
      delivery.id,
      delivery.title,
      delivery.body,
      // We schedule individual instants, not plugin-generated repetitions.
      // UTC avoids Java choosing the earlier instant of a repeated local
      // hour and avoids loading the entire tz database for every worker.
      tz.TZDateTime.from(delivery.scheduledAt, tz.UTC),
      NotificationDetails(
        android: AndroidNotificationDetails(
          taskChannelId,
          'Задачи QDONE',
          channelDescription:
              'Напоминания о задачах, повторах и умном откладывании.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          icon: delivery.smallIcon,
          enableVibration: true,
          vibrationPattern: _taskVibrationPattern,
          visibility: NotificationVisibility.public,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      androidScheduleMode: delivery.androidScheduleMode,
      payload: delivery.payload,
    );
  }

  Future<void> cancel(int notificationId) async {
    await ensureInitialized();
    await _plugin.cancel(notificationId);
  }

  Future<void> cancelAllPendingNotifications() async {
    await ensureInitialized();
    await _plugin.cancelAllPendingNotifications();
  }
}

class NotificationDelivery {
  const NotificationDelivery({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
    required this.payload,
    this.smallIcon = 'ic_stat_qdone',
    required this.androidScheduleMode,
  });

  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final String payload;
  final String smallIcon;

  NotificationDelivery withIcon(String next) => NotificationDelivery(
    id: id,
    title: title,
    body: body,
    scheduledAt: scheduledAt,
    payload: payload,
    androidScheduleMode: androidScheduleMode,
    smallIcon: next,
  );
  final AndroidScheduleMode androidScheduleMode;
}

class NotificationCapabilityStatus {
  const NotificationCapabilityStatus({
    required this.notificationsEnabled,
    required this.exactAlarmsEnabled,
    bool? postPermissionEnabled,
    this.channelEnabled = true,
    this.smallIcon = 'ic_stat_qdone',
  }) : postPermissionEnabled = postPermissionEnabled ?? notificationsEnabled;

  final String smallIcon;
  final bool notificationsEnabled;
  final bool exactAlarmsEnabled;
  final bool postPermissionEnabled;
  final bool channelEnabled;
}

class NotificationPromptInfo {
  const NotificationPromptInfo({
    required this.runtime,
    required this.attempted,
    required this.rationale,
    required this.granted,
  });
  final bool runtime, attempted, rationale, granted;
}

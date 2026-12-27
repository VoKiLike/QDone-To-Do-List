import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/notifications/notification_service.dart';

final reminderPermissionGateProvider = Provider<ReminderPermissionGate>(
  (ref) => ReminderPermissionGate(ref.watch(notificationServiceProvider)),
);

enum ReminderAccessStatus { ready, blocked, channelBlocked, unavailable }

class ReminderAccessResult {
  const ReminderAccessResult(this.status, {this.exactAlarmsEnabled = false});

  final ReminderAccessStatus status;
  final bool exactAlarmsEnabled;

  bool get canOpenSettings =>
      status == ReminderAccessStatus.blocked ||
      status == ReminderAccessStatus.channelBlocked;

  String get message => switch (status) {
    ReminderAccessStatus.ready =>
      exactAlarmsEnabled
          ? 'Системные уведомления разрешены.'
          : 'Уведомления разрешены. Без точных сигналов Android может напомнить позже.',
    ReminderAccessStatus.blocked =>
      'Уведомления QDone выключены в Android. Напоминание не появится.',
    ReminderAccessStatus.channelBlocked =>
      'Канал «Задачи QDONE» выключен. Включите его в настройках уведомлений Android.',
    ReminderAccessStatus.unavailable =>
      'Не удалось проверить доступ к уведомлениям. Проверьте раздел «Напоминания».',
  };
}

/// Foreground entry or a deliberate user action may request access. Merely
/// inspecting capabilities, importing tasks or running a worker never prompts.
class ReminderPermissionGate {
  ReminderPermissionGate(this._service);

  final NotificationService _service;
  Future<ReminderAccessResult>? _pending;

  Future<ReminderAccessResult> inspect() async {
    try {
      final status = await _service.capabilityStatus();
      return ReminderAccessResult(
        !status.postPermissionEnabled
            ? ReminderAccessStatus.blocked
            : !status.channelEnabled
            ? ReminderAccessStatus.channelBlocked
            : ReminderAccessStatus.ready,
        exactAlarmsEnabled: status.exactAlarmsEnabled,
      );
    } catch (_) {
      return const ReminderAccessResult(ReminderAccessStatus.unavailable);
    }
  }

  /// Foreground entry or the first save may ask once per install. Further
  /// requests are possible only via an explicit Enable button and if Android
  /// says a rationale/retry is possible. Settings opens only on a separate tap.
  Future<ReminderAccessResult> check({bool explicit = false}) {
    return _pending ??= _run(explicit).whenComplete(() => _pending = null);
  }

  Future<ReminderAccessResult> _run(bool explicit) async {
    final initial = await inspect();
    if (initial.status != ReminderAccessStatus.blocked) return initial;
    try {
      final info = await _service.notificationPromptInfo();
      if (!info.runtime ||
          info.granted ||
          (info.attempted && !(explicit && info.rationale))) {
        return initial;
      }
      if (!info.attempted && !await _service.markNotificationPromptAttempt()) {
        // Another foreground gate already claimed this install prompt.
        return initial;
      }
      await _service.requestPermissions();
      // The OS sheet may have been dismissed, or the task channel disabled;
      // never equate a plugin success flag with notification delivery.
      return inspect();
    } catch (_) {
      return const ReminderAccessResult(ReminderAccessStatus.unavailable);
    }
  }
}

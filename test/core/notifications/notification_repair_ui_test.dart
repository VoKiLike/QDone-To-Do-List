import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/features/settings/presentation/pages/menu_page.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('manual repair reports partial installation instead of success', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final scheduler = _PartialScheduler();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          notificationSchedulerProvider.overrideWithValue(scheduler),
          notificationServiceProvider.overrideWithValue(_EnabledPlatform()),
          tasksControllerProvider.overrideWith(
            (ref) => TasksController(_UnusedRepository(), scheduler),
          ),
          completedTasksPageProvider.overrideWith((ref) async => <Task>[]),
        ],
        child: const MaterialApp(home: MenuPage()),
      ),
    );
    // V3: diagnostics are lazy; opening Menu must not fetch reminder state
    // until the user actually enters this settings page.
    final alarmsRow = find.text('Напоминания');
    await tester.ensureVisible(alarmsRow);
    await tester.tap(alarmsRow);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final repair = find.text('Восстановить расписание');
    await tester.ensureVisible(repair);
    await tester.pump();
    await tester.tap(repair);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(scheduler.forced, true);
    expect(
      find.text('Запланировано: 1. Не удалось запланировать: 1.'),
      findsOneWidget,
    );
    expect(find.text('Не удалось запланировать'), findsOneWidget);
    expect(find.textContaining('Расписание восстановлено'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _PartialScheduler extends Fake implements NotificationScheduler {
  bool forced = false;
  static const partial = NotificationSchedulerStatus(
    scheduledCount: 1,
    maxScheduledCount: 48,
    lastSyncedAt: null,
    failedCount: 1,
  );

  @override
  Future<NotificationSchedulerStatus> status() async => partial;

  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async {
    forced = forceReset;
    return partial;
  }
}

class _EnabledPlatform extends Fake implements NotificationService {
  @override
  Future<NotificationCapabilityStatus> capabilityStatus() async =>
      const NotificationCapabilityStatus(
        notificationsEnabled: true,
        exactAlarmsEnabled: true,
      );
}

// The menu reads task history through the two overridden providers above.
class _UnusedRepository extends Fake implements TaskRepository {}

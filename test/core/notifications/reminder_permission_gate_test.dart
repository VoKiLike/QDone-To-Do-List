import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/widgets/qdone_modal_presenter.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';

class _OS extends Fake implements NotificationService {
  bool posting = false, channel = true, exact = true, runtime = true;
  bool granted = false, attempted = false, rationale = false, allow = false;
  bool fails = false;
  int requests = 0, infoReads = 0, settings = 0;
  Completer<void>? dialog;
  @override
  Future<NotificationCapabilityStatus> capabilityStatus() async {
    if (fails) throw StateError('unavailable');
    return NotificationCapabilityStatus(
      notificationsEnabled: posting && channel,
      postPermissionEnabled: posting,
      channelEnabled: channel,
      exactAlarmsEnabled: exact,
    );
  }

  @override
  Future<NotificationPromptInfo> notificationPromptInfo() async {
    infoReads++;
    return NotificationPromptInfo(
      runtime: runtime,
      attempted: attempted,
      rationale: rationale,
      granted: granted,
    );
  }

  @override
  Future<bool> markNotificationPromptAttempt() async => attempted = true;
  @override
  Future<bool> requestPermissions() async {
    requests++;
    await dialog?.future;
    return posting = granted = allow;
  }

  @override
  Future<bool> openAndroidNotificationSettings() async {
    settings++;
    return true;
  }
}

void main() {
  test(
    'inspection never prompts; first save asks once across engine instances',
    () async {
      final s = _OS();
      final gate = ReminderPermissionGate(s);
      expect((await gate.inspect()).status, ReminderAccessStatus.blocked);
      expect(s.infoReads, 0);
      expect(s.requests, 0);
      expect((await gate.check()).canOpenSettings, true);
      expect(s.requests, 1);
      expect(s.attempted, true);
      s.rationale = true;
      final again = ReminderPermissionGate(s);
      expect((await again.check()).status, ReminderAccessStatus.blocked);
      expect(s.requests, 1);
      s.allow = true;
      expect(
        (await again.check(explicit: true)).status,
        ReminderAccessStatus.ready,
      );
      expect(s.requests, 2);
      expect(s.settings, 0);
    },
  );

  test(
    'blocked policy/dismissed/final denial does not loop; grant in settings is re-read',
    () async {
      final s = _OS()..attempted = true;
      final gate = ReminderPermissionGate(s);
      expect((await gate.check(explicit: true)).canOpenSettings, true);
      expect(s.requests, 0);
      s.posting = true;
      s.exact = false;
      final granted = await gate.inspect();
      expect(granted.status, ReminderAccessStatus.ready);
      expect(granted.message, contains('позже'));
      expect(s.settings, 0);
    },
  );

  test(
    'legacy blocked app, allowed permission with OS switch off, blocked channel are not runtime requests',
    () async {
      final s = _OS()..runtime = false;
      final gate = ReminderPermissionGate(s);
      expect((await gate.check()).status, ReminderAccessStatus.blocked);
      s.runtime = true;
      s.granted = true;
      expect(
        (await gate.check(explicit: true)).status,
        ReminderAccessStatus.blocked,
      );
      s.posting = true;
      s.channel = false;
      expect(
        (await gate.check(explicit: true)).status,
        ReminderAccessStatus.channelBlocked,
      );
      expect(s.requests, 0);
      expect(s.settings, 0);
    },
  );

  test(
    'racing save and explicit Enable share exactly one system request',
    () async {
      final s = _OS()
        ..allow = true
        ..dialog = Completer<void>();
      final gate = ReminderPermissionGate(s);
      final a = gate.check(), b = gate.check(explicit: true);
      expect(identical(a, b), true);
      s.dialog!.complete();
      expect((await a).status, ReminderAccessStatus.ready);
      expect(s.requests, 1);
    },
  );

  test('capability error never masquerades as a working reminder', () async {
    final s = _OS()..fails = true;
    expect(
      (await ReminderPermissionGate(s).check()).status,
      ReminderAccessStatus.unavailable,
    );
    expect(s.requests, 0);
  });

  for (final (label, reminders, answer) in [
    ('denied', true, false),
    ('granted', true, true),
    ('no reminder', false, false),
  ]) {
    testWidgets('actual task save: $label; one task, no surprise settings', (
      tester,
    ) async {
      final s = _OS()..allow = answer;
      final saved = <TaskFormValue>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () => QDoneModalPresenter.showSheet<void>(
                  context: ctx,
                  builder: (_) => TaskFormSheet(
                    initialTitle: 'Подготовить урок',
                    initialDate: DateTime.now().add(const Duration(days: 2)),
                    notificationsEnabled: reminders,
                    notificationService: s,
                    onSubmit: (task) async {
                      saved.add(task);
                    },
                  ),
                ),
                child: const Text('Новая задача'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Новая задача'));
      await tester.pumpAndSettle();
      expect(s.requests, 0);
      await tester.tap(find.text('Создать задачу'));
      await tester.pumpAndSettle();
      expect(saved, hasLength(1));
      expect(saved.single.reminderTimes.isNotEmpty, reminders);
      expect(s.requests, reminders ? 1 : 0);
      expect(s.settings, 0);
      if (reminders && !answer) {
        expect(find.textContaining('Задача сохранена.'), findsOneWidget);
        await tester.tap(find.text('Настройки'));
        await tester.pumpAndSettle();
        expect(s.settings, 1);
      }
    });
  }
}

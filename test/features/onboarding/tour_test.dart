import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/qdone_app.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/features/onboarding/presentation/qdone_tour.dart';
import 'package:qdone/features/onboarding/presentation/tour_invitation.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/settings/presentation/pages/menu_page.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/painted_transition.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;

class _Gate extends Fake implements ReminderPermissionGate {
  int prompts = 0;
  bool allow = false;
  @override
  Future<ReminderAccessResult> inspect() async => ReminderAccessResult(
    allow ? ReminderAccessStatus.ready : ReminderAccessStatus.blocked,
  );
  @override
  Future<ReminderAccessResult> check({bool explicit = false}) async {
    expect(explicit, isTrue);
    prompts++;
    return inspect();
  }
}

class _Harness {
  _Harness(this.prefs, this.db, this.repo, this.gate);
  final SharedPreferences prefs;
  final QDoneDatabase db;
  final LocalTaskRepository repo;
  final _Gate gate;
  late ProviderContainer container;
  void mountContainer() {
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        taskRepositoryProvider.overrideWithValue(repo),
        notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
        reminderPermissionGateProvider.overrideWithValue(gate),
      ],
    );
  }

  Future<void> start(WidgetTester t, {String path = '/tasks'}) async {
    mountContainer();
    appRouter.go(path);
    await t.pumpWidget(
      UncontrolledProviderScope(container: container, child: const QDoneApp()),
    );
    await t.pumpRouteFrames();
    await t.pumpRouteFrames();
  }

  Future<void> stop(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    container.dispose();
  }
}

Future<_Harness> _open(
  WidgetTester t, {
  Size size = const Size(390, 844),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = QDoneDatabase(NativeDatabase.memory());
  final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
  await t.runAsync(() => repo.initialize());
  final h = _Harness(prefs, db, repo, _Gate());
  await h.start(t);
  return h;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await Scrollable.ensureVisible(t.element(f), alignment: .5);
  await t.pumpRouteFrames();
  await t.tap(f);
  await t.pumpRouteFrames();
  expect(t.takeException(), isNull);
}

void main() {
  testWidgets(
    'invite dismisses once and classic or modern Menu can always replay',
    (t) async {
      final h = await _open(t);
      try {
        expect(find.text('Знакомство с QDone'), findsOneWidget);
        await _tap(t, find.byKey(const ValueKey('tour-dismiss-invitation')));
        expect(h.prefs.getBool(tourAcknowledgedKey), isTrue);
        await h.stop(t);
        await h.start(t);
        expect(find.text('Знакомство с QDone'), findsNothing);
        for (final style in InterfaceStyle.values) {
          await h.container
              .read(settingsControllerProvider.notifier)
              .setInterfaceStyle(style);
          appRouter.go('/menu');
          await t.pumpRouteFrames();
          final entry = find.text('Экскурсия по QDone');
          if (entry.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              entry,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await _tap(t, entry);
          expect(find.byType(QDoneTour), findsOneWidget);
          expect(find.text('Первая задача'), findsOneWidget);
          await _tap(t, find.byTooltip('Завершить экскурсию'));
          expect(appRouter.state.uri.path, '/menu');
        }
        expect(h.gate.prompts, 0);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
  );

  testWidgets(
    'guided real task/cancel, explicit permission, actual theme and widget, no training rows',
    (t) async {
      final h = await _open(t);
      final next = find.byKey(const ValueKey('tour-next'));
      final practice = find.byKey(const ValueKey('tour-practice'));
      try {
        await _tap(t, find.text('Знакомство с QDone'));
        expect(h.prefs.getBool(tourAcknowledgedKey), isTrue);
        await _tap(t, practice);
        expect(find.byType(TaskFormSheet), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpRouteFrames();
        expect(
          find.textContaining('Новая задача не добавлена'),
          findsOneWidget,
        );
        expect(await t.runAsync(h.repo.readCounts).then((c) => c!.total), 0);
        await _tap(t, next);
        expect(h.gate.prompts, 0);
        await _tap(t, practice);
        expect(h.gate.prompts, 1);
        expect(find.text('Настройки Android'), findsOneWidget);
        await _tap(t, next);
        await _tap(t, practice);
        expect(find.byType(CustomizationPage), findsOneWidget);
        await _tap(t, find.text('Индиго'));
        expect(
          h.container
              .read(settingsControllerProvider)
              .requireValue
              .themeMode
              .label,
          'Индиго',
        );
        await t.binding.handlePopRoute();
        await t.pumpRouteFrames();
        expect(find.text('Свой QDone'), findsOneWidget);
        await _tap(t, next);
        await _tap(t, practice);
        expect(find.byType(AndroidWidgetPreferencesPage), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpRouteFrames();
        await _tap(t, next);
        expect(find.byType(QDoneTour), findsNothing);
        expect(appRouter.state.uri.path, '/tasks');
        expect(find.text('Знакомство с QDone'), findsNothing);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
  );

  testWidgets(
    'narrow reduced-motion large-text tour: all steps reachable without prompting',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final h = await _open(t, size: const Size(320, 740));
      try {
        await _tap(t, find.text('Знакомство с QDone'));
        for (final label in [
          'Первая задача',
          'Напоминание вовремя',
          'Свой QDone',
          'План на рабочем столе',
        ]) {
          expect(find.text(label), findsOneWidget);
          final next = find.byKey(const ValueKey('tour-next'));
          if (next.evaluate().isEmpty) await t.scrollUntilVisible(next, 150);
          await _tap(t, next);
        }
        expect(h.gate.prompts, 0);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
  );
}

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/qdone_app.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:qdone/features/onboarding/presentation/tour_targets.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';

import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/painted_transition.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;

class _Gate extends Fake implements ReminderPermissionGate {
  int prompts = 0;
  int launchChecks = 0;
  bool allow = false;
  @override
  Future<ReminderAccessResult> inspect() async => ReminderAccessResult(
    allow ? ReminderAccessStatus.ready : ReminderAccessStatus.blocked,
  );
  @override
  Future<ReminderAccessResult> check({bool explicit = false}) async {
    if (explicit) {
      prompts++;
    } else {
      launchChecks++;
    }
    return inspect();
  }
}

class _Harness {
  _Harness(this.prefs, this.db, this.repo, this.gate);
  final SharedPreferences prefs;
  final QDoneDatabase db;
  final LocalTaskRepository repo;
  final _Gate gate;
  final frame = GlobalKey();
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
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(key: frame, child: const QDoneApp()),
      ),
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

final _hole = find.byKey(const ValueKey('tour-target-hole'));
final _overlay = find.byKey(const ValueKey('tour-live-overlay'));
final _next = find.byKey(const ValueKey('tour-next'));
final _back = find.byKey(const ValueKey('tour-back'));
final _skip = find.byKey(const ValueKey('tour-skip'));

Future<void> _settle(WidgetTester t) async {
  await t.pumpRouteFrames();
  await t.pumpRouteFrames();
  await t.pumpRouteFrames();
  expect(t.takeException(), isNull);
}

Future<void> _control(WidgetTester t, Finder f) async {
  final panel = find.byKey(const ValueKey('tour-tooltip'));
  if (f.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(t.element(f), alignment: .65);
    await t.pumpRouteFrames();
  }
  expect(panel, findsOneWidget);
  await t.tap(f);
  await _settle(t);
}

void _marks(WidgetTester t, TourTarget target) {
  expect(_hole, findsOneWidget, reason: 'Missing hole for ${target.name}');
  final r = t.getRect(_hole), real = t.getRect(find.byKey(target.key));
  expect(
    r.contains(real.center),
    isTrue,
    reason: '$target: $r must contain center of $real',
  );
  final tooltip = t.getRect(find.byKey(const ValueKey('tour-tooltip')));
  expect(r.overlaps(tooltip), isFalse, reason: '$target: $r / $tooltip');
}

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  final dir = Platform.environment['QDONE_TOUR_SCREENSHOT_DIR'];
  if (dir == null) return;
  await t.runAsync(() async {
    final im =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await im.toByteData(format: ui.ImageByteFormat.png);
    await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    im.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, path) in [
      ('QDoneBrand', 'assets/fonts/Orbitron-VariableFont_wght.ttf'),
      ('QDoneText', 'assets/fonts/Onest-400.ttf'),
      ('QDoneText', 'assets/fonts/Onest-600.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  testWidgets(
    'foreground install check runs without starting the tour or opening a task',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final h = await _open(t);
      try {
        expect(h.gate.launchChecks, 1);
        expect(h.gate.prompts, 0);
        await _tap(t, find.byKey(const ValueKey('tour-dismiss-invitation')));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await _settle(t);
        expect(h.gate.launchChecks, 1);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'invite dismisses once and classic or modern Menu can always replay spotlight in live Home',
    (t) async {
      final h = await _open(t);
      try {
        await _tap(t, find.byKey(const ValueKey('tour-dismiss-invitation')));
        await h.stop(t);
        await h.start(t);
        expect(find.text('Знакомство с QDone'), findsNothing);
        for (final style in InterfaceStyle.values) {
          await h.container
              .read(settingsControllerProvider.notifier)
              .setInterfaceStyle(style);
          appRouter.go('/menu');
          await _settle(t);
          final entry = find.text('Экскурсия по QDone');
          if (entry.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              entry,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await _tap(t, entry);
          await _settle(t);
          expect(appRouter.state.uri.path, '/tasks');
          _marks(t, TourTarget.add);
          await _control(t, _skip);
          expect(_overlay, findsNothing);
        }
        expect(h.gate.prompts, 0);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
  );

  testWidgets(
    'real control geometry, real permission and palette taps, route and sheet back, no implicit writes',
    (t) async {
      final h = await _open(t);
      try {
        await _tap(t, find.text('Знакомство с QDone'));
        await _settle(t);
        _marks(t, TourTarget.add);
        await _capture(t, h.frame, '01-home');
        await t.tap(_hole);
        await _settle(t);
        expect(find.byType(TaskFormSheet), findsOneWidget);
        _marks(t, TourTarget.name);
        await _capture(t, h.frame, '02-form');
        await t.binding.handlePopRoute();
        await _settle(t);
        _marks(t, TourTarget.add);
        await _control(t, _next);
        _marks(t, TourTarget.name);
        await _control(t, _next);
        _marks(t, TourTarget.plan);
        expect(find.byType(TaskFormSheet), findsNothing);
        await _control(t, _next);
        _marks(t, TourTarget.dock);
        await _control(t, _next);
        _marks(t, TourTarget.permission);
        expect(h.gate.prompts, 0);
        await t.tapAt(t.getCenter(find.byKey(TourTarget.permission.key)));
        await _settle(t);
        expect(
          h.gate.prompts,
          1,
          reason: 'the hole must pass the real tap to the real button',
        );
        await _control(t, _next);
        _marks(t, TourTarget.settingsLink);
        await _control(t, _next);
        _marks(t, TourTarget.palette);
        expect(appRouter.state.uri.path, '/menu/customization');
        await t.tap(find.text('Индиго'));
        await _settle(t);
        expect(
          h.container
              .read(settingsControllerProvider)
              .requireValue
              .themeMode
              .label,
          'Индиго',
        );
        await _capture(t, h.frame, '03-palette');
        await _control(t, _next);
        _marks(t, TourTarget.navStyle);
        await _control(t, _back);
        _marks(t, TourTarget.palette);
        await _control(t, _next);
        await _control(t, _next);
        _marks(t, TourTarget.widgetMode);
        await _control(t, _next);
        expect(_overlay, findsNothing);
        expect(await t.runAsync(h.repo.readCounts).then((c) => c!.total), 0);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
  );

  testWidgets(
    'real editor takeover keeps typed draft and makes no reminder request',
    (t) async {
      final h = await _open(t);
      try {
        await _tap(t, find.text('Знакомство с QDone'));
        await _settle(t);
        await _control(t, _next);
        _marks(t, TourTarget.name);
        await t.tap(_hole);
        await _settle(t);
        expect(_overlay, findsNothing);
        expect(find.byType(TaskFormSheet), findsOneWidget);
        await t.enterText(find.byKey(TourTarget.name.key), 'Позвонить в музей');
        expect(find.text('Позвонить в музей'), findsOneWidget);
        expect(await t.runAsync(h.repo.readCounts).then((c) => c!.total), 0);
        expect(h.gate.prompts, 0);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
  );

  testWidgets(
    '320dp reduced motion and 200% font, sidebar and all nine real targets remain usable',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final h = await _open(t, size: const Size(320, 740));
      try {
        final settings = h.container.read(settingsControllerProvider.notifier);
        await settings.update(
          h.container
              .read(settingsControllerProvider)
              .requireValue
              .copyWith(dockStyle: DockStyle.sidebar),
        );
        await _settle(t);
        await _tap(t, find.text('Знакомство с QDone'));
        await _settle(t);
        for (final stop in TourStop.values) {
          _marks(
            t,
            stop == TourStop.navigation ? TourTarget.burger : stop.target,
          );
          expect(
            find.descendant(
              of: _overlay,
              matching: find.byType(BackdropFilter),
            ),
            findsNothing,
          );
          await _control(t, _next);
        }
        expect(h.gate.prompts, 0);
        expect(_overlay, findsNothing);
      } finally {
        await h.stop(t);
        await h.db.close();
      }
    },
  );
}

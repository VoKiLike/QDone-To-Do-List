import '../../support/painted_transition.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/qdone_app.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _add = find.byTooltip('Создать задачу');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (name, path) in [
      ('QDoneBrand', 'assets/fonts/Orbitron-VariableFont_wght.ttf'),
      ('QDoneText', 'assets/fonts/Onest-400.ttf'),
      ('QDoneText', 'assets/fonts/Onest-600.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(name)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final mode in [AppThemeMode.light, AppThemeMode.indigo]) {
    testWidgets(
      'the inlaid plus and the internal light animate once in ${mode.name}',
      (tester) async {
        await _openTasks(tester, mode: mode, demoTasks: true);
        final target = tester.getSize(_add);
        expect(target.width, greaterThanOrEqualTo(140));
        expect(target.height, greaterThanOrEqualTo(60));
        expect(find.byKey(const ValueKey('add-task-cut-sign')), findsOneWidget);
        final rest = await _frame(tester, export: '${mode.name}-rest');
        await _screen(tester, '${mode.name}-home-rest');
        final labelColor = tester
            .widget<Text>(find.text('Задача'))
            .style!
            .color!;
        expect(_labelContrast(rest, labelColor), greaterThanOrEqualTo(4.5));
        await _waitForCue(tester, rest);
        await tester.pump(const Duration(milliseconds: 220));
        final active = await _frame(tester, export: '${mode.name}-cue');
        await _screen(tester, '${mode.name}-home-cue');
        var keyPixels = 0;
        expect(active.width, rest.width);
        expect(active.height, rest.height);
        for (var byte = 0; byte < active.pixels.length; byte += 4) {
          if (!_pixelChanged(rest, active, byte)) continue;
          final pixel = byte ~/ 4;
          final y = pixel ~/ active.width;
          final x = pixel % active.width;
          if (x > active.width * .08 &&
              x < active.width * .34 &&
              y > active.height * .21 &&
              y < active.height * .79) {
            keyPixels++;
          }
        }
        expect(
          keyPixels,
          greaterThan(55),
          reason: 'The visible inset/sign moves; not merely a 1px outline.',
        );
        // Sample later, when the same light has left the key and reaches the
        // right-hand shoulder. An early frame should not light that end yet.
        await tester.pump(const Duration(milliseconds: 260));
        final shoulder = await _frame(tester, export: '${mode.name}-travel');
        var shoulderPixels = 0;
        for (var byte = 0; byte < shoulder.pixels.length; byte += 4) {
          if (!_pixelChanged(rest, shoulder, byte)) continue;
          final pixel = byte ~/ 4,
              y = pixel ~/ shoulder.width,
              x = pixel % shoulder.width;
          if (x >= shoulder.width * .34 && y < shoulder.height * .27) {
            shoulderPixels++;
          }
        }
        expect(
          shoulderPixels,
          greaterThan(20),
          reason: 'Light carries across the inside shoulder after the key.',
        );
        expect(_paintScale(tester), 1); // invitation never moves the button
        await tester.pump(const Duration(milliseconds: 850));
        expect(listEquals((await _frame(tester)).pixels, rest.pixels), isTrue);
        final hold = await tester.startGesture(tester.getCenter(_add));
        await _hold(tester);
        final pressed = await _frame(tester);
        expect(_labelContrast(pressed, labelColor), greaterThanOrEqualTo(4.5));
        expect(
          _labelContrast(pressed, labelColor),
          isNot(_labelContrast(rest, labelColor)),
        );
        await hold.cancel();
        await tester.pumpRouteFrames();
        await tester.tap(find.text('Меню').last);
        await tester.pumpRouteFrames();
        await tester.tap(find.text('Задачи').last);
        await tester.pumpRouteFrames();
        await tester.pump(const Duration(milliseconds: 1250));
        await tester.pump(const Duration(milliseconds: 300));
        expect(listEquals((await _frame(tester)).pixels, rest.pixels), isTrue);
      },
    );
  }

  testWidgets('home header stays reachable and frosts only after scrolling', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 31, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 31, bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await _openTasks(tester, size: const Size(360, 600), demoTasks: true);
    final start = tester.getRect(_add);
    expect(start.top, greaterThanOrEqualTo(31));
    expect(find.byKey(const ValueKey('home-masthead-frost')), findsNothing);
    final list = find.byKey(const PageStorageKey<String>('tasks-scroll'));
    await tester.drag(list, const Offset(0, -460));
    await tester.pumpRouteFrames();
    expect(tester.getRect(_add), start);
    expect(_add.hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('home-masthead-frost')), findsOneWidget);
    final feather = find.byKey(const ValueKey('home-masthead-feather'));
    expect(tester.getSize(feather).height, 16);
    final decoration =
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: feather,
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;
    expect(
      decoration.gradient!.colors.last.a,
      0,
      reason: 'The header tint must fade out, not end in a solid edge.',
    );
    await _screen(tester, 'wave-home-pinned');
    await tester.tap(_add);
    await tester.pumpRouteFrames();
    expect(find.byType(TaskFormSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final dock in ['liquid', 'frost']) {
    testWidgets('the viewport continues behind $dock; last section clears it', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(top: 31, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 31, bottom: 24);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await _openTasks(
        tester,
        size: const Size(390, 750),
        dock: dock,
        mode: AppThemeMode.indigo,
        demoTasks: true,
      );
      final scroll = find.byKey(const PageStorageKey<String>('tasks-scroll'));
      final tab = find.bySemanticsLabel('Календарь');
      expect(
        tester.getBottomLeft(scroll).dy,
        750,
        reason:
            'Wave and glass must overlay the viewport, not reserve a strip.',
      );
      await _screen(tester, '$dock-home');
      // Stop midway through a real drag: content should still paint through
      // the soft edge, screenshotting a settled end would show the tail inset.
      await tester.drag(scroll, const Offset(0, -180));
      await tester.pumpRouteFrames();
      await _screen(tester, '$dock-home-scrolled');
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpRouteFrames();
      final last = find.text('Архив выполненных');
      expect(last.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(last).dy,
        lessThan(tester.getTopLeft(tab).dy),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'a press pauses but does not permanently consume later invitations',
    (tester) async {
      await _openTasks(tester);
      final pointer = await tester.startGesture(tester.getCenter(_add));
      await _hold(tester);
      await pointer.cancel();
      await tester.pumpRouteFrames();
      final rest = await _frame(tester);
      await tester.pump(const Duration(seconds: 5));
      expect(listEquals((await _frame(tester)).pixels, rest.pixels), isTrue);
      await _waitForCue(tester, rest);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a blocked launch surface waits until the button can be tapped', (
    tester,
  ) async {
    final block = ValueNotifier(true);
    addTearDown(block.dispose);
    await _openTasks(tester, block: block);
    final rest = await _frame(tester);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      expect(listEquals((await _frame(tester)).pixels, rest.pixels), isTrue);
    }
    block.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(listEquals((await _frame(tester)).pixels, rest.pixels), isTrue);
    await _waitForCue(tester, rest);
  });

  testWidgets(
    'the real add button compresses only on press and recovers on cancel',
    (tester) async {
      await _openTasks(tester);
      expect(find.text('Задача'), findsOneWidget);
      final start = tester.getRect(_add);
      expect(start.height, greaterThanOrEqualTo(60));
      expect(start.width, greaterThanOrEqualTo(140));
      expect(_paintScale(tester), 1);
      await tester.pump(const Duration(seconds: 5)); // no idle pulse
      expect(_paintScale(tester), 1);

      final pointer = await tester.startGesture(
        Offset(start.right - 1, start.center.dy),
      );
      await _hold(tester);
      expect(_paintScale(tester), closeTo(0.96, 0.001));
      expect(
        tester.getRect(_add),
        start,
      ); // visual compression never shrinks the touch target
      expect(find.byType(TaskFormSheet), findsNothing);
      await pointer.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(_paintScale(tester), inExclusiveRange(0.96, 1.0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_paintScale(tester), 1);
      expect(find.byType(TaskFormSheet), findsNothing);
    },
  );

  testWidgets(
    'opening during the glint cancels it; quick taps open one real sheet',
    (tester) async {
      await _openTasks(tester);
      final rest = await _frame(tester);
      await _waitForCue(tester, rest);
      final target = tester.getCenter(_add);
      await tester.tapAt(target);
      await tester.tapAt(target);
      await tester.pumpRouteFrames();
      expect(find.byType(TaskFormSheet, skipOffstage: false), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpRouteFrames();
      expect(find.byType(TaskFormSheet, skipOffstage: false), findsNothing);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(listEquals((await _frame(tester)).pixels, rest.pixels), isTrue);
      await tester.tap(_add);
      await tester.pumpRouteFrames();
      expect(find.byType(TaskFormSheet, skipOffstage: false), findsOneWidget);
    },
  );

  testWidgets(
    'reduced motion and 200% font keep an accessible 48dp button at 320dp',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _openTasks(tester, size: const Size(320, 720));
      expect(find.text('Задача'), findsNothing);
      expect(tester.getSize(_add).shortestSide, greaterThanOrEqualTo(48));
      final rest = await _frame(tester);
      await tester.pump(const Duration(milliseconds: 1350));
      await tester.pump(const Duration(milliseconds: 320));
      expect(listEquals((await _frame(tester)).pixels, rest.pixels), isTrue);
      final semantics = tester.getSemantics(
        find.bySemanticsLabel('Создать задачу'),
      );
      expect(semantics.flagsCollection.isButton, isTrue);
      final pointer = await tester.startGesture(tester.getCenter(_add));
      await _hold(tester);
      expect(_paintScale(tester), 1);
      await pointer.cancel();
      await tester.pumpRouteFrames();
      expect(_paintScale(tester), 1);
      expect(tester.takeException(), isNull);
    },
  );
}

bool _pixelChanged(_Frame a, _Frame b, int i) =>
    a.pixels[i] != b.pixels[i] ||
    a.pixels[i + 1] != b.pixels[i + 1] ||
    a.pixels[i + 2] != b.pixels[i + 2];

typedef _Frame = ({int width, int height, Uint8List pixels});

double _labelContrast(_Frame frame, Color text) {
  // Bottom-center sample is inside the real rasterized fill, below icon/text.
  final index = 4 * (frame.width * (frame.height - 15) + frame.width ~/ 2);
  final fill = Color.fromARGB(
    255,
    frame.pixels[index],
    frame.pixels[index + 1],
    frame.pixels[index + 2],
  );
  final a = fill.computeLuminance();
  final b = text.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

Future<_Frame> _frame(WidgetTester tester, {String? export}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.descendant(of: _add, matching: find.byType(RepaintBoundary)).first,
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final dir = Platform.environment['QDONE_ADD_FRAMES_DIR'];
      if (export != null && dir != null && dir.isNotEmpty) {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await Directory(dir).create(recursive: true);
        await File('$dir/$export.png').writeAsBytes(png.buffer.asUint8List());
      }
      return (
        width: image.width,
        height: image.height,
        pixels: data.buffer.asUint8List(),
      );
    } finally {
      image.dispose();
    }
  }))!;
}

Future<void> _screen(WidgetTester tester, String name) async {
  final dir = Platform.environment['QDONE_ADD_FRAMES_DIR'];
  if (dir == null || dir.isEmpty) return;
  final layer = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('add-design-app-frame')),
  );
  await tester.runAsync(() async {
    final image = await layer.toImage(pixelRatio: 2);
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(dir).create(recursive: true);
      await File('$dir/$name.png').writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Future<void> _waitForCue(WidgetTester tester, _Frame rest) async {
  for (var i = 0; i < 19; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (!listEquals((await _frame(tester)).pixels, rest.pixels)) return;
  }
  fail('No painted invitation after the normal first-entry delay.');
}

Future<void> _hold(WidgetTester tester) async {
  // Allow the native Material gesture recognizer to resolve against scrolling.
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pump(const Duration(milliseconds: 90));
}

double _paintScale(WidgetTester tester) => tester
    .widget<Transform>(
      find.descendant(
        of: _add,
        matching: find.byWidgetPredicate(
          (widget) => widget is Transform && !widget.transformHitTests,
        ),
      ),
    )
    .transform
    .entry(0, 0);

Future<void> _openTasks(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  AppThemeMode mode = AppThemeMode.dark,
  ValueNotifier<bool>? block,
  bool demoTasks = false,
  String dock = 'liquid',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({
    WidgetStorageContract.settingsKey: jsonEncode({
      'themeMode': mode.name,
      'dockStyle': dock,
    }),
  });
  final prefs = await SharedPreferences.getInstance();
  final database = QDoneDatabase(NativeDatabase.memory());
  final repository = LocalTaskRepository(database, TaskLocalDataSource(prefs));
  await tester.runAsync(() async {
    await repository.initialize();
    if (demoTasks) {
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      const cat = TaskCategory(
        id: 'work',
        name: 'Проект',
        colorValue: 0xFF52A880,
      );
      await repository.saveAll([
        Task(
          id: 'done-demo',
          title: 'Собрать план',
          createdAt: day,
          dueDate: day,
          dueTime: const TimeOfDay(hour: 10, minute: 0),
          category: cat,
          status: TaskStatus.completed,
          completedAt: now,
        ),
        Task(
          id: 'open-demo',
          title: 'Проверить макет',
          createdAt: day,
          dueDate: day,
          dueTime: const TimeOfDay(hour: 23, minute: 57),
          category: cat,
        ),
      ]);
    }
  });
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      taskRepositoryProvider.overrideWithValue(repository),
      notificationSchedulerProvider.overrideWithValue(_SilentScheduler()),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await database.close();
  });
  appRouter.go('/tasks');
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: const ValueKey('add-design-app-frame'),
        child: block == null
            ? const QDoneApp()
            : ValueListenableBuilder<bool>(
                valueListenable: block,
                child: const QDoneApp(),
                builder: (_, blocking, app) =>
                    AbsorbPointer(absorbing: blocking, child: app),
              ),
      ),
    ),
  );
  await tester.pumpRouteFrames();
}

class _SilentScheduler extends Fake implements NotificationScheduler {
  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async => const NotificationSchedulerStatus(
    scheduledCount: 0,
    maxScheduledCount: 48,
    lastSyncedAt: null,
  );
}

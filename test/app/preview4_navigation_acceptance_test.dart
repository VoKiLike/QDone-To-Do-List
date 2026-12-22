import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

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
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/tasks/subtask_storage_test.dart' show QuietScheduler;
import '../support/painted_transition.dart';

// Real router, shell, pages, persistence and design. Platform task/notification
// services are replaced with a fixed, non-personal fixture for screenshots.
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

  testWidgets(
    'existing preview navigation upgrades to four tabs, preserves chat while switching to the left panel, and reopens after restart',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({
        WidgetStorageContract.settingsKey: jsonEncode(
          const UserSettings(
            dockStyle: DockStyle.frost,
            themeMode: AppThemeMode.indigo,
          ).toJson(),
        ),
      });
      final prefs = await SharedPreferences.getInstance();
      final frame = GlobalKey();
      final fixture = _Tasks();
      ProviderContainer? container;
      Future<void> start(String route) async {
        container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            taskRepositoryProvider.overrideWithValue(fixture),
            notificationSchedulerProvider.overrideWithValue(_QuietScheduler()),
          ],
        );
        appRouter.go(route);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container!,
            child: RepaintBoundary(key: frame, child: const QDoneApp()),
          ),
        );
        await tester.pumpRouteFrames();
        await tester.pumpRouteFrames();
      }

      Future<void> stop() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container?.dispose();
        container = null;
      }

      Future<void> press(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpRouteFrames();
        expect(tester.takeException(), isNull);
      }

      try {
        // Legacy deep link is still valid for Preview 3 users.
        await start('/menu/assistant');
        expect(appRouter.state.uri.path, '/assistant');
        final compose = find.byKey(const ValueKey('assistant-note'));
        expect(compose, findsOneWidget);
        for (final name in ['Задачи', 'Календарь', 'Помощник', 'Меню']) {
          expect(find.byTooltip(name), findsOneWidget);
        }
        await _capture(tester, frame, '01-chat');
        // Emulate IME insets: composer and its action remain reachable without
        // being covered by the software keyboard or an orphaned bottom dock.
        await tester.tap(compose);
        tester.view.viewInsets = const FakeViewPadding(bottom: 286);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpRouteFrames();
        final send = find.byKey(const ValueKey('assistant-send'));
        expect(tester.getRect(compose).bottom, lessThanOrEqualTo(558));
        expect(tester.getRect(send).bottom, lessThanOrEqualTo(558));
        tester.view.resetViewInsets();
        await tester.pumpRouteFrames();
        await tester.enterText(compose, 'Завтра в 10:00 — Проверить смету');
        await tester.pumpRouteFrames();
        await _capture(tester, frame, '01b-chat-active');
        await press(find.byKey(const ValueKey('assistant-send')));
        final review = find.byKey(const ValueKey('assistant-review'));
        expect(review, findsOneWidget);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpRouteFrames();
        await _capture(tester, frame, '02-draft');
        await press(find.byTooltip('Меню'));
        await press(find.text('Кастомизация'));
        final sidebar = find.widgetWithText(ChoiceChip, 'Боковая панель');
        await tester.scrollUntilVisible(
          sidebar,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await press(sidebar);
        expect(appRouter.state.uri.path, '/menu/customization');
        expect(
          container!.read(settingsControllerProvider).requireValue.dockStyle,
          DockStyle.sidebar,
        );
        expect(find.byKey(const ValueKey('frost-active-lens')), findsNothing);
        final open = find.byKey(const ValueKey('qdone-sidebar-open'));
        await press(open);
        // Android back dismisses only the panel, not the underlying branch.
        await tester.binding.handlePopRoute();
        await tester.pumpRouteFrames();
        expect(appRouter.state.uri.path, '/menu/customization');
        await press(open);
        await press(find.text('Задачи').last);
        expect(appRouter.state.uri.path, '/tasks');
        await press(open);
        await _capture(tester, frame, '03-sidebar-indigo');
        await tester.binding.handlePopRoute();
        await tester.pumpRouteFrames();
        expect(appRouter.state.uri.path, '/tasks');
        final settings = container!.read(settingsControllerProvider.notifier);
        await settings.setThemeMode(AppThemeMode.light);
        await tester.pumpRouteFrames();
        await tester.pumpRouteFrames();
        await press(open);
        await _capture(tester, frame, '04-sidebar-light');
        await tester.binding.handlePopRoute();
        await tester.pumpRouteFrames();
        for (final (mode, name) in [
          (AppThemeMode.dark, '05-sidebar-graphite'),
          (AppThemeMode.turquoise, '06-sidebar-turquoise'),
        ]) {
          await settings.setThemeMode(mode);
          await tester.pumpRouteFrames();
          await tester.pumpRouteFrames();
          await press(open);
          await _capture(tester, frame, name);
          await tester.binding.handlePopRoute();
          await tester.pumpRouteFrames();
        }
        await settings.setThemeMode(AppThemeMode.indigo);
        await tester.pumpRouteFrames();
        await press(open);
        await press(find.text('Помощник').last);
        expect(appRouter.state.uri.path, '/assistant');
        expect(review, findsOneWidget);
        await press(open);
        await press(find.text('Новый чат').last);
        expect(appRouter.state.uri.path, '/assistant');
        expect(review, findsNothing);
        expect(compose, findsOneWidget);
        expect(tester.takeException(), isNull);
        await stop();
        await start('/assistant');
        expect(
          find.byKey(const ValueKey('qdone-sidebar-open')),
          findsOneWidget,
        );
        expect(
          container!.read(settingsControllerProvider).requireValue.themeMode,
          AppThemeMode.indigo,
        );
        expect(
          container!.read(settingsControllerProvider).requireValue.dockStyle,
          DockStyle.sidebar,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await stop();
      }
    },
  );
  testWidgets(
    'Preview 7 inline drawer opens by page swipe; real calendar retains its month gesture',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.systemGestureInsets = const FakeViewPadding(
        left: 20,
        right: 20,
      );
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetSystemGestureInsets);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetPadding);
      SharedPreferences.setMockInitialValues({
        WidgetStorageContract.settingsKey: jsonEncode(
          const UserSettings(
            dockStyle: DockStyle.sidebar,
            themeMode: AppThemeMode.indigo,
          ).toJson(),
        ),
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(_Tasks()),
          notificationSchedulerProvider.overrideWithValue(_QuietScheduler()),
        ],
      );
      final frame = GlobalKey();
      appRouter.go('/tasks');
      const hamburger = ValueKey('qdone-sidebar-open');
      const panel = ValueKey('qdone-sidebar-panel');
      Future<void> settle() async {
        await tester.pumpRouteFrames();
        await tester.pumpRouteFrames();
        expect(tester.takeException(), isNull);
      }

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: RepaintBoundary(key: frame, child: const QDoneApp()),
          ),
        );
        await settle();
        for (final (route, label) in [
          ('/tasks', 'Задачи'),
          ('/assistant', 'Помощник'),
          ('/menu', 'Меню'),
          ('/calendar', 'Календарь'),
        ]) {
          appRouter.go(route);
          await settle();
          final trigger = find.byKey(hamburger);
          expect(trigger, findsOneWidget, reason: route);
          final rect = tester.getRect(trigger);
          expect(rect.height, greaterThanOrEqualTo(48));
          expect(
            rect.top,
            inInclusiveRange(24, 56),
            reason: '$label has no second toolbar',
          );
          if (route == '/tasks') {
            await _capture(tester, frame, '07-home-inline');
            // Free area, away from system Back and the narrow opening band.
            await tester.dragFrom(const Offset(90, 250), const Offset(185, 7));
            await settle();
            expect(find.byKey(panel), findsOneWidget);
            await _capture(tester, frame, '08-sidebar-open');
            await tester.binding.handlePopRoute();
            await settle();
          }
        }
        final pager = find.byType(PageView);
        expect(pager, findsOneWidget);
        final months = tester.widget<PageView>(pager).controller!;
        final previous = months.page!;
        // Rightward, same direction as opening. Month takes precedence when
        // gesture starts inside the actual calendar, not just in a test ListView.
        final center = tester.getCenter(pager);
        await tester.timedDragFrom(
          center,
          const Offset(230, 2),
          const Duration(milliseconds: 260),
        );
        await settle();
        expect(find.byKey(panel), findsNothing);
        expect(months.page, lessThan(previous));
        // Going back inside the month strip must also stay a calendar gesture.
        await tester.timedDragFrom(
          center,
          const Offset(-230, -1),
          const Duration(milliseconds: 260),
        );
        await settle();
        expect(months.page, closeTo(previous, .01));
        expect(find.byKey(panel), findsNothing);
        appRouter.go('/tasks');
        await settle();
        final settings = container.read(settingsControllerProvider.notifier);
        for (final (style, id) in [
          (DockStyle.liquid, '09-wave'),
          (DockStyle.frost, '10-glass'),
        ]) {
          await settings.update(
            container
                .read(settingsControllerProvider)
                .requireValue
                .copyWith(dockStyle: style),
          );
          await settle();
          expect(find.byKey(hamburger), findsNothing);
          await _capture(tester, frame, id);
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
      }
    },
  );
  testWidgets(
    'Customization glass covers status inset, pins Back on scroll and keeps both theme palettes; menu sections preserve return',
    (tester) async {
      tester.view.physicalSize = const Size(390, 700);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 27, bottom: 22);
      tester.view.viewPadding = const FakeViewPadding(top: 27, bottom: 22);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        WidgetStorageContract.settingsKey: jsonEncode(
          const UserSettings(
            dockStyle: DockStyle.frost,
            themeMode: AppThemeMode.indigo,
          ).toJson(),
        ),
      });
      final frame = GlobalKey();
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(_Tasks()),
          notificationSchedulerProvider.overrideWithValue(_QuietScheduler()),
        ],
      );
      appRouter.go('/menu');
      Future<void> step() async {
        await tester.pumpRouteFrames();
        await tester.pumpRouteFrames();
        expect(tester.takeException(), isNull);
      }

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: RepaintBoundary(key: frame, child: const QDoneApp()),
          ),
        );
        await step();
        await tester.tap(find.text('Кастомизация'));
        await step();
        final layer = find.byKey(const ValueKey('route-masthead-feather'));
        final back = find.byType(BackButton);
        final title = find.text('Кастомизация');
        final reference = tester.getRect(title);
        expect(tester.getRect(layer).top, 0);
        expect(tester.getRect(back).top, greaterThanOrEqualTo(27));
        expect(
          find.descendant(of: layer, matching: find.byType(BackdropFilter)),
          findsNothing,
        );
        await tester.dragFrom(const Offset(170, 520), const Offset(0, -325));
        await step();
        for (final theme in [AppThemeMode.indigo, AppThemeMode.light]) {
          final notifier = container.read(settingsControllerProvider.notifier);
          await notifier.update(
            container
                .read(settingsControllerProvider)
                .requireValue
                .copyWith(themeMode: theme),
          );
          await step();
          expect(tester.getRect(title), reference);
          expect(
            find.descendant(of: layer, matching: find.byType(BackdropFilter)),
            findsOneWidget,
          );
          await _capture(
            tester,
            frame,
            '11-customization-pinned-${theme.name}',
          );
        }
        await tester.tap(back);
        await step();
        await tester.tap(find.text('Напоминания').first);
        await step();
        expect(find.text('Напоминания'), findsWidgets);
        expect(
          find.byKey(const ValueKey('frost-feathered-glass')),
          findsNothing,
          reason: 'fullscreen section remains fullscreen in dock mode',
        );
        expect(tester.getRect(layer).top, 0);
        await tester.tap(find.byType(BackButton));
        await step();
        expect(find.text('Кастомизация'), findsOneWidget);
        await tester.tap(find.text('Виджет Android'));
        await step();
        expect(tester.getRect(layer).top, 0);
        expect(find.byType(BackButton), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await step();
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
      }
    },
  );
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Platform.environment['QDONE_PREVIEW4_FRAMES'];
  if (dir == null || dir.isEmpty) return;
  await tester.pumpRouteFrames();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    try {
      final data = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(dir).create(recursive: true);
      await File('$dir/QDone-$name.png').writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      img.dispose();
    }
  });
}

class _Tasks extends Fake implements TaskRepository {
  final now = DateTime.now();
  late final task = Task(
    id: 'preview4-fixture',
    title: 'Проверить макет',
    createdAt: now,
    dueDate: now,
    dueTime: const TimeOfDay(hour: 23, minute: 30),
    category: const TaskCategory(
      id: 'work',
      name: 'Проект',
      colorValue: 0xFF437766,
    ),
  );
  @override
  Future<void> initialize() async {}
  @override
  Future<TaskCounts> readCounts() async => const TaskCounts(current: 1);
  @override
  Future<TaskDailySummary> readDailySummary() async =>
      TaskDailySummary(remaining: 1, nextTask: task);
  @override
  Future<TaskPage> readSectionPage(
    TaskSectionKind section, {
    TaskPageCursor? cursor,
    int limit = 50,
  }) async => TaskPage(tasks: section == TaskSectionKind.current ? [task] : []);
  @override
  Future<List<Task>> readCompletedPage({
    int limit = 50,
    int offset = 0,
  }) async => [];
  @override
  Future<List<Task>> readForDay(DateTime day) async => [task];
  @override
  Future<List<Task>> readForRange(DateTime from, DateTime to) async => [task];
}

class _QuietScheduler extends QuietScheduler {
  @override
  Future<NotificationSchedulerStatus> status() async =>
      const NotificationSchedulerStatus(
        scheduledCount: 0,
        maxScheduledCount: 48,
        lastSyncedAt: null,
      );
}

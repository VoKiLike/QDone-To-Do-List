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

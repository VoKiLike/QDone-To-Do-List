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
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/startup/presentation/startup_artwork.dart';
import 'package:qdone/features/settings/data/startup_background_repository.dart';
import 'package:qdone/features/settings/data/settings_local_data_source.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/settings/presentation/widgets/developer_details.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Always exercises the real MaterialApp.router, home screen, navigation bar,
// settings controller and saved preferences. Only task data/OS plugins are faked.
// Setting QDONE_SCREENSHOT_DIR also exports the four actual Flutter frames.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (name, path) in [
      ('QDoneBrand', 'assets/fonts/Orbitron-VariableFont_wght.ttf'),
      ('QDoneText', 'assets/fonts/Onest-400.ttf'),
      ('QDoneText', 'assets/fonts/Onest-600.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final font = FontLoader(name)..addFont(rootBundle.load(path));
      await font.load();
    }
  });
  testWidgets('choose launch page, restart, and honor explicit widget intent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = await _prefs();
    final initial = UserSettings.fromJson({});
    expect(initial.startupPage, StartupPage.tasks);
    expect(
      UserSettings.fromJson({'startupPage': 'menu'}).startupPage,
      StartupPage.tasks,
    );

    Future<void> run(
      String explicit,
      Future<void> Function(WidgetTester, String Function()) testBody,
    ) async {
      tester.platformDispatcher.defaultRouteNameTestValue = explicit;
      final restored = await SettingsLocalDataSource(prefs).readSettings();
      final router = createAppRouter(restored.startupPage);
      final container = _container(prefs);
      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: QDoneApp(router: router),
          ),
        );
        await _settle(tester);
        await testBody(tester, () => router.state.uri.path);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        router.dispose();
        container.dispose();
      }
    }

    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    await run('/menu/customization', (t, route) async {
      final assistant = find.byKey(const ValueKey('startup-page-assistant'));
      await t.scrollUntilVisible(
        assistant,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      // The list intentionally extends beneath the dock. A just-visible chip
      // can be under the dock (or pinned glass header), so scroll it fully
      // into the usable middle of the viewport, then prove it is actionable.
      await Scrollable.ensureVisible(t.element(assistant), alignment: .5);
      await t.pump();
      expect(assistant.hitTestable(), findsOneWidget);
      await t.tap(assistant, warnIfMissed: true);
      await _settle(t);
      expect(
        route(),
        '/menu/customization',
        reason: 'setting never redirects current page',
      );
      expect(find.byKey(const ValueKey('startup-page-menu')), findsNothing);
      expect(
        (await SettingsLocalDataSource(prefs).readSettings()).startupPage,
        StartupPage.assistant,
      );
    });
    await run('/', (_, path) async => expect(path(), '/assistant'));
    await run(
      'qdone://widget',
      (_, path) async => expect(path(), '/menu/widget'),
    );
    await run('qdone://home', (_, path) async => expect(path(), '/tasks'));
    await run('qdone://task/preview-1', (_, path) async {
      expect(path(), '/focus/preview-1');
      expect(find.text('Подготовить макет'), findsWidgets);
    });
    // Landing choice may not swallow OS links: this only exercises the routing
    // boundary, not a notification delivery or a real system launch.
    await run(
      '/menu/reminders',
      (_, path) async => expect(path(), '/menu/reminders'),
    );
    final local = SettingsLocalDataSource(prefs);
    await local.writeSettings(
      (await local.readSettings()).copyWith(startupPage: StartupPage.calendar),
    );
    await run('/', (_, path) async => expect(path(), '/calendar'));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'open QDone, select four themes in Settings, return to Tasks; optional screenshots',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefs = await _prefs();
      final container = _container(prefs);
      final capture = GlobalKey();
      appRouter.go('/tasks');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(key: capture, child: const QDoneApp()),
        ),
      );
      await _settle(tester);
      expect(find.byType(StartupArtwork), findsNothing);
      final dir = Platform.environment['QDONE_SCREENSHOT_DIR'];
      for (final mode in [
        AppThemeMode.dark,
        AppThemeMode.light,
        AppThemeMode.indigo,
        AppThemeMode.turquoise,
      ]) {
        await tester.tap(find.text('Меню').last);
        await _settle(tester);
        if (appRouter.state.uri.path == '/menu') {
          await tester.tap(find.text('Кастомизация'));
          await _settle(tester);
        }
        await tester.tap(find.text(mode.label));
        await _settle(tester);
        expect(
          container.read(settingsControllerProvider).valueOrNull?.themeMode,
          mode,
        );
        await tester.tap(find.text('Задачи').last);
        await _settle(tester);
        expect(find.text('Подготовить макет'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
        await _capture(tester, capture, dir, mode.name);
      }
      if (dir != null && dir.isNotEmpty) {
        await tester.tap(find.text('Меню').last);
        await _settle(tester);
        if (appRouter.state.uri.path == '/menu') {
          await tester.tap(find.text('Кастомизация'));
          await _settle(tester);
        }
        await tester.tap(find.text(AppThemeMode.light.label));
        await _settle(tester);
        await _capture(tester, capture, dir, 'settings');
        await tester.tap(find.text('Календарь').last);
        await _settle(tester);
        await _capture(tester, capture, dir, 'calendar');
        appRouter.go('/menu');
        await _settle(tester);
        final about = find.text('О приложении');
        await tester.scrollUntilVisible(
          about,
          125,
          scrollable: find.byType(Scrollable).first,
        );
        final aboutContext = tester.element(about);
        await Scrollable.ensureVisible(aboutContext, alignment: .5);
        await tester.pump();
        // Bundle decoding, like FileImage I/O, must start outside fake time.
        // Otherwise the screenshot could show an empty space for the wordmark.
        Object? logoError;
        await tester.runAsync(
          () => precacheImage(
            DeveloperDetails.wordmarkFor(aboutContext),
            aboutContext,
            onError: (e, _) {
              logoError = e;
            },
          ).timeout(const Duration(seconds: 8)),
        );
        expect(logoError, isNull);
        await tester.tap(about);
        await _settle(tester);
        expect(find.text('qbixteam.ru'), findsOneWidget);
        await _capture(tester, capture, dir, 'about');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
    },
  );
  testWidgets(
    'choose photo in Settings, cold-start with the saved path, and skip',
    (tester) async {
      final dir = Platform.environment['QDONE_SCREENSHOT_DIR'];
      final capture = GlobalKey();
      // Optional public/demo image supplied only by the person running the test.
      final path = File(
        Platform.environment['QDONE_SCREENSHOT_PHOTO'] ??
            'assets/images/qbix_q.png',
      ).absolute.path;
      if (dir != null && dir.isNotEmpty) {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
      }
      final prefs = await _prefs();
      final gallery = _Gallery(path);
      var container = _container(prefs, gallery: gallery);
      appRouter.go('/menu/customization');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const QDoneApp(),
        ),
      );
      await _settle(tester);
      final choose = find.text('Выбрать фон');
      // Real file I/O must start in runAsync, before a fake-clock Image widget
      // creates a pending entry for the same key. The app still obtains the
      // independently persisted file path again on its second launch.
      await tester.scrollUntilVisible(
        find.text('Выбрать фон'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      final context = tester.element(find.byType(StartupArtwork).first);
      final image = startupPhoto(context, path)!;
      Object? decodingError;
      await tester.runAsync(
        () => precacheImage(
          image,
          context,
          onError: (e, _) {
            decodingError = e;
          },
        ).timeout(const Duration(seconds: 8)),
      );
      expect(decodingError, isNull);
      await tester.ensureVisible(choose);
      await tester.pump();
      await tester.tap(choose);
      await _settle(tester);
      expect(
        container
            .read(settingsControllerProvider)
            .valueOrNull
            ?.selectedStartupBackgroundPath,
        isNull,
      );
      if (dir != null && dir.isNotEmpty) {
        final addCaption = find.text('Добавить мотивационную надпись');
        await Scrollable.ensureVisible(
          tester.element(addCaption),
          alignment: .5,
        );
        await _settle(tester);
        await tester.tap(addCaption);
        await tester.pump();
        await tester.enterText(
          find.widgetWithText(TextField, 'Ваша надпись'),
          'Сегодня начну с малого',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
      }
      final save = find.byKey(const Key('startup-editor-save'));
      expect(save, findsOneWidget);
      await tester.tap(save);
      await _settle(tester);
      expect(
        container
            .read(settingsControllerProvider)
            .valueOrNull
            ?.selectedStartupBackgroundPath,
        path,
      );
      final preview = tester.widget<StartupArtwork>(
        find.byType(StartupArtwork).first,
      );
      expect(preview.photo, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      container = _container(prefs, gallery: gallery);
      appRouter.go('/tasks');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(key: capture, child: const QDoneApp()),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      expect(find.text('Пропустить'), findsOneWidget);
      await _capture(tester, capture, dir, 'custom-splash');
      await tester.tap(find.text('Пропустить'));
      await _settle(tester);
      expect(find.byType(StartupArtwork), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
    },
  );
  testWidgets(
    'menu loads customization on demand; dock swaps without losing its selected route',
    (tester) async {
      final container = _container(await _prefs());
      appRouter.go('/menu');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const QDoneApp(),
        ),
      );
      await _settle(tester);
      expect(find.text('Кастомизация'), findsOneWidget);
      expect(find.text('Индиго'), findsNothing);
      await tester.tap(find.text('Кастомизация'));
      await _settle(tester);
      final target = find.widgetWithText(ChoiceChip, 'Линия');
      await tester.ensureVisible(target);
      await tester.tap(target);
      await _settle(tester);
      expect(
        container.read(settingsControllerProvider).valueOrNull?.dockStyle.name,
        'rail',
      );
      expect(appRouter.state.uri.path, '/menu/customization');
      await tester.tap(find.text('Задачи').last);
      await _settle(tester);
      expect(appRouter.state.uri.path, '/tasks');
      // In landscape the task row can be lazily built below the day plan.
      if (find.text('Подготовить макет').evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          find.text('Подготовить макет'),
          160,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(find.text('Подготовить макет'), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
    },
  );
  testWidgets(
    'classic switch and ambient choice survive a restart and navigate both menus',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefs = await _prefs();
      var container = _container(prefs);
      final capture = GlobalKey();
      final dir = Platform.environment['QDONE_SCREENSHOT_DIR'];
      Future<void> start(String route) async {
        appRouter.go(route);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: RepaintBoundary(key: capture, child: const QDoneApp()),
          ),
        );
        await _settle(tester);
      }

      Future<void> pick(String name) async {
        final chip = find.widgetWithText(ChoiceChip, name);
        await tester.scrollUntilVisible(
          chip,
          155,
          scrollable: find.byType(Scrollable).first,
        );
        // The pinned glass deliberately overlays the first part of the list.
        // Bring the control into the middle of the unobstructed viewport.
        await Scrollable.ensureVisible(tester.element(chip), alignment: .5);
        await tester.pump();
        await tester.tap(chip);
        await _settle(tester);
        expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      }

      Future<void> stop() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();
      }

      await start('/menu/customization');
      await pick('Классический');
      await pick('Течения');
      final settings = container.read(settingsControllerProvider).requireValue;
      expect(settings.interfaceStyle, InterfaceStyle.classic);
      expect(settings.ambientBackgroundStyle, AmbientBackgroundStyle.currents);
      await stop();
      container = _container(prefs);
      await start('/menu');
      expect(tester.element(find.text('Кастомизация')).isClassicQDone, isTrue);
      expect(
        tester.element(find.text('Кастомизация')).qdoneAmbientBackground,
        AmbientBackgroundStyle.currents,
      );
      expect(find.text('Выберите палитру интерфейса'), findsOneWidget);
      await _capture(tester, capture, dir, 'classic-menu');
      // Both presentations use the same mounted task controller. Switching a
      // skin must not replace the repository or alter the selected task.
      final retainedRepository = container.read(taskRepositoryProvider);
      Future<void> checkTasks(bool classic) async {
        appRouter.go('/tasks');
        await _settle(tester);
        final sample = find.text('Подготовить макет');
        if (sample.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            sample,
            130,
            scrollable: find.byType(Scrollable).first,
          );
        }
        expect(tester.element(sample.first).isClassicQDone, classic);
        expect(
          container.read(taskRepositoryProvider),
          same(retainedRepository),
        );
        await _capture(
          tester,
          capture,
          dir,
          classic ? 'classic-tasks' : 'modern-tasks',
        );
      }

      await checkTasks(true);
      appRouter.go('/menu');
      await _settle(tester);
      await tester.ensureVisible(find.text('Кастомизация'));
      await tester.tap(find.text('Кастомизация'));
      await _settle(tester);
      await pick('Новый');
      expect(
        container
            .read(settingsControllerProvider)
            .requireValue
            .ambientBackgroundStyle,
        AmbientBackgroundStyle.currents,
      );
      appRouter.go('/menu');
      await _settle(tester);
      expect(tester.element(find.text('Кастомизация')).isClassicQDone, isFalse);
      expect(find.text('Выберите палитру интерфейса'), findsNothing);
      await checkTasks(false);
      expect(tester.takeException(), isNull);
      await stop();
    },
  );
  testWidgets('narrow Settings wraps theme labels at large system font size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final container = _container(await _prefs());
    appRouter.go('/menu/customization');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const QDoneApp()),
    );
    await _settle(tester);
    expect(
      tester.getTopLeft(find.text('Графит')).dy,
      equals(tester.getTopLeft(find.text('Светлая')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Индиго')).dy,
      greaterThan(tester.getTopLeft(find.text('Графит')).dy),
    );
    await tester.tap(find.text('Бирюза'));
    await _settle(tester);
    expect(
      container.read(settingsControllerProvider).valueOrNull?.themeMode,
      AppThemeMode.turquoise,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    container.dispose();
  });
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey capture,
  String? dir,
  String name,
) async {
  if (dir == null || dir.isEmpty) return;
  final boundary =
      capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      Directory(dir).createSync(recursive: true);
      File('$dir/QDone-$name.png').writeAsBytesSync(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

class _Gallery extends Fake implements StartupBackgroundRepository {
  _Gallery(this.path);
  final String path;
  @override
  Future<String?> pickAndStoreBackground() async => path;
  @override
  Future<String?> recoverLostBackground() async => null;
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 450));
  await t.pump(const Duration(milliseconds: 450));
}

Future<SharedPreferences> _prefs() {
  SharedPreferences.setMockInitialValues({});
  return SharedPreferences.getInstance();
}

ProviderContainer _container(
  SharedPreferences prefs, {
  StartupBackgroundRepository? gallery,
}) => ProviderContainer(
  overrides: [
    sharedPreferencesProvider.overrideWithValue(prefs),
    if (gallery != null)
      startupBackgroundRepositoryProvider.overrideWithValue(gallery),
    taskRepositoryProvider.overrideWithValue(_DemoTasks()),
    notificationSchedulerProvider.overrideWithValue(_SilentScheduler()),
  ],
);

class _SilentScheduler extends Fake implements NotificationScheduler {
  static const _state = NotificationSchedulerStatus(
    scheduledCount: 0,
    maxScheduledCount: 48,
    lastSyncedAt: null,
  );
  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async => _state;
  @override
  Future<NotificationSchedulerStatus> status() async => _state;
}

class _DemoTasks extends Fake implements TaskRepository {
  final now = DateTime.now();
  late final sample = Task(
    id: 'preview-1',
    title: 'Подготовить макет',
    createdAt: now,
    dueDate: now,
    dueTime: const TimeOfDay(hour: 23, minute: 58),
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
      TaskDailySummary(remaining: 1, nextTask: sample);
  @override
  Future<TaskPage> readSectionPage(
    TaskSectionKind section, {
    TaskPageCursor? cursor,
    int limit = 50,
  }) async =>
      TaskPage(tasks: section == TaskSectionKind.current ? [sample] : []);
  @override
  Future<List<Task>> readCompletedPage({
    int limit = 50,
    int offset = 0,
  }) async => [];
  @override
  Future<Task?> getById(String id) async => id == sample.id ? sample : null;
  @override
  Future<List<Task>> readForDay(DateTime day) async => [sample];
  @override
  Future<List<Task>> readForRange(DateTime from, DateTime to) async => [sample];
}

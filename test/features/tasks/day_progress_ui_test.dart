import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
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
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_completion_banner.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/presentation/widgets/daily_pulse_card.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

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
    'three real Home taps plus an overdue task produce 133%, then undo to 100%',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('qdone/haptics'),
        (_) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('qdone/haptics'),
          null,
        ),
      );
      final capture = GlobalKey();
      final prior = DateTime.now().subtract(const Duration(days: 1));
      final today = DateTime.now();
      final tasks = [
        _fixture('r1', 'Собрать список идей', today, 20),
        _fixture('r2', 'Проверить макет', today, 21),
        _fixture('r3', 'Отправить файлы', today, 22),
        _fixture('r4', 'Разобрать заметки', prior, 17),
        _fixture('r5', 'Подготовить черновик', prior, 18),
      ];
      final settings = jsonEncode(
        const UserSettings(themeMode: AppThemeMode.indigo).toJson(),
      );
      SharedPreferences.setMockInitialValues({
        WidgetStorageContract.settingsKey: settings,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      await tester.runAsync(() async {
        await repo.initialize();
        await repo.saveAll(tasks);
      });
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(_TestScheduler()),
        ],
      );
      appRouter.go('/tasks');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: RepaintBoundary(key: capture, child: const QDoneApp()),
        ),
      );
      await _settle(tester);
      expect(find.text('0 из 3 по плану'), findsOneWidget);
      final dial = find.byKey(const ValueKey('day-plan-dial'));
      expect(tester.getSize(dial).width, greaterThanOrEqualTo(158));
      expect(
        tester
            .getBottomLeft(find.widgetWithText(TaskCard, 'Разобрать заметки'))
            .dy,
        lessThan(750),
      );
      expect(find.byKey(const ValueKey('completion-receipt')), findsNothing);
      for (final task in tasks.take(4)) {
        final tile = find.widgetWithText(TaskCard, task.title);
        await tester.ensureVisible(tile);
        await tester.pump(const Duration(milliseconds: 200));
        final action = find.descendant(
          of: tile,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.label?.startsWith('Отметить') == true,
          ),
        );
        expect(action, findsOneWidget);
        await tester.tap(action);
        await _settle(tester);
        expect(
          find.byKey(const ValueKey('completion-receipt')),
          findsOneWidget,
        );
        await _showHero(tester);
        if (task.id == 'r1') {
          expect(find.text('33%'), findsOneWidget);
          await _waitForReceiptToLeave(tester);
          await _capture(tester, capture, 'QDone-Day-33.png');
        }
      }
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('+1 вне плана · 133% всего'), findsNWidgets(2));
      await tester.pump(const Duration(milliseconds: 220));
      await _capture(tester, capture, 'QDone-Completion-Banner.png');
      await _waitForReceiptToLeave(tester);
      await _capture(tester, capture, 'QDone-Day-133.png');
      // Reopen the archived group, undo the external occurrence through its
      // actual task-card button, then mark it again to exercise toast undo.
      final archive = find.text('Архив выполненных');
      // The dock floats above the bottom of the viewport. The heading can be
      // built but still under the dock after a larger top action or card.
      final beforeArchive = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      beforeArchive.position.jumpTo(beforeArchive.position.maxScrollExtent);
      await _settle(tester);
      expect(archive.hitTestable(), findsOneWidget);
      await tester.tap(archive.hitTestable());
      await _settle(tester);
      final old = find.widgetWithText(TaskCard, 'Разобрать заметки');
      await tester.scrollUntilVisible(
        old,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      final restore = find.descendant(
        of: old,
        matching: _status('Вернуть выполненную задачу'),
      );
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      scroll.position.jumpTo(
        (scroll.position.pixels + 150)
            .clamp(0, scroll.position.maxScrollExtent)
            .toDouble(),
      );
      await _settle(tester);
      expect(restore.hitTestable(), findsOneWidget);
      await tester.tap(restore);
      await _settle(tester);
      expect(
        (await tester.runAsync(() => db.dailySummary(today)))?.extraCompleted,
        0,
      );
      final active = find.widgetWithText(TaskCard, 'Разобрать заметки');
      await _showHero(tester);
      await tester.scrollUntilVisible(
        active,
        -180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(
        find.descendant(
          of: active,
          matching: _status('Отметить просроченную задачу выполненной'),
        ),
      );
      await _settle(tester);
      await tester.tap(_status('Отменить выполнение'));
      await _settle(tester);
      expect(
        (await tester.runAsync(() => db.dailySummary(today)))?.extraCompleted,
        0,
      );
      expect(find.byKey(const ValueKey('completion-receipt')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      await tester.runAsync(db.close);
    },
  );

  for (final reduced in [false, true]) {
    testWidgets('one finite completion stroke; reduced motion $reduced', (
      tester,
    ) async {
      final container = ProviderContainer();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: const TaskCompletionBannerHost(child: Scaffold()),
            ),
          ),
        ),
      );
      final now = DateTime.now();
      final task = _fixture('motion', 'Демо', now, 16);
      container
          .read(taskCompletionFeedbackProvider.notifier)
          .state = TaskCompletionFeedback(
        TaskCompletionReceipt(
          before: task,
          after: task,
          movedPointer: false,
          completed: TaskOccurrenceCompletion(
            id: 'motion-step',
            key: occurrenceKey(task),
            completedAt: now,
            completedDay: localDayKey(now),
          ),
        ),
        const TaskDailySummary(completed: 1, remaining: 2),
      );
      await tester.pump();
      final notice = find.byType(SlideTransition).last;
      expect(
        tester.widget<SlideTransition>(notice).position.value,
        reduced ? Offset.zero : isNot(Offset.zero),
      );
      expect(
        find.byKey(const ValueKey('completion-check-stroke')),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<SlideTransition>(notice).position.value,
        Offset.zero,
      );
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      expect(tester.takeException(), isNull);
    });
  }

  for (final reduced in [false, true]) {
    testWidgets(
      'large dial keeps its ambient pilot while progress retargets and settles; reduced motion $reduced',
      (tester) async {
        final summary = ValueNotifier(const TaskDailySummary(remaining: 3));
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: ValueListenableBuilder<TaskDailySummary>(
                  valueListenable: summary,
                  builder: (_, value, _) => DailyPulseCard(summary: value),
                ),
              ),
            ),
          ),
        );
        final idleCallbacks = tester.binding.transientCallbackCount;
        expect(idleCallbacks, reduced ? 0 : 1,
          reason: 'just the decorative pilot ticks while progress is settled');
        expect(
          tester.getSize(find.byKey(const ValueKey('day-plan-dial'))).width,
          greaterThanOrEqualTo(158),
        );
        summary.value = const TaskDailySummary(completed: 1, remaining: 2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(tester.binding.transientCallbackCount, reduced ? 0 : greaterThan(idleCallbacks));
        expect(find.text('33%'), findsOneWidget);
        summary.value = const TaskDailySummary(completed: 3, extraCompleted: 1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(
          tester.binding.transientCallbackCount,
          reduced ? 0 : greaterThan(idleCallbacks),
          reason: 'a fast change retargets the current sweep',
        );
        expect(find.text('100%'), findsOneWidget);
        expect(find.text('+1 вне плана · 133% всего'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 700));
        expect(tester.binding.transientCallbackCount, idleCallbacks);
        await tester.pumpWidget(const SizedBox.shrink());
        summary.dispose();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the narrow large-font zero-plan state has no false percent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(280, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            disableAnimations: true,
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: DailyPulseCard(
                summary: TaskDailySummary(extraCompleted: 2),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Сегодня ничего не запланировано'), findsOneWidget);
    expect(find.text('+2 вне плана'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Finder _status(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);

Future<void> _waitForReceiptToLeave(WidgetTester tester) async {
  // The hero assertion should not depend on a visible close control on the
  // receipt. Advance the test clock; its own suite checks dismissal gestures.
  await tester.pump(const Duration(seconds: 5));
  await _settle(tester);
  expect(find.byKey(const ValueKey('completion-receipt')), findsNothing);
}

Future<void> _showHero(WidgetTester tester) async {
  tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(0);
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 110));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey capture,
  String filename,
) async {
  final dir = Platform.environment['QDONE_PROGRESS_SCREENSHOTS'];
  if (dir == null) return;
  final box =
      capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await box.toImage(pixelRatio: 2);
    try {
      final result = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      Directory(dir).createSync(recursive: true);
      File('$dir/$filename').writeAsBytesSync(
        result.buffer.asUint8List(result.offsetInBytes, result.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Task _fixture(String id, String title, DateTime day, int hour) => Task(
  id: id,
  title: title,
  createdAt: day,
  dueDate: DateTime(day.year, day.month, day.day),
  dueTime: TimeOfDay(hour: hour, minute: 0),
  category: const TaskCategory(
    id: 'work',
    name: 'Проект',
    colorValue: 0xFF5ABC9E,
  ),
);

class _TestScheduler extends Fake implements NotificationScheduler {
  static const _ok = NotificationSchedulerStatus(
    scheduledCount: 0,
    maxScheduledCount: 48,
    lastSyncedAt: null,
  );
  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async => _ok;
  @override
  Future<NotificationSchedulerStatus> status() async => _ok;
}

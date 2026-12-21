import '../../support/painted_transition.dart';
import 'dart:io';
import 'dart:math' as math;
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
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_card.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_completion_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _receipt = find.byKey(const ValueKey('completion-receipt'));
final _stroke = find.byKey(const ValueKey('completion-check-stroke'));
final _undoLabel = find.byWidgetPredicate(
  (widget) =>
      widget is Semantics && widget.properties.label == 'Отменить выполнение',
);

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

  for (final (name, direction) in [
    ('up', const Offset(0, -1)),
    ('left', const Offset(-1, 0)),
    ('right', const Offset(1, 0)),
  ]) {
    testWidgets(
      'a deliberate $name swipe follows the finger and exits in that direction',
      (tester) async {
        final container = await _host(tester);
        await _show(tester, container);
        final start = tester.getCenter(_receipt);
        final pointer = await tester.startGesture(start);
        await pointer.moveBy(direction * 34);
        await tester.pump(const Duration(milliseconds: 35));
        await pointer.moveBy(direction * 41);
        await tester.pump(const Duration(milliseconds: 35));
        final tracking = tester.getCenter(_receipt) - start;
        expect(_projection(tracking, direction), greaterThan(58));
        expect(
          _projection(tracking, Offset(direction.dy, direction.dx)).abs(),
          lessThan(0.1),
        );
        await pointer.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 44));
        final leaving = tester.getCenter(_receipt) - start;
        expect(
          _projection(leaving, direction),
          greaterThan(_projection(tracking, direction)),
        );
        await tester.pumpRouteFrames();
        expect(_receipt, findsNothing);
      },
    );
  }

  testWidgets(
    'a downward drag does not dismiss; timer holds three readable seconds then slides up',
    (tester) async {
      final container = await _host(tester);
      await _show(tester, container);
      final top = tester.getTopLeft(_receipt).dy;
      await tester.drag(_receipt, const Offset(0, 60));
      await tester.pumpRouteFrames();
      expect(_receipt, findsOneWidget);
      expect(tester.getTopLeft(_receipt).dy, top);
      await tester.pump(const Duration(milliseconds: 2890));
      expect(tester.getTopLeft(_receipt).dy, top);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 55));
      expect(tester.getTopLeft(_receipt).dy, lessThan(top));
      await tester.pumpRouteFrames();
      expect(_receipt, findsNothing);
    },
  );

  testWidgets(
    'a normal banner is readable for three seconds after the entrance; latest receipt wins',
    (tester) async {
      final container = await _host(tester);
      _publish(
        container,
        summary: const TaskDailySummary(completed: 1, remaining: 2),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      final top = tester.getTopLeft(_receipt).dy;
      await tester.pump(const Duration(milliseconds: 2940));
      expect(tester.getTopLeft(_receipt).dy, top);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getTopLeft(_receipt).dy, lessThan(top));
      await _show(tester, container);
      expect(find.text('Даже больше, чем в плане.'), findsOneWidget);
      expect(find.text('+1 вне плана · 133% всего'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'an accessible reduced-motion receipt stays actionable, announces live and dismisses without animation',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final handle = tester.ensureSemantics();

      final container = await _host(
        tester,
        size: const Size(320, 720),
        accessible: true,
        reduced: true,
      );
      _publish(container);
      await tester.pump();
      expect(find.byType(SlideTransition).last, findsOneWidget);
      expect(
        tester
            .widget<SlideTransition>(find.byType(SlideTransition).last)
            .position
            .value,
        Offset.zero,
      );
      expect(_stroke, findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(find.text('Отменить').hitTestable(), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(seconds: 15));
      const label =
          'Задача выполнена. План закрыт, и ещё шаг. +1 вне плана, 133% всего';
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(label))
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      tester.semantics.dismiss(find.semantics.byLabel(label));
      await tester.pump();
      expect(_receipt, findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
      handle.dispose();
    },
  );

  testWidgets(
    'the same visible receipt adopts all four palettes with readable text',
    (tester) async {
      final theme = ValueNotifier(AppTheme.light());
      addTearDown(theme.dispose);
      final container = await _host(
        tester,
        theme: theme,
        accessible: true,
        reduced: true,
      );
      await _show(tester, container);
      final surfaces = <Color>{};
      for (final data in [
        AppTheme.light(),
        AppTheme.dark(),
        AppTheme.indigo(),
        AppTheme.turquoise(),
      ]) {
        theme.value = data;
        await tester.pumpRouteFrames();
        final tokens = data.extension<QDoneThemeTokens>()!;
        final receipt = tester.widget<Material>(_receipt);
        final surface = receipt.color!;
        expect(
          receipt.shape,
          tokens.isLight ? isA<BeveledRectangleBorder>() : isA<QDoneShape>(),
        );
        expect(
          surface,
          Color.alphaBlend(
            tokens.primary.withValues(alpha: .035),
            tokens.elevatedSurface,
          ),
        );
        expect(surfaces.add(surface), isTrue);
        final title = tester
            .widget<Text>(find.text('План закрыт, и ещё шаг.'))
            .style!
            .color!;
        final details = tester
            .widget<Text>(find.text('+1 вне плана · 133% всего'))
            .style!
            .color!;
        expect(title, tokens.foreground);
        expect(details, tokens.subdued);
        final undo = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Отменить'),
        );
        final undoInk = undo.style!.foregroundColor!.resolve({})!;
        expect(undoInk, tokens.primary);
        for (final ink in [title, details, undoInk]) {
          expect(_contrast(ink, surface), greaterThanOrEqualTo(4.5));
        }
        await _capture(tester, tokens.id);
      }
    },
  );

  testWidgets(
    'real completion and tap Undo change SQLite once and close only after rollback',
    (tester) async {
      _size(tester, const Size(390, 844));
      final messenger = tester.binding.defaultBinaryMessenger;
      const haptics = MethodChannel('qdone/haptics');
      messenger.setMockMethodCallHandler(haptics, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(haptics, null));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      final sample = _task();
      await tester.runAsync(() => repo.saveAll([sample]));
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(_SilentScheduler()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      appRouter.go('/tasks');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const QDoneApp(),
        ),
      );
      await tester.pumpRouteFrames();
      final card = find.widgetWithText(TaskCard, sample.title);
      if (card.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          card,
          210,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(card);
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                (widget.properties.label?.startsWith('Отметить') ?? false),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 245));
      expect(_receipt, findsOneWidget);
      expect((await repo.getById(sample.id))!.isCompleted, isTrue);
      expect(await repo.readCompletionHistory(), hasLength(1));
      await tester.pump(const Duration(milliseconds: 2920));
      final finger = await tester.startGesture(tester.getCenter(_undoLabel));
      await tester.pump(const Duration(milliseconds: 170));
      // A press that began before the timer expired must still reach Undo.
      expect(_receipt, findsOneWidget);
      expect(_undoLabel.hitTestable(), findsOneWidget);
      await finger.up();
      await tester.pumpRouteFrames();
      expect(_receipt, findsNothing);
      expect((await repo.getById(sample.id))!.isCompleted, isFalse);
      expect(await repo.readCompletionHistory(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}

const _summary = TaskDailySummary(completed: 3, extraCompleted: 1);

Future<ProviderContainer> _host(
  WidgetTester tester, {
  ValueNotifier<ThemeData>? theme,
  bool accessible = false,
  bool reduced = false,
  Size size = const Size(390, 844),
}) async {
  _size(tester, size);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  Widget app(ThemeData data) => MaterialApp(
    theme: data,
    home: const Scaffold(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(accessibleNavigation: accessible, disableAnimations: reduced),
      child: TaskCompletionBannerHost(child: child!),
    ),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: theme == null
          ? app(AppTheme.indigo())
          : ValueListenableBuilder<ThemeData>(
              valueListenable: theme,
              builder: (_, data, _) => app(data),
            ),
    ),
  );
  await tester.pumpRouteFrames();
  return container;
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _show(WidgetTester tester, ProviderContainer container) async {
  _publish(container);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  expect(_receipt, findsOneWidget);
  expect(_stroke, findsOneWidget);
}

void _publish(
  ProviderContainer container, {
  TaskDailySummary summary = _summary,
}) {
  final now = DateTime.now();
  final sample = _task();
  container
      .read(taskCompletionFeedbackProvider.notifier)
      .state = TaskCompletionFeedback(
    TaskCompletionReceipt(
      completed: TaskOccurrenceCompletion(
        id: 'demo',
        key: occurrenceKey(sample),
        completedAt: now,
        completedDay: localDayKey(now),
      ),
      before: sample,
      after: sample,
      movedPointer: false,
    ),
    summary,
  );
}

Task _task() {
  final now = DateTime.now();
  return Task(
    id: 'synthetic',
    title: 'Проверить макет',
    createdAt: now,
    dueDate: now,
    dueTime: const TimeOfDay(hour: 23, minute: 50),
    category: const TaskCategory(
      id: 'test',
      name: 'Проект',
      colorValue: 0xFF586987,
    ),
  );
}

double _projection(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

Future<void> _capture(WidgetTester tester, String theme) async {
  final dir = Platform.environment['QDONE_BANNER_FRAMES'];
  if (dir == null || dir.isEmpty) return;
  final boundary = tester
      .element(_receipt)
      .findAncestorRenderObjectOfType<RenderRepaintBoundary>()!;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(dir).create(recursive: true);
      await File(
        '$dir/qdone-confirmation-$theme.png',
      ).writeAsBytes(png.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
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

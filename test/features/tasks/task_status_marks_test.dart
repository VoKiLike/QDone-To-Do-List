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
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_card.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_glyph.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  const haptics = MethodChannel('qdone/haptics');
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(haptics, (_) async => null),
  );
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(haptics, null),
  );

  for (final theme in [
    AppTheme.light(),
    AppTheme.dark(),
    AppTheme.indigo(),
    AppTheme.turquoise(),
  ]) {
    final tokens = theme.extension<QDoneThemeTokens>()!;
    testWidgets(
      '${tokens.id}: distinct real marks and legible text on every card',
      (tester) async {
        _viewport(tester, const Size(390, 700));
        final frame = GlobalKey();
        final now = DateTime.now();
        final overdue = _task(
          'old',
          'Проверить черновик',
          day: _relative(now, -1),
        );
        final active = _task(
          'today',
          'Собрать макет',
          day: _relative(now, now.hour == 23 && now.minute == 59 ? 1 : 0),
        );
        final future = _task(
          'upcoming',
          'Обновить портфолио',
          day: _relative(now, 4),
        );
        final completed = _task(
          'completed',
          'Отправить файлы',
          day: _relative(now, 0),
          status: TaskStatus.completed,
        );
        final archived = _task(
          'archived',
          'Сверить список идей',
          day: _relative(now, -3),
          status: TaskStatus.archived,
        );
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: RepaintBoundary(
              key: frame,
              child: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.all(14),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          _section(
                            'Просроченные',
                            TaskGlyph.overdue,
                            tokens.warning,
                            [overdue],
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 8)),
                          _section(
                            'Текущие',
                            TaskGlyph.current,
                            tokens.primary,
                            [active],
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 8)),
                          _section(
                            'Будущие',
                            TaskGlyph.upcoming,
                            tokens.secondary,
                            [future],
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 8)),
                          _section(
                            'Архив выполненных',
                            TaskGlyph.archive,
                            tokens.subdued,
                            [completed, archived],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpRouteFrames();
        final surfaces = Color.alphaBlend(
          tokens.surface.withValues(alpha: tokens.isLight ? .96 : .84),
          tokens.canvas,
        );
        for (final (task, action, glyph, expected) in [
          (
            overdue,
            'Отметить просроченную задачу выполненной',
            TaskGlyph.overdue,
            tokens.warning,
          ),
          (
            active,
            'Отметить задачу выполненной',
            TaskGlyph.current,
            tokens.primary,
          ),
          (
            completed,
            'Вернуть выполненную задачу',
            TaskGlyph.completed,
            tokens.success,
          ),
          (
            archived,
            'Вернуть задачу из архива',
            TaskGlyph.archive,
            tokens.subdued,
          ),
        ]) {
          final tile = find.widgetWithText(TaskCard, task.title);
          final control = find.descendant(of: tile, matching: _action(action));
          final mark = tester.widget<TaskGlyphIcon>(
            find.descendant(of: control, matching: find.byType(TaskGlyphIcon)),
          );
          expect(mark.glyph, glyph);
          expect(mark.color, expected);
          expect(
            tester.getSize(control).shortestSide,
            greaterThanOrEqualTo(48),
          );
          final inkSurface = glyph == TaskGlyph.completed
              ? Color.alphaBlend(expected.withValues(alpha: .08), surfaces)
              : surfaces;
          expect(_contrast(mark.color, inkSurface), greaterThanOrEqualTo(4.5));
          final categoryPrint = tester
              .widget<Text>(
                find.descendant(
                  of: tile,
                  matching: find.text(task.category.name),
                ),
              )
              .style!
              .color!;
          final categoryChip = Color.alphaBlend(
            Color(task.category.colorValue).withValues(alpha: .12),
            surfaces,
          );
          expect(
            _contrast(categoryPrint, categoryChip),
            greaterThanOrEqualTo(4.5),
          );
        }
        expect(
          tester
              .widgetList<TaskGlyphIcon>(find.byType(TaskGlyphIcon))
              .any((widget) => widget.glyph == TaskGlyph.upcoming),
          isTrue,
        );
        for (final section in tester.widgetList<TaskSection>(
          find.byType(TaskSection),
        )) {
          final tileFill = Color.alphaBlend(
            section.accent.withValues(alpha: .14),
            surfaces,
          );
          expect(_contrast(section.accent, tileFill), greaterThanOrEqualTo(3));
        }
        expect(tester.takeException(), isNull);
        await _capture(tester, frame, tokens.id);
      },
    );
  }

  testWidgets(
    '320dp at 200% when expanded: status and route controls stay separate',
    (tester) async {
      _viewport(tester, const Size(320, 720));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final task = _task(
        'narrow',
        'Проверить материалы к демонстрации',
        day: _relative(DateTime.now(), 1),
        subtasks: const [TaskSubtask(id: 'wire', title: 'Проверить кабель')],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                TaskCard(
                  task: task,
                  onDone: () {},
                  onRestore: () {},
                  onDelete: () {},
                  onSnooze: () {},
                  onReschedule: () {},
                  onEdit: () {},
                ),
              ],
            ),
          ),
        ),
      );
      final state = _action('Отметить задачу выполненной');
      final open = _action('Открыть задачу на весь экран');
      expect(tester.getSize(state).shortestSide, 48);
      expect(tester.getSize(open).shortestSide, 48);
      expect(tester.getRect(state).overlaps(tester.getRect(open)), isFalse);
      await tester.tap(find.byTooltip('Развернуть задачу'));
      await tester.pumpRouteFrames();
      expect(find.text('Проверить кабель'), findsOneWidget);
      expect(find.text('Средняя энергия'), findsNothing);
      expect(find.text('Изменить'), findsOneWidget);
      expect(find.text('В архив'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'real card: checklist is independent and status mark completes only the parent',
    (tester) async {
      _viewport(tester, const Size(393, 844));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      final task = _task(
        'smoke',
        'Настроить проект',
        day: DateTime.now(),
        subtasks: const [TaskSubtask(id: 'setup', title: 'Проверить экран')],
      );
      await tester.runAsync(() => repo.saveAll([task]));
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
      final card = find.widgetWithText(TaskCard, task.title);
      if (card.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          card,
          210,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(card);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('subtask-shelf')));
      await tester.pumpRouteFrames();
      final check = find.byKey(const ValueKey('subtask-toggle-setup'));
      await tester.ensureVisible(check);
      await tester.pump();
      await tester.tap(check);
      await tester.pumpRouteFrames();
      var saved = (await repo.getById(task.id))!;
      expect(saved.subtasks.single.done, isTrue);
      expect(saved.isCompleted, isFalse);
      expect(await repo.readCompletionHistory(), isEmpty);
      final handle = find.descendant(
        of: card,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label?.startsWith('Отметить') ?? false),
        ),
      );
      await tester.ensureVisible(handle);
      await tester.pump();
      final target = tester.getRect(handle);
      await tester.tapAt(Offset(target.left + 2, target.center.dy));
      await tester.pumpRouteFrames();
      saved = (await repo.getById(task.id))!;
      expect(saved.isCompleted, isTrue);
      expect(saved.subtasks.single.done, isTrue);
      expect(await repo.readCompletionHistory(), hasLength(1));
      expect(find.byKey(const ValueKey('completion-receipt')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Finder _action(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

DateTime _relative(DateTime now, int days) =>
    DateTime(now.year, now.month, now.day + days);

Task _task(
  String id,
  String title, {
  required DateTime day,
  TaskStatus status = TaskStatus.active,
  List<TaskSubtask> subtasks = const [],
}) => Task(
  id: id,
  title: title,
  createdAt: day,
  dueDate: day,
  dueTime: const TimeOfDay(hour: 23, minute: 59),
  status: status,
  isArchived: status == TaskStatus.archived,
  category: const TaskCategory(
    id: 'demo',
    name: 'Проект',
    colorValue: 0xFFA992E5,
  ),
  subtasks: subtasks,
);

TaskSection _section(
  String title,
  TaskGlyph glyph,
  Color ink,
  List<Task> tasks,
) => TaskSection(
  title: title,
  tasks: tasks,
  totalCount: tasks.length,
  icon: glyph,
  accent: ink,
  initiallyExpanded: true,
  onDone: (_) {},
  onRestore: (_) {},
  onDelete: (_) {},
  onSnooze: (_) {},
  onReschedule: (_) {},
  onEdit: (_) {},
  hasMore: false,
  isLoadingMore: false,
  onLoadMore: () {},
);

void _viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return (math.max(l1, l2) + .05) / (math.min(l1, l2) + .05);
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String theme) async {
  final dir = Platform.environment['QDONE_STATUS_PREVIEWS'];
  if (dir == null || dir.isEmpty) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(dir).create(recursive: true);
      await File(
        '$dir/qdone-status-$theme.png',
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

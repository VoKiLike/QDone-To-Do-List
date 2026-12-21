import '../../support/painted_transition.dart';
import 'dart:async';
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
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_card.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_checklist.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'subtask_storage_test.dart' show QuietScheduler, exampleTask;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('qdone/haptics');
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null),
  );
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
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
    'open the real card; check/uncheck independently, edit/cancel, rename, remove, add and save',
    (tester) async {
      final h = await _open(tester);
      final shelf = find.byKey(const ValueKey('subtask-shelf'));
      final first = find.byKey(const ValueKey('subtask-toggle-a'));
      final second = find.byKey(const ValueKey('subtask-toggle-b'));
      expect(first, findsNothing);
      await _tap(tester, shelf);
      expect(first, findsOneWidget);
      final before = h.scheduler.count;
      await _tap(tester, first);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Набросать план'))
            .flagsCollection
            .isChecked,
        ui.CheckedState.isTrue,
      );
      expect((await h.repo.readAll()).single.isCompleted, isFalse);
      await _capture(tester, h.capture);
      await _tap(tester, first);
      expect((await h.repo.readAll()).single.subtasks.first.done, isFalse);
      await _tap(tester, second);
      await _tap(tester, shelf);
      expect(first, findsNothing);
      expect(find.text('1/2'), findsOneWidget);
      expect(h.scheduler.count, before);
      expect(await h.repo.readCompletionHistory(), isEmpty);

      await _tap(tester, find.byTooltip('Развернуть задачу'));
      Future<void> edit() async {
        await _tap(tester, find.byTooltip('Изменить'));
        expect(find.byType(TaskFormSheet), findsOneWidget);
      }

      await edit();
      final titleA = find.byKey(const ValueKey('draft-title-a'));
      await tester.ensureVisible(titleA);
      await tester.enterText(titleA, 'Название черновика');
      await tester.pump();
      await _tap(tester, find.byTooltip('Закрыть'));
      expect(
        (await h.repo.readAll()).single.subtasks.first.title,
        'Набросать план',
      );
      await edit();
      await tester.ensureVisible(titleA);
      await tester.enterText(titleA, 'Показать эскиз');
      await tester.pump();
      await _tap(tester, find.byTooltip('Удалить шаг 2'));
      await _tap(tester, find.byKey(const ValueKey('subtask-add')));
      final newTitle = find
          .descendant(
            of: find.byType(TaskChecklistEditor),
            matching: find.byType(TextFormField),
          )
          .last;
      await tester.ensureVisible(newTitle);
      await tester.enterText(newTitle, 'Проверить подпись');
      await tester.pump();
      await _tap(tester, find.text('Сохранить изменения'));
      expect(find.byType(TaskFormSheet), findsNothing);
      final saved = (await h.repo.readAll()).single;
      expect(saved.subtasks.map((s) => s.title), [
        'Показать эскиз',
        'Проверить подпись',
      ]);
      expect(saved.subtasks.first.id, 'a');
      expect(saved.subtasks.last.id, isNot(anyOf('a', 'b')));
      expect(saved.reminders.map((r) => r.id), ['first', 'second']);
      expect(saved.reminders.map((r) => r.isEnabled), [true, false]);
      expect(await h.repo.readCompletionHistory(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'add from the real main screen at 320dp / 200%; validates a blank step before saving',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final h = await _open(tester, size: const Size(320, 720), seed: false);
      await _tap(tester, find.byTooltip('Создать задачу'));
      final title = find.widgetWithText(TextField, 'Название');
      await tester.enterText(title, 'Новая идея');
      await _tap(tester, find.byKey(const ValueKey('subtask-add')));
      final save = find.text('Создать задачу').last;
      await _tap(tester, save);
      expect(find.text('Введите название подзадачи'), findsOneWidget);
      expect(await h.repo.readAll(), isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpRouteFrames();
      final titleChild = find.descendant(
        of: find.byType(TaskChecklistEditor),
        matching: find.byType(TextFormField),
      );
      await tester.ensureVisible(titleChild);
      await tester.enterText(titleChild, 'Нарисовать план для обсуждения');
      await _tap(tester, save);
      final task = (await h.repo.readAll()).single;
      expect(task.title, 'Новая идея');
      expect(task.subtasks.single.title, 'Нарисовать план для обсуждения');
      expect(task.subtasks.single.done, isFalse);
      expect(find.byType(TaskFormSheet), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'standalone details use a static heading and an open, read-only checklist',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TaskChecklistShelf(
              items: exampleTask().subtasks,
              standalone: true,
            ),
          ),
        ),
      );
      expect(find.text('Подзадачи'), findsOneWidget);
      expect(find.byKey(const ValueKey('subtask-shelf')), findsNothing);
      expect(find.byKey(const ValueKey('subtask-toggle-a')), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Набросать план'))
            .flagsCollection
            .isEnabled,
        ui.Tristate.isFalse,
      );
      expect(find.byIcon(Icons.expand_more_rounded), findsNothing);
    },
  );
  testWidgets(
    'no check or crossed text appears until a successful write, no false ack on error',
    (tester) async {
      var checked = false;
      final pending = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => TaskCard(
                task: exampleTask().copyWith(
                  subtasks: [
                    TaskSubtask(id: 'a', title: 'Тестовый шаг', done: checked),
                  ],
                ),
                onDone: () {},
                onRestore: () {},
                onSnooze: () {},
                onReschedule: () {},
                onDelete: () {},
                onEdit: () {},
                onSubtaskChange: (_, done) async {
                  await pending.future;
                  setState(() => checked = done);
                },
              ),
            ),
          ),
        ),
      );
      await _tap(tester, find.byKey(const ValueKey('subtask-shelf')));
      await tester.tap(find.byKey(const ValueKey('subtask-toggle-a')));
      await tester.pump();
      ui.CheckedState checkedState() => tester
          .getSemantics(find.bySemanticsLabel('Тестовый шаг'))
          .flagsCollection
          .isChecked;
      expect(checkedState(), ui.CheckedState.isFalse);
      pending.completeError(StateError('simulated disk failure'));
      await tester.pumpRouteFrames();
      expect(checkedState(), ui.CheckedState.isFalse);
      expect(checked, isFalse);
      expect(
        find.textContaining('Не удалось изменить подзадачу'),
        findsOneWidget,
      );
    },
  );
}

typedef _Harness = ({
  LocalTaskRepository repo,
  QuietScheduler scheduler,
  GlobalKey capture,
});
Future<_Harness> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool seed = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final database = QDoneDatabase(NativeDatabase.memory());
  final repo = LocalTaskRepository(database, TaskLocalDataSource(prefs));
  await tester.runAsync(() async {
    await repo.initialize();
    if (seed) {
      await repo.upsert(exampleTask().copyWith(dueDate: DateTime.now()));
    }
  });
  final scheduler = QuietScheduler();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      taskRepositoryProvider.overrideWithValue(repo),
      notificationSchedulerProvider.overrideWithValue(scheduler),
    ],
  );
  addTearDown(() async {
    c.dispose();
    await database.close();
  });
  appRouter.go('/tasks');
  final capture = GlobalKey();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: RepaintBoundary(key: capture, child: const QDoneApp()),
    ),
  );
  await tester.pumpRouteFrames();
  return (repo: repo, scheduler: scheduler, capture: capture);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpRouteFrames();
  await tester.ensureVisible(f);
  await tester.pumpRouteFrames();
  await tester.tap(f);
  await tester.pumpRouteFrames();
}

Future<void> _capture(WidgetTester tester, GlobalKey key) async {
  final dir = Platform.environment['QDONE_SUBTASK_SCREENSHOT_DIR'];
  if (dir == null || dir.isEmpty) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    try {
      final data = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(dir).create(recursive: true);
      await File('$dir/QDone-subtasks.png').writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      img.dispose();
    }
  });
}

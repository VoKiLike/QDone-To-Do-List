import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/qdone_app.dart';
import 'package:qdone/core/notifications/notification_scheduler.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/features/settings/presentation/controllers/settings_controller.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:qdone/features/tasks/presentation/pages/task_detail_page.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_card.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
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

  testWidgets(
    'capture real new-task editor from its home entry point',
    (tester) async {
      final export = Platform.environment['QDONE_FORM_SCREENSHOT_DIR']!;
      final test = await _openApp(tester, demoAlarmPermissions: true);
      await test.container
          .read(settingsControllerProvider.notifier)
          .setThemeMode(AppThemeMode.light);
      await _settle(tester);
      await _tap(tester, find.byTooltip('Создать задачу'));
      final form = find.byType(TaskFormSheet);
      expect(form, findsOneWidget);
      await _capture(tester, test.capture, export, 'form-light');
      final settings = test.container.read(settingsControllerProvider.notifier);
      for (final mode in [
        AppThemeMode.dark,
        AppThemeMode.turquoise,
        AppThemeMode.indigo,
      ]) {
        await settings.setThemeMode(mode);
        await _settle(tester);
        expect(form, findsOneWidget);
        await _capture(tester, test.capture, export, 'form-${mode.name}');
      }
      final scroll = find.descendant(
        of: form,
        matching: find.byType(SingleChildScrollView),
      );
      final offset = tester.widget<SingleChildScrollView>(scroll).controller!;
      final target = tester.element(
        find.byKey(const ValueKey('scale-Приоритет')),
      );
      await Scrollable.ensureVisible(target, alignment: .40);
      offset.jumpTo(
        (offset.offset - 20)
            .clamp(0, offset.position.maxScrollExtent)
            .toDouble(),
      );
      await _settle(tester);
      await _capture(tester, test.capture, export, 'form-scales');
      offset.jumpTo(offset.position.maxScrollExtent);
      await _settle(tester);
      await _capture(tester, test.capture, export, 'form-alarms');
      expect(tester.takeException(), isNull);
    },
    skip: (Platform.environment['QDONE_FORM_SCREENSHOT_DIR'] ?? '').isEmpty,
  );

  testWidgets(
    'from a real task card: centered title, live checklist and recorded history',
    (tester) async {
      final test = await _openApp(
        tester,
        recurring: true,
        withChecklist: true,
        withMarks: true,
      );
      await _openCard(tester, test.task);
      final title = find.byKey(const ValueKey('task-detail-title'));
      _expectLoaded(tester, test);
      expect(tester.widget<Text>(title).textAlign, TextAlign.center);
      expect(tester.getCenter(title).dx, 195);
      expect(_detailText(test.task.title), findsOneWidget);
      expect(_detailText('Подзадачи').hitTestable(), findsOneWidget);
      expect(
        _detailText('Проверить незакрытые задачи').hitTestable(),
        findsOneWidget,
      );
      expect(_detailText('История выполнения'), findsOneWidget);
      expect(
        _detailText('Последние 7 дней · по датам отметок'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('task-history-count')), findsOneWidget);
      final count = tester.widget<Text>(
        find.byKey(const ValueKey('task-history-count')),
      );
      expect(count.data, '6');
      expect(find.byKey(const ValueKey('task-history-chart')), findsOneWidget);
      expect(_detailText('Один шаг'), findsNothing);
      expect(_detailText('Следующий шаг'), findsNothing);
      expect(_detailText('Готово').hitTestable(), findsOneWidget);

      final export = Platform.environment['QDONE_DETAIL_SCREENSHOT_DIR'];
      final settings = test.container.read(settingsControllerProvider.notifier);
      for (final mode in [
        AppThemeMode.light,
        AppThemeMode.dark,
        AppThemeMode.indigo,
        AppThemeMode.turquoise,
      ]) {
        await settings.setThemeMode(mode);
        await _settle(tester);
        final control = find.ancestor(
          of: _detailText('Готово'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        );
        final shape = tester
            .widget<FilledButton>(control)
            .style!
            .shape!
            .resolve({});
        expect(
          shape,
          mode == AppThemeMode.light
              ? isA<BeveledRectangleBorder>()
              : isA<QDoneShape>(),
        );
        if (export != null && export.isNotEmpty) {
          await _capture(tester, test.capture, export, mode.name);
        }
      }

      final reconcilesBefore = test.scheduler.reconciles;
      await _tap(
        tester,
        find.descendant(
          of: find.byType(TaskDetailPage),
          matching: find.byKey(const ValueKey('subtask-toggle-pick')),
        ),
      );
      final live = await test.repository.getById(test.task.id);
      expect(
        live?.subtasks.singleWhere((step) => step.id == 'pick').done,
        isTrue,
      );
      expect(test.scheduler.reconciles, reconcilesBefore);
      expect(_detailText('2/3'), findsOneWidget);
      await _tap(tester, _detailText('Подробности'));
      await tester.ensureVisible(_detailText('Приоритет'));
      expect(_detailText('Высокий'), findsOneWidget);
      expect(_detailText('Напоминания'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'one-off has no empty chart; a legacy note is retained and selectable',
    (tester) async {
      const note = 'Не забыть проверить голоса команды';
      final test = await _openApp(tester, legacyNote: note);
      await _openCard(tester, test.task);
      _expectLoaded(tester, test);
      expect(_detailText('История выполнения'), findsNothing);
      expect(_detailText('Подзадачи'), findsNothing);
      expect(_detailText('Записать шаг'), findsNothing);
      expect(_detailText(test.task.description!), findsOneWidget);

      await _tap(tester, _detailText('Подробности'));
      final savedNote = find.descendant(
        of: find.byType(TaskDetailPage),
        matching: find.byWidgetPredicate(
          (w) => w is SelectableText && w.data == note,
        ),
      );
      expect(savedNote, findsOneWidget);
      expect(test.prefs.getString(_legacyKey(test.task)), note);

      await _tap(tester, find.byTooltip('Редактировать задачу'));
      await tester.enterText(
        find.widgetWithText(TextField, test.task.title),
        'Новый заголовок',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(tester);
      final save = find.text('Сохранить изменения');
      final formScroll = find
          .descendant(
            of: find.byType(TaskFormSheet),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      await tester.scrollUntilVisible(
        save.hitTestable(),
        210,
        scrollable: formScroll,
      );
      await _tap(tester, save.hitTestable());
      expect(_detailText('Новый заголовок'), findsOneWidget);
      expect(
        (await test.repository.getById(test.task.id))?.title,
        'Новый заголовок',
      );
      expect(test.prefs.getString(_legacyKey(test.task)), note);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an enabled repeat with no saved marks does not fake a graph', (
    tester,
  ) async {
    final test = await _openApp(tester, recurring: true, forceRoute: true);
    expect(_detailText(test.task.title), findsOneWidget);
    expect(find.byKey(const ValueKey('task-history-empty')), findsOneWidget);
    expect(find.byKey(const ValueKey('task-history-chart')), findsNothing);
    expect(find.byKey(const ValueKey('task-history-count')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'real entry: tomorrow uses local 09:00 and preserves reminder offsets',
    (tester) async {
      final test = await _openApp(tester);
      await _openCard(tester, test.task);
      await _tap(tester, _detailText('Перенести'));
      final before = DateTime.now();
      await _tap(tester, find.text('Завтра в 09:00'));
      final task = (await test.repository.getById(test.task.id))!;
      expect(
        task.dueDateTime,
        DateTime(before.year, before.month, before.day + 1, 9),
      );
      expect(task.reminders.map((item) => item.id), ['before', 'disabled']);
      expect(task.reminders.map((item) => item.isEnabled), [true, false]);
      expect(
        task.reminders.first.dateTime,
        task.dueDateTime.subtract(const Duration(minutes: 30)),
      );
      expect(_detailText('Завтра, 09:00'), findsOneWidget);
      await _tap(tester, _detailText('Перенести'));
      final snoozeAt = DateTime.now();
      await _tap(tester, find.text('Через 15 минут'));
      final snoozed = (await test.repository.getById(task.id))!;
      expect(snoozed.reminders, hasLength(1));
      expect(
        snoozed.reminders.single.dateTime.difference(snoozeAt).inMinutes,
        15,
      );
      expect(find.byType(TaskDetailPage), findsOneWidget);
    },
  );

  testWidgets(
    '320dp at 200%: completion remains usable, the existing link restores correctly',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final test = await _openApp(
        tester,
        size: const Size(320, 720),
        forceRoute: true,
      );
      final focus = tester.element(find.byType(TaskDetailPage));
      expect(ModalRoute.of(focus)!.transitionDuration, Duration.zero);
      expect(MediaQuery.textScalerOf(focus).scale(16), 32);
      expect(_detailText('Готово').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Перенести').hitTestable(), findsOneWidget);
      expect(_detailText('Записать шаг'), findsNothing);
      // Two taps target the same enabled frame but only start one mutation.
      await tester.tap(_detailText('Готово'));
      await tester.tap(_detailText('Готово'));
      await _settle(tester);
      expect(
        (await test.repository.getById(test.task.id))!.status,
        TaskStatus.completed,
      );
      expect(test.scheduler.reconciles, 2); // app startup and one completion
      expect(appRouter.state.uri.path, '/tasks');
      appRouter.go('qdone://task/${test.task.id}');
      await _settle(tester);
      expect(_detailText('Выполнена'), findsOneWidget);
      expect(_detailText('Вернуть в активные').hitTestable(), findsOneWidget);
      await _tap(tester, _detailText('Вернуть в активные'));
      expect(
        (await test.repository.getById(test.task.id))!.status,
        TaskStatus.active,
      );
      expect(appRouter.state.uri.path, '/tasks');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'open a deep link with an escaped task id, even without a back-stack',
    (tester) async {
      final test = await _openApp(
        tester,
        id: 'проверка/макет #1',
        forceRoute: true,
      );
      expect(_detailText(test.task.title), findsOneWidget);
      await _tap(tester, find.byType(BackButton));
      expect(appRouter.state.uri.path, '/tasks');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'short screen with 200% text can scroll over checklist and history to finish',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final test = await _openApp(
        tester,
        forceRoute: true,
        size: const Size(320, 390),
        recurring: true,
        withChecklist: true,
        withMarks: true,
      );
      final chart = find.byKey(const ValueKey('task-history-chart'));
      await tester.ensureVisible(chart);
      await _settle(tester);
      expect(chart, findsOneWidget);
      final done = _detailText('Готово');
      final contentScroll = find
          .descendant(
            of: find.byType(TaskDetailPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        done.hitTestable(),
        180,
        scrollable: contentScroll,
      );
      await _tap(tester, done.hitTestable());
      expect(appRouter.state.uri.path, '/tasks');
      final task = await test.repository.getById(test.task.id);
      expect(task?.status, TaskStatus.active);
      expect(task!.dueDateTime.isAfter(test.task.dueDateTime), isTrue);
      final marks = await test.repository.readCompletionHistory();
      expect(marks.any((mark) => mark.key == occurrenceKey(test.task)), isTrue);
      appRouter.go('qdone://task/${test.task.id}');
      await _settle(tester);
      final count = tester.widget<Text>(
        find.byKey(const ValueKey('task-history-count')),
      );
      expect(count.data, '7');
      expect(tester.takeException(), isNull);
    },
  );
}

void _expectLoaded(WidgetTester tester, _Harness test) {
  expect(
    find.byKey(const ValueKey('task-detail-title')),
    findsOneWidget,
    reason:
        '${appRouter.state.uri}; ${test.container.read(taskByIdProvider(test.task.id))}',
  );
}

Finder _detailText(String value) => find.descendant(
  of: find.byType(TaskDetailPage),
  matching: find.text(value),
);

Future<void> _openCard(WidgetTester tester, Task task) async {
  if (find.widgetWithText(TaskCard, task.title).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.widgetWithText(TaskCard, task.title),
      180,
    );
  }
  await _tap(
    tester,
    find.descendant(
      of: find.widgetWithText(TaskCard, task.title),
      matching: find.byTooltip('Открыть задачу'),
    ),
  );
  expect(appRouter.state.uri.path, '/focus/${task.id}');
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    // Drift and the navigator can finish work in different zones. Give real
    // SQLite/platform futures a turn before advancing the Flutter test clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
  }
  await tester.pump();
}

typedef _Harness = ({
  Task task,
  ProviderContainer container,
  SharedPreferences prefs,
  LocalTaskRepository repository,
  _SilentScheduler scheduler,
  GlobalKey capture,
});

Future<_Harness> _openApp(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool forceRoute = false,
  bool recurring = false,
  bool withChecklist = false,
  bool withMarks = false,
  String? legacyNote,
  bool demoAlarmPermissions = false,
  String id = 'preview-task',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final database = QDoneDatabase(NativeDatabase.memory());
  final repository = LocalTaskRepository(database, TaskLocalDataSource(prefs));
  final now = DateTime.now();
  final due = DateTime(now.year, now.month, now.day, 17, 30);
  final task = Task(
    id: id,
    title: withChecklist
        ? 'Подвести итоги дня'
        : 'Подготовить макет объявления',
    description: withChecklist
        ? 'Собрать итог дня и освободить голову для завтрашней работы.'
        : 'Собрать первый вариант для команды. Уместить заголовок и кнопку на одном экране.',
    recurrenceRule: recurring
        ? RecurrenceRule(
            type: RecurrenceType.daily,
            isEnabled: true,
            startDate: due,
          )
        : const RecurrenceRule(),
    subtasks: withChecklist
        ? const [
            TaskSubtask(
              id: 'review',
              title: 'Проверить незакрытые задачи',
              done: true,
            ),
            TaskSubtask(id: 'pick', title: 'Выбрать три приоритета на завтра'),
            TaskSubtask(
              id: 'note',
              title: 'Записать короткий итог для команды',
            ),
          ]
        : const [],

    createdAt: now,
    dueDate: due,
    dueTime: TimeOfDay.fromDateTime(due),
    category: const TaskCategory(
      id: 'design',
      name: 'Проекты',
      colorValue: 0xFF46436D,
    ),
    priority: TaskPriority.high,
    reminders: [
      Reminder(
        id: 'before',
        taskId: id,
        dateTime: due.subtract(const Duration(minutes: 30)),
      ),
      Reminder(id: 'disabled', taskId: id, dateTime: due, isEnabled: false),
    ],
  );
  await tester.runAsync(() async {
    await repository.saveAll([task]);
    if (legacyNote != null) await prefs.setString(_legacyKey(task), legacyNote);
    if (withMarks) {
      for (final (index, delta) in [6, 5, 3, 3, 1, 0].indexed) {
        final done = DateTime(now.year, now.month, now.day - delta, 8);
        final scheduled = DateTime(
          now.year,
          now.month,
          now.day - 8 + index,
          17,
          30,
        );
        await repository.putCompletion(
          TaskOccurrenceCompletion(
            id: 'saved-$index',
            key: (
              taskId: task.id,
              day: localDayKey(scheduled),
              minute: 17 * 60 + 30,
            ),
            completedAt: done,
            completedDay: localDayKey(done),
          ),
        );
      }
    }
  });
  final scheduler = _SilentScheduler();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      if (demoAlarmPermissions)
        notificationServiceProvider.overrideWithValue(_DemoPermissions()),
      taskRepositoryProvider.overrideWithValue(repository),
      notificationSchedulerProvider.overrideWithValue(scheduler),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await database.close();
  });
  final capture = GlobalKey();
  appRouter.go(
    forceRoute ? 'qdone://focus/${Uri.encodeComponent(task.id)}' : '/tasks',
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(key: capture, child: const QDoneApp()),
    ),
  );
  await _settle(tester);
  return (
    task: task,
    container: container,
    prefs: prefs,
    repository: repository,
    scheduler: scheduler,
    capture: capture,
  );
}

/// The host is not Android. This fixture illustrates an allowed notification
/// channel with approximate timing without claiming that a device granted it.
class _DemoPermissions extends NotificationService {
  _DemoPermissions() : super(FlutterLocalNotificationsPlugin());
  @override
  Future<NotificationCapabilityStatus> capabilityStatus() async =>
      const NotificationCapabilityStatus(
        notificationsEnabled: true,
        exactAlarmsEnabled: false,
      );
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String directory,
  String theme,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/qdone-task-detail-$theme.png',
      ).writeAsBytes(png.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

String _legacyKey(Task task) =>
    'qdone.focus.next-step.v1.'
    '${Uri.encodeComponent(task.id)}.${task.createdAt.millisecondsSinceEpoch}';

class _SilentScheduler extends Fake implements NotificationScheduler {
  int reconciles = 0;
  @override
  Future<NotificationSchedulerStatus> reconcile({
    bool forceReset = false,
  }) async {
    reconciles++;
    return const NotificationSchedulerStatus(
      scheduledCount: 0,
      maxScheduledCount: 48,
      lastSyncedAt: null,
    );
  }
}

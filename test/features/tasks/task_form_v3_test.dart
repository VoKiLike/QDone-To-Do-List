import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/notifications/notification_service.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _reveal(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'editor buttons, pickers and chips use the create-key shoulder in all palettes',
    (tester) async {
      final theme = ValueNotifier(AppTheme.light());
      addTearDown(theme.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeData>(
          valueListenable: theme,
          builder: (_, data, _) => MaterialApp(
            theme: data,
            themeAnimationDuration: Duration.zero,
            home: Scaffold(body: TaskFormSheet(onSubmit: (_) async {})),
          ),
        ),
      );
      final draft = find.widgetWithText(TextField, 'Название');
      await tester.enterText(draft, 'Черновик задачи');
      final save = find.ancestor(
        of: find.text('Создать задачу'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      final date = find
          .descendant(
            of: find.byType(TaskFormPickerButton).first,
            matching: find.byType(Material),
          )
          .first;
      final lead = find.widgetWithText(ChoiceChip, 'За 15 мин.');
      for (final (data, light) in [
        (AppTheme.light(), true),
        (AppTheme.dark(), false),
        (AppTheme.indigo(), false),
        (AppTheme.turquoise(), false),
      ]) {
        theme.value = data;
        await tester.pumpAndSettle();
        final shapes = [
          tester.widget<FilledButton>(save).style!.shape!.resolve({}),
          tester.widget<Material>(date).shape,
          tester.widget<ChoiceChip>(lead).shape,
        ];
        for (final shape in shapes) {
          expect(shape, isA<QDoneShape>());
          expect((shape! as QDoneShape).angular, light);
          final path = shape.getOuterPath(const Rect.fromLTWH(0, 0, 100, 48));
          expect(path.contains(const Offset(2, 2)), light);
          expect(path.contains(const Offset(98, 2)), isFalse);
        }
        expect(
          find.widgetWithText(TextField, 'Черновик задачи'),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'one-off in the past cannot silently save without its requested alert',
    (tester) async {
      TaskFormValue? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialDate: DateTime(2020, 1, 1),
              initialTime: const TimeOfDay(hour: 8, minute: 0),
              onSubmit: (v) async {
                saved = v;
              },
            ),
          ),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Название'),
        'Вчера',
      );
      await _tap(tester, find.text('Создать задачу'));
      expect(find.text('Срок уже прошёл'), findsOneWidget);
      expect(saved, isNull);
      await _tap(tester, find.text('Вернуться к сроку'));
      expect(find.widgetWithText(TextField, 'Вчера'), findsOneWidget);
      await _tap(tester, find.text('Создать задачу'));
      await _tap(tester, find.text('Без напоминания'));
      expect(saved!.reminderTimes, isEmpty);
    },
  );

  testWidgets(
    'native three-stop rails save their values and two distinct alarm offsets',
    (tester) async {
      TaskFormValue? saved;
      final date = DateTime.now().add(const Duration(days: 3));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialDate: date,
              initialTime: const TimeOfDay(hour: 12, minute: 0),
              onSubmit: (value) async {
                saved = value;
              },
            ),
          ),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Название'),
        'Проверить сборку',
      );
      for (final (label, right) in [('Приоритет', true), ('Энергия', false)]) {
        final rail = find.byKey(ValueKey('scale-$label'));
        await _reveal(tester, rail);
        final box = tester.getRect(rail);
        await tester.tapAt(
          Offset(right ? box.right - 20 : box.left + 20, box.center.dy),
        );
        await tester.pumpAndSettle();
      }
      await _tap(tester, find.text('Добавить второе напоминание'));
      final second = find.byKey(const ValueKey('second-reminder'));
      await _tap(
        tester,
        find.descendant(of: second, matching: find.text('За 1 ч.')),
      );
      await _tap(tester, find.text('Создать задачу'));
      final due = DateTime(date.year, date.month, date.day, 12);
      expect(saved!.priority, TaskPriority.high);
      expect(saved!.energyLevel, EnergyLevel.low);
      expect(saved!.reminderTimes.toSet(), {
        due.subtract(const Duration(minutes: 15)),
        due.subtract(const Duration(hours: 1)),
      });
    },
  );

  testWidgets(
    'disabled Android capability never opens settings until requested, preserves draft',
    (tester) async {
      final service = _PermissionService();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              notificationService: service,
              onSubmit: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.checks, 1);
      expect(service.prompts, 0);
      await tester.enterText(
        find.widgetWithText(TextField, 'Название'),
        'Чужой номер аудитории',
      );
      await _tap(tester, find.text('Разрешить уведомления'));
      expect(service.prompts, 1);
      expect(find.textContaining('может отложить уведомление'), findsOneWidget);
      expect(
        find.widgetWithText(TextField, 'Чужой номер аудитории'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'overdue recurring task can enable a future offset without shifting its cursor',
    (tester) async {
      final oldDay = DateTime(2020, 5, 1);
      final task = Task(
        id: 'a',
        title: 'Проверка',
        createdAt: oldDay,
        dueDate: oldDay,
        dueTime: const TimeOfDay(hour: 10, minute: 0),
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.daily,
          isEnabled: true,
          timesOfDay: [
            TimeOfDay(hour: 8, minute: 0),
            TimeOfDay(hour: 10, minute: 0),
          ],
        ),
        category: TaskFormCategories.personal,
      );
      TaskFormValue? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTask: task,
              onSubmit: (v) async {
                saved = v;
              },
            ),
          ),
        ),
      );
      await _tap(tester, find.text('Напомнить о задаче'));
      await _tap(tester, find.text('Сохранить изменения'));
      expect(saved!.dueTime, task.dueTime);
      expect(saved!.recurrenceRule.timesOfDay, task.recurrenceRule.timesOfDay);
      expect(
        saved!.reminderTimes.single,
        task.dueDateTime.subtract(const Duration(minutes: 15)),
      );
    },
  );

  testWidgets('in a narrow large-type editor no control overflows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: TaskFormSheet(onSubmit: (_) async {})),
      ),
    );
    final offset = find.byType(TaskFormOffset).first;
    await tester.ensureVisible(offset);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _PermissionService extends NotificationService {
  _PermissionService() : super(FlutterLocalNotificationsPlugin());
  int checks = 0;
  int prompts = 0;
  bool allowed = false;

  @override
  Future<NotificationCapabilityStatus> capabilityStatus() async {
    checks++;
    return NotificationCapabilityStatus(
      notificationsEnabled: allowed,
      exactAlarmsEnabled: false,
    );
  }

  @override
  Future<NotificationPromptInfo> notificationPromptInfo() async =>
      const NotificationPromptInfo(
        runtime: true,
        attempted: false,
        rationale: false,
        granted: false,
      );

  @override
  Future<bool> markNotificationPromptAttempt() async => true;

  @override
  Future<bool> requestPermissions() async {
    prompts++;
    return allowed = true;
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';

void main() {
  const hapticsChannel = MethodChannel('qdone/haptics');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(hapticsChannel, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(hapticsChannel, null);
  });

  testWidgets('empty title shows validation and keeps sheet mounted', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TaskFormSheet(onSubmit: (_) async {})),
      ),
    );

    final createButton = find.text('Создать задачу');
    await tester.scrollUntilVisible(
      createButton,
      400,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    expect(find.text('Введите название задачи'), findsOneWidget);
    expect(find.byType(TaskFormSheet), findsOneWidget);
  });

  testWidgets('edit form prefills existing task title', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskFormSheet(initialTask: _task(), onSubmit: (_) async {}),
        ),
      ),
    );

    expect(find.widgetWithText(TextField, 'Existing task'), findsOneWidget);
  });

  testWidgets('edit form restores two task reminders', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskFormSheet(
            initialTask: _taskWithTwoReminders(),
            onSubmit: (_) async {},
          ),
        ),
      ),
    );

    expect(find.text('Первое напоминание'), findsOneWidget);
    expect(find.text('Второе напоминание'), findsOneWidget);
    expect(find.text('Время второго напоминания'), findsOneWidget);
  });

  testWidgets('custom reminder interval accepts direct numeric input', (
    tester,
  ) async {
    var selectedValue = 15;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskFormReminderTimingEditor(
            title: 'Первое напоминание',
            value: selectedValue,
            unit: RecurrenceIntervalUnit.minutes,
            onPresetSelected: (_) {},
            onValueChanged: (value) => selectedValue = value,
            onUnitChanged: (_) {},
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.edit_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '45');
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();

    expect(selectedValue, 45);
  });

  testWidgets('subtask editor keeps vertical checklist and caps at fifteen', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TaskFormSheet(onSubmit: (_) async {})),
      ),
    );
    final addButton = find.byKey(const Key('add-subtask-button'));
    final scrollable = find.byType(Scrollable).last;

    for (var index = 0; index < 16; index++) {
      await tester.scrollUntilVisible(addButton, 180, scrollable: scrollable);
      await tester.tap(addButton);
      await tester.pump();
    }

    expect(find.byKey(const Key('subtask-field-14')), findsOneWidget);
    expect(find.byKey(const Key('subtask-field-15')), findsNothing);
    expect(find.text('Достигнут лимит 15'), findsOneWidget);
  });

  testWidgets('completed subtask is restored with a strike-through style', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskFormSheet(
            initialTask: _task().copyWith(
              subtasks: const <TaskSubtask>[
                TaskSubtask(
                  id: 'step-1',
                  title: 'Готовый шаг',
                  isCompleted: true,
                ),
              ],
            ),
            onSubmit: (_) async {},
          ),
        ),
      ),
    );

    final field = tester.widget<TextField>(
      find.byKey(const Key('subtask-field-0')),
    );
    expect(field.style?.decoration, TextDecoration.lineThrough);
  });
}

Task _task() {
  return Task(
    id: 'task-1',
    title: 'Existing task',
    createdAt: DateTime(2026, 5, 10),
    dueDate: DateTime(2026, 5, 11),
    dueTime: const TimeOfDay(hour: 9, minute: 0),
    category: const TaskCategory(
      id: 'personal',
      name: 'Личное',
      colorValue: 0xFF8B5CF6,
    ),
  );
}

Task _taskWithTwoReminders() {
  final task = _task();
  return task.copyWith(
    reminders: <Reminder>[
      Reminder(
        id: 'reminder-day',
        taskId: task.id,
        dateTime: task.dueDateTime.subtract(const Duration(days: 1)),
      ),
      Reminder(id: 'reminder-due', taskId: task.id, dateTime: task.dueDateTime),
    ],
  );
}

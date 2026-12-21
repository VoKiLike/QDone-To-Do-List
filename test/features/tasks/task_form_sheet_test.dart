import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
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
        theme: AppTheme.light(),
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
        theme: AppTheme.light(),
        home: Scaffold(
          body: TaskFormSheet(initialTask: _task(), onSubmit: (_) async {}),
        ),
      ),
    );

    expect(find.widgetWithText(TextField, 'Existing task'), findsOneWidget);
  });
  testWidgets(
    'saving legacy hourly task keeps its due time, not obsolete extra clocks',
    (tester) async {
      final task = _task().copyWith(
        recurrenceRule: const RecurrenceRule(
          type: RecurrenceType.custom,
          intervalUnit: RecurrenceIntervalUnit.hours,
          timesOfDay: [
            TimeOfDay(hour: 7, minute: 0),
            TimeOfDay(hour: 10, minute: 0),
          ],
          isEnabled: true,
        ),
      );
      TaskFormValue? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTask: task,
              onSubmit: (value) async {
                saved = value;
              },
            ),
          ),
        ),
      );
      expect(find.byType(TaskFormMultipleTimesEditor), findsNothing);
      final button = find.text('Сохранить изменения');
      await tester.scrollUntilVisible(
        button,
        400,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(saved?.recurrenceRule.timesOfDay, isEmpty);
      expect(saved?.dueTime, task.dueTime);
    },
  );

  testWidgets(
    'saving a monthly task without changing its date keeps the original cycle',
    (tester) async {
      final task = _task().copyWith(
        dueDate: DateTime(2027, 2, 28),
        recurrenceRule: RecurrenceRule(
          type: RecurrenceType.monthly,
          startDate: DateTime(2027, 1, 31),
          endDate: DateTime(2028, 1, 31),
          isEnabled: true,
        ),
      );
      TaskFormValue? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTask: task,
              onSubmit: (value) async {
                saved = value;
              },
            ),
          ),
        ),
      );
      final button = find.text('Сохранить изменения');
      await tester.scrollUntilVisible(
        button,
        400,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(saved?.recurrenceRule.startDate, DateTime(2027, 1, 31));
      expect(saved?.recurrenceRule.endDate, task.recurrenceRule.endDate);
    },
  );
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

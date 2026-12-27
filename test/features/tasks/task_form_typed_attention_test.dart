import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_attention.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';

Future<void> _selectTime(WidgetTester tester, TimeOfDay value) async {
  final field = find.byType(TaskFormPickerButton).at(1);
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  final picker = find.byType(TimePickerDialog);
  expect(picker, findsOneWidget);
  Navigator.of(tester.element(picker)).pop(value);
  await tester.pumpAndSettle();
}

Future<void> _selectDate(WidgetTester tester, DateTime value) async {
  final field = find.byType(TaskFormPickerButton).first;
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  final picker = find.byType(DatePickerDialog);
  expect(picker, findsOneWidget);
  Navigator.of(tester.element(picker)).pop(value);
  await tester.pumpAndSettle();
}

Future<void> _form(
  WidgetTester tester, {
  required DateTime date,
  required TimeOfDay time,
  required Map<TaskFormField, String> attention,
  RecurrenceRule? typedRule,
  required Future<void> Function(TaskFormValue) onSubmit,
}) async {
  tester.view.physicalSize = const Size(420, 930);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: TaskFormSheet(
          initialTitle: 'Полить растения',
          initialDate: date,
          initialTime: time,
          initialRecurrenceRule: typedRule,
          initialReminderOffsets: const [],
          initialAttention: attention,
          onSubmit: onSubmit,
        ),
      ),
    ),
  );
}

Finder get _create => find.ancestor(
  of: find.text('Создать задачу'),
  matching: find.byWidgetPredicate((w) => w is FilledButton),
);
bool _allowed(WidgetTester tester) =>
    tester.widget<FilledButton>(_create).onPressed != null;

void main() {
  testWidgets(
    'explicit valid time correction clears only typed repeat conflict',
    (tester) async {
      TaskFormValue? saved;
      const slots = [TimeOfDay(hour: 19, minute: 0)];
      await _form(
        tester,
        date: DateTime(2030, 7, 15),
        time: const TimeOfDay(hour: 15, minute: 0),
        typedRule: const RecurrenceRule(
          type: RecurrenceType.daily,
          isEnabled: true,
          timesOfDay: slots,
        ),
        attention: const {
          TaskFormField.repeat: 'Срок не совпадает с расписанием',
        },
        onSubmit: (v) async {
          saved = v;
        },
      );
      expect(_allowed(tester), isFalse);
      await _selectTime(tester, const TimeOfDay(hour: 16, minute: 0));
      expect(_allowed(tester), isFalse);
      await _selectTime(tester, slots.single);
      expect(_allowed(tester), isTrue);
      await tester.ensureVisible(_create);
      await tester.tap(_create);
      await tester.pumpAndSettle();
      expect(saved?.dueTime, slots.single);
      expect(saved?.recurrenceRule.timesOfDay, slots);
    },
  );

  testWidgets(
    'deadline correction respects explicit anchor, cadence and end date',
    (tester) async {
      TaskFormValue? saved;
      final start = DateTime(2030, 7, 1);
      final end = DateTime(2030, 7, 15, 23, 59, 59);
      await _form(
        tester,
        date: start,
        time: const TimeOfDay(hour: 15, minute: 0),
        typedRule: RecurrenceRule(
          type: RecurrenceType.custom,
          interval: 2,
          intervalUnit: RecurrenceIntervalUnit.weeks,
          isEnabled: true,
          selectedWeekdays: const [1],
          timesOfDay: const [TimeOfDay(hour: 19, minute: 0)],
          startDate: start,
          endDate: end,
        ),
        attention: const {
          TaskFormField.repeat: 'Срок не совпадает с расписанием',
        },
        onSubmit: (v) async {
          saved = v;
        },
      );
      await _selectDate(tester, DateTime(2030, 6, 24));
      await _selectTime(tester, const TimeOfDay(hour: 19, minute: 0));
      expect(_allowed(tester), isFalse); // before explicit start
      await _selectDate(tester, DateTime(2030, 7, 8));
      expect(_allowed(tester), isFalse); // wrong cadence, even though Monday
      await _selectDate(tester, DateTime(2030, 7, 29));
      expect(_allowed(tester), isFalse); // past explicit end
      await _selectDate(tester, DateTime(2030, 7, 15));
      expect(_allowed(tester), isTrue);
      await tester.ensureVisible(_create);
      await tester.tap(_create);
      await tester.pumpAndSettle();
      expect(saved?.recurrenceRule.startDate, start);
      expect(saved?.recurrenceRule.endDate, end);
      expect(saved?.dueDate, DateTime(2030, 7, 15));
    },
  );

  testWidgets(
    'unknown raw repeat is not resolved by unrelated deadline changes',
    (tester) async {
      await _form(
        tester,
        date: DateTime(2030, 7, 15),
        time: const TimeOfDay(hour: 15, minute: 0),
        attention: const {TaskFormField.repeat: 'непонятный повтор'},
        onSubmit: (_) async {
          fail('Неоднозначный повтор нельзя сохранить');
        },
      );
      await _selectDate(tester, DateTime(2030, 7, 16));
      await _selectTime(tester, const TimeOfDay(hour: 19, minute: 0));
      expect(_allowed(tester), isFalse);
      expect(find.textContaining('непонятный повтор'), findsOneWidget);
    },
  );

  testWidgets(
    'still unspecified time cannot be validated using suggested default',
    (tester) async {
      await _form(
        tester,
        date: DateTime(2030, 7, 15),
        time: const TimeOfDay(hour: 19, minute: 0),
        typedRule: const RecurrenceRule(
          type: RecurrenceType.daily,
          isEnabled: true,
          timesOfDay: [TimeOfDay(hour: 19, minute: 0)],
        ),
        attention: const {
          TaskFormField.repeat: 'Срок не совпадает',
          TaskFormField.time: '',
        },
        onSubmit: (_) async {},
      );
      await _selectDate(tester, DateTime(2030, 7, 16));
      expect(_allowed(tester), isFalse);
      expect(find.textContaining('Срок не совпадает'), findsOneWidget);
      await _selectTime(tester, const TimeOfDay(hour: 19, minute: 0));
      expect(_allowed(tester), isTrue);
    },
  );
}

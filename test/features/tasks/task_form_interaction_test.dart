import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_actions.dart';

void main() {
  testWidgets('category choices keep checkmark and dismiss without changing', (
    tester,
  ) async {
    var selected = 'Работа';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.indigo(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => TaskFormSelect<String>(
              title: 'Категория',
              value: selected,
              icon: Icons.category_outlined,
              options: const ['Личное', 'Работа'],
              label: (s) => s,
              onChanged: (v) => setState(() => selected = v),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Работа'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected, 'Работа');
    await tester.tap(find.text('Работа'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Личное'));
    await tester.pumpAndSettle();
    expect(selected, 'Личное');
  });

  testWidgets(
    'native dial opens keyboard with selected hours; one tap selects minutes',
    (tester) async {
      TimeOfDay? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () async {
                  chosen = await showTaskTimePicker(
                    c,
                    const TimeOfDay(hour: 10, minute: 34),
                  );
                },
                child: const Text('Выбрать время'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Выбрать время'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      final edits = find.byType(EditableText);
      final hours = tester.widget<EditableText>(edits.first);
      expect(hours.focusNode.hasFocus, isTrue);
      expect(
        hours.controller.selection.textInside(hours.controller.text),
        hours.controller.text,
      );
      Future<void> digit(EditableText field, String digit) async {
        final v = field.controller.value, s = v.selection;
        final t = v.text.replaceRange(s.start, s.end, digit);
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: t,
            selection: TextSelection.collapsed(offset: s.start + 1),
          ),
        );
        await tester.pump();
      }

      expect(hours.keyboardType, TextInputType.number);
      await digit(hours, '0');
      await digit(hours, '8');
      final rect = tester.getRect(find.byType(TextField).at(1));
      await tester.tapAt(Offset(rect.left + 3, rect.center.dy));
      await tester.pumpAndSettle();
      final minutes = tester.widget<EditableText>(edits.at(1));
      expect(minutes.focusNode.hasFocus, isTrue);
      expect(
        minutes.controller.selection.textInside(minutes.controller.text),
        '34',
      );
      await digit(minutes, '0');
      await tester.tapAt(Offset(rect.right - 3, rect.center.dy));
      await tester.pump();
      expect(minutes.controller.selection.isCollapsed, isTrue);
      await digit(minutes, '5');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(chosen, const TimeOfDay(hour: 8, minute: 5));
    },
  );
  testWidgets(
    '24-hour keyboard keeps dial, padded target, IME Next and cancellation',
    (tester) async {
      TimeOfDay? result;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () async {
                  result = await showTaskTimePicker(
                    c,
                    const TimeOfDay(hour: 23, minute: 49),
                  );
                },
                child: const Text('Time'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Time'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(TextField).first);
      await tester.tapAt(Offset(rect.left + 3, rect.center.dy));
      await tester.pump();
      final hour = tester.widget<EditableText>(find.byType(EditableText).first);
      expect(hour.controller.selection.textInside(hour.controller.text), '23');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final minute = tester.widget<EditableText>(
        find.byType(EditableText).last,
      );
      expect(minute.focusNode.hasFocus, true);
      expect(
        minute.controller.selection.textInside(minute.controller.text),
        '49',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    },
  );
}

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
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => showTaskTimePicker(
                  c,
                  const TimeOfDay(hour: 10, minute: 34),
                ),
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
      await tester.tap(edits.at(1));
      await tester.pumpAndSettle();
      final minutes = tester.widget<EditableText>(edits.at(1));
      expect(minutes.focusNode.hasFocus, isTrue);
      expect(
        minutes.controller.selection.textInside(minutes.controller.text),
        '34',
      );
    },
  );
}

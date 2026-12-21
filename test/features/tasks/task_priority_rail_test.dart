import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';

void main() {
  testWidgets(
    'priority rail has three color stops and a readable current value in every palette',
    (tester) async {
      for (final theme in [
        AppTheme.light(),
        AppTheme.dark(),
        AppTheme.indigo(),
        AppTheme.turquoise(),
      ]) {
        var value = TaskPriority.low;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, set) => TaskFormScale<TaskPriority>(
                  label: 'Приоритет',
                  value: value,
                  values: TaskPriority.values,
                  itemLabel: (v) => v.label,
                  onChanged: (v) => set(() => value = v),
                ),
              ),
            ),
          ),
        );
        final scale = find.byKey(const ValueKey('scale-Приоритет'));
        expect(find.text('Низкий'), findsOneWidget);
        final gradients = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .map((d) => d.gradient)
            .whereType<LinearGradient>();
        expect(gradients.any((g) => g.colors.toSet().length == 3), isTrue);
        final bounds = tester.getRect(scale);
        await tester.tapAt(bounds.center);
        await tester.pumpAndSettle();
        expect(value, TaskPriority.medium);
        expect(find.text('Средний'), findsOneWidget);
        await tester.tapAt(Offset(bounds.right - 20, bounds.center.dy));
        await tester.pumpAndSettle();
        expect(value, TaskPriority.high);
        expect(find.text('Высокий'), findsOneWidget);
      }
    },
  );
}

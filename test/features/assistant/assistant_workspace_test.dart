import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';

void main() {
  testWidgets(
    'manual mode labels its limits; cancel retains note; save clears it',
    (tester) async {
      TaskSuggestion? reviewed;
      var confirm = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AssistantWorkspace(
            clock: () => DateTime(2026, 12, 31, 23),
            onBack: () {},
            onReview: (draft) async {
              reviewed = draft;
              return confirm;
            },
          ),
        ),
      );
      final note = find.byKey(const ValueKey('assistant-note'));
      final review = find.byKey(const ValueKey('assistant-review'));
      expect(find.text('ИИ-модель не установлена'), findsOneWidget);
      expect(tester.widget<FilledButton>(review).onPressed, isNull);
      await tester.ensureVisible(find.text('Вставить пример'));
      await tester.tap(find.text('Вставить пример'));
      await tester.pumpAndSettle();
      expect(reviewed, isNull);
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(reviewed?.localDue, DateTime(2027, 1, 1, 9, 30));
      expect(
        tester.widget<TextField>(note).controller!.text,
        contains('подготовить урок'),
      );
      confirm = true;
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(note).controller!.text, isEmpty);
    },
  );

  testWidgets(
    'prefill remains an editable creation; only explicit save submits',
    (tester) async {
      TaskFormValue? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTitle: 'Подготовить отчёт',
              initialDescription: 'За квартал',
              initialDate: DateTime(2030, 3, 5),
              initialTime: const TimeOfDay(hour: 14, minute: 5),
              initialSubtasks: const [
                TaskSubtask(id: 's1', title: 'Проверить цифры'),
              ],
              notificationsEnabled: false,
              onSubmit: (value) async => saved = value,
            ),
          ),
        ),
      );
      expect(saved, isNull);
      final title = find.widgetWithText(TextField, 'Подготовить отчёт');
      await tester.enterText(title, 'Согласовать отчёт');
      final save = find.text('Создать задачу');
      await tester.scrollUntilVisible(
        save,
        400,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved?.title, 'Согласовать отчёт');
      expect(saved?.description, 'За квартал');
      expect(saved?.subtasks.single.title, 'Проверить цифры');
      expect(saved?.dueTime, const TimeOfDay(hour: 14, minute: 5));
    },
  );
}

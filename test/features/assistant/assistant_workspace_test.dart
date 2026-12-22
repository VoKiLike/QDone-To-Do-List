import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';

void main() {
  testWidgets(
    'review action ink clears 4.5:1 on each gradient in both interfaces and all four palettes',
    (tester) async {
      for (final theme in [
        for (final style in InterfaceStyle.values) ...[
          AppTheme.light(style),
          AppTheme.dark(style),
          AppTheme.indigo(style),
          AppTheme.turquoise(style),
        ],
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: AssistantWorkspace(
                key: ObjectKey(theme),

                onReview: (_) async => false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Подготовить урок'));
        await tester.tap(find.text('Подготовить урок'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pumpAndSettle();
        final action = find.byKey(const ValueKey('assistant-review'));
        final label = tester.widget<Text>(
          find.descendant(of: action, matching: find.text('Добавить в план')),
        );
        final ink = label.style!.color!.computeLuminance();
        final panel =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: action,
                            matching: find.byWidgetPredicate(
                              (w) =>
                                  w is DecoratedBox &&
                                  w.decoration is ShapeDecoration &&
                                  (w.decoration as ShapeDecoration).gradient
                                      is LinearGradient,
                            ),
                          )
                          .first,
                    )
                    .decoration
                as ShapeDecoration;
        for (final stop in (panel.gradient! as LinearGradient).colors) {
          final paper = stop.computeLuminance();
          final contrast = ink > paper
              ? (ink + .05) / (paper + .05)
              : (paper + .05) / (ink + .05);
          expect(contrast, greaterThanOrEqualTo(4.5));
        }
      }
    },
  );

  testWidgets(
    'manual mode labels limits; cancel retains draft and save disables duplicates',
    (tester) async {
      TaskSuggestion? reviewed;
      var confirm = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AssistantWorkspace(
              clock: () => DateTime(2026, 12, 31, 23),

              onReview: (draft) async {
                reviewed = draft;
                return confirm;
              },
            ),
          ),
        ),
      );
      final note = find.byKey(const ValueKey('assistant-note'));
      final review = find.byKey(const ValueKey('assistant-review'));
      expect(find.text('ИИ-модель не установлена'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.descendant(
                of: find.byKey(const ValueKey('assistant-send')),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.ensureVisible(find.text('Подготовить урок'));
      await tester.tap(find.text('Подготовить урок'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpAndSettle();
      expect(reviewed, isNull);
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(reviewed?.localDue, DateTime(2027, 1, 1, 9, 30));
      expect(find.text('Черновик задачи'), findsOneWidget);
      confirm = true;
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(note).controller!.text, isEmpty);
      expect(find.text('Добавлено в план'), findsOneWidget);
      expect(review, findsNothing);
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

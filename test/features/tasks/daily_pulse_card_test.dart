import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/presentation/widgets/daily_pulse_card.dart';

void main() {
  testWidgets('shows partial daily completion as a percentage', (tester) async {
    await _pumpCard(
      tester,
      const TaskDailySummary(completed: 3, remaining: 1),
      AppTheme.dark(),
    );

    expect(find.text('75%'), findsOneWidget);
    expect(find.text('Выполнено задач'), findsOneWidget);
    expect(find.text('3 из 4'), findsOneWidget);
  });

  testWidgets('shows an explicit empty-day state', (tester) async {
    await _pumpCard(tester, const TaskDailySummary(), AppTheme.light());

    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Задач на сегодня нет'), findsOneWidget);
    expect(find.text('Свободный день'), findsOneWidget);
  });

  testWidgets('shows a completed state at one hundred percent', (tester) async {
    await _pumpCard(
      tester,
      const TaskDailySummary(completed: 4),
      AppTheme.indigo(),
    );

    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Выполнено задач'), findsOneWidget);
    expect(find.text('4 из 4'), findsOneWidget);
  });

  testWidgets('renders the progress ring in every application palette', (
    tester,
  ) async {
    final themes = <ThemeData>[
      AppTheme.dark(),
      AppTheme.light(),
      AppTheme.indigo(),
      AppTheme.turquoise(),
    ];

    for (final theme in themes) {
      await _pumpCard(
        tester,
        const TaskDailySummary(completed: 2, remaining: 3, overdue: 1),
        theme,
      );
      expect(find.byKey(const Key('daily-progress-ring')), findsOneWidget);
      expect(find.text('2 из 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}

Future<void> _pumpCard(
  WidgetTester tester,
  TaskDailySummary summary,
  ThemeData theme,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: DailyPulseCard(summary: summary),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

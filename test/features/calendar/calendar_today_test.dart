import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/features/calendar/presentation/controllers/calendar_controller.dart';
import 'package:qdone/features/calendar/presentation/pages/calendar_page.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru_RU'));
  testWidgets('Сегодня returns the visible month and its tasks from far away', (
    tester,
  ) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final away = DateTime(today.year, today.month + 4, 12);
    final task = Task(
      id: 'today',
      title: 'Проверить задачи на сегодня',
      createdAt: today,
      dueDate: today,
      dueTime: const TimeOfDay(hour: 16, minute: 0),
      category: QDoneCategories.personal,
    );
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final ranges = <TaskDateRange>[];
    tester.view.physicalSize = const Size(320, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          selectedCalendarDayProvider.overrideWith((ref) => away),
          tasksForRangeProvider.overrideWith((ref, range) {
            ranges.add(range);
            return [
              if (!today.isBefore(range.from) && !today.isAfter(range.to)) task,
            ];
          }),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: const CalendarPage(),
        ),
      ),
    );
    await tester.pump();
    Finder title(DateTime day) {
      final value = DateFormat.yMMMM('ru_RU').format(day);
      return find.text(value[0].toUpperCase() + value.substring(1));
    }

    expect(title(away), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Сегодня')).dy,
      greaterThan(tester.getBottomLeft(find.text('Календарь')).dy),
    );
    expect(find.text(task.title), findsNothing);
    await tester.drag(find.byType(PageView), const Offset(-240, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(title(DateTime(away.year, away.month + 1)), findsOneWidget);
    await tester.tap(find.byTooltip('Предыдущий месяц'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(title(away), findsOneWidget);
    await tester.tap(find.text('Сегодня'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(title(today), findsOneWidget);
    expect(title(away), findsNothing);
    expect(ranges.last.from, DateTime(today.year, today.month - 1));
    expect(
      ranges.last.to,
      DateTime(today.year, today.month + 2, 0, 23, 59, 59),
    );
    expect(
      ProviderScope.containerOf(
        tester.element(find.byType(CalendarPage)),
      ).read(selectedCalendarDayProvider),
      today,
    );
    await tester.scrollUntilVisible(
      find.text(task.title),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(task.title), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

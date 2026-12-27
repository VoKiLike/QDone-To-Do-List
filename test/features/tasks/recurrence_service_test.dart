import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

void main() {
  const service = RecurrenceService();
  const category = TaskCategory(
    id: 'health',
    name: 'Health',
    colorValue: 0xFF2DD4BF,
  );

  Task taskWithRule(RecurrenceRule rule) {
    return Task(
      id: 'task',
      title: 'Take medicine',
      createdAt: DateTime(2026, 5, 10),
      dueDate: DateTime(2026, 5, 10),
      dueTime: const TimeOfDay(hour: 8, minute: 0),
      category: category,
      recurrenceRule: rule,
    );
  }

  test('generates multiple medicine reminder times in one day', () {
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.custom,
        interval: 1,
        intervalUnit: RecurrenceIntervalUnit.days,
        startDate: DateTime(2026, 5, 10),
        timesOfDay: const <TimeOfDay>[
          TimeOfDay(hour: 8, minute: 0),
          TimeOfDay(hour: 20, minute: 0),
        ],
        isEnabled: true,
      ),
    );

    final occurrences = service.occurrencesForRange(
      task: task,
      from: DateTime(2026, 5, 10),
      to: DateTime(2026, 5, 10, 23, 59),
    );

    expect(occurrences, <DateTime>[
      DateTime(2026, 5, 10, 8),
      DateTime(2026, 5, 10, 20),
    ]);
  });

  test(
    'keeps explicit repeat times on the start day even if due time differs',
    () {
      final task = taskWithRule(
        RecurrenceRule(
          type: RecurrenceType.custom,
          interval: 1,
          intervalUnit: RecurrenceIntervalUnit.days,
          timesOfDay: const <TimeOfDay>[TimeOfDay(hour: 8, minute: 0)],
          startDate: DateTime(2026, 5, 10),
          isEnabled: true,
        ),
      ).copyWith(dueTime: const TimeOfDay(hour: 20, minute: 0));

      final occurrences = const RecurrenceService().occurrencesForRange(
        task: task,
        from: DateTime(2026, 5, 10),
        to: DateTime(2026, 5, 10, 23, 59),
      );

      expect(occurrences, <DateTime>[DateTime(2026, 5, 10, 8)]);
    },
  );

  test('finds next same-day occurrence for recurring task completion', () {
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.custom,
        interval: 1,
        intervalUnit: RecurrenceIntervalUnit.days,
        startDate: DateTime(2026, 5, 10),
        timesOfDay: const <TimeOfDay>[
          TimeOfDay(hour: 8, minute: 0),
          TimeOfDay(hour: 20, minute: 0),
        ],
        isEnabled: true,
      ),
    );

    final next = service.nextOccurrenceAfter(
      task: task,
      after: DateTime(2026, 5, 10, 8),
    );

    expect(next, DateTime(2026, 5, 10, 20));
  });

  test('keeps configured times visible on the task start day', () {
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.custom,
        interval: 1,
        intervalUnit: RecurrenceIntervalUnit.days,
        startDate: DateTime(2026, 5, 10),
        timesOfDay: const <TimeOfDay>[
          TimeOfDay(hour: 8, minute: 0),
          TimeOfDay(hour: 20, minute: 0),
        ],
        isEnabled: true,
      ),
    ).copyWith(dueTime: const TimeOfDay(hour: 20, minute: 0));

    final occurrences = service.occurrencesForRange(
      task: task,
      from: DateTime(2026, 5, 10),
      to: DateTime(2026, 5, 10, 23, 59),
    );

    expect(occurrences, <DateTime>[
      DateTime(2026, 5, 10, 8),
      DateTime(2026, 5, 10, 20),
    ]);
  });

  test('filters custom weekly recurrence by selected weekdays', () {
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.custom,
        interval: 1,
        intervalUnit: RecurrenceIntervalUnit.days,
        selectedWeekdays: const <int>[DateTime.monday, DateTime.thursday],
        startDate: DateTime(2026, 5, 11),
        isEnabled: true,
      ),
    );

    final occurrences = service.occurrencesForRange(
      task: task,
      from: DateTime(2026, 5, 11),
      to: DateTime(2026, 5, 17, 23, 59),
    );

    expect(occurrences.map((date) => date.weekday), <int>[
      DateTime.monday,
      DateTime.thursday,
    ]);
  });

  test('supports custom recurrence every two weeks', () {
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.custom,
        interval: 2,
        intervalUnit: RecurrenceIntervalUnit.weeks,
        startDate: DateTime(2026, 5, 11),
        isEnabled: true,
      ),
    );

    final occurrences = service.occurrencesForRange(
      task: task,
      from: DateTime(2026, 5, 11),
      to: DateTime(2026, 6, 10),
    );

    expect(occurrences, <DateTime>[
      DateTime(2026, 5, 11, 8),
      DateTime(2026, 5, 25, 8),
      DateTime(2026, 6, 8, 8),
    ]);
  });

  test('supports custom recurrence every two months', () {
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.custom,
        interval: 2,
        intervalUnit: RecurrenceIntervalUnit.months,
        startDate: DateTime(2026, 5, 10),
        isEnabled: true,
      ),
    );

    final occurrences = service.occurrencesForRange(
      task: task,
      from: DateTime(2026, 5, 10),
      to: DateTime(2026, 11, 10, 23, 59),
    );

    expect(occurrences, <DateTime>[
      DateTime(2026, 5, 10, 8),
      DateTime(2026, 7, 10, 8),
      DateTime(2026, 9, 10, 8),
      DateTime(2026, 11, 10, 8),
    ]);
  });

  test('legacy fixed times never replace an hourly interval', () {
    final task = taskWithRule(
      const RecurrenceRule(
        type: RecurrenceType.custom,
        intervalUnit: RecurrenceIntervalUnit.hours,
        timesOfDay: [
          TimeOfDay(hour: 8, minute: 0),
          TimeOfDay(hour: 20, minute: 0),
        ],
        isEnabled: true,
      ),
    );
    final list = service.occurrencesForRange(
      task: task,
      from: DateTime(2026, 5, 10, 8),
      to: DateTime(2026, 5, 10, 11),
    );
    expect(list, [
      for (var hour = 8; hour <= 11; hour++) DateTime(2026, 5, 10, hour),
    ]);
    expect(task.recurrenceRule.summary, isNot(contains('08:00')));
    expect(
      service.nextOccurrenceAfter(
        task: task,
        after: DateTime(2026, 5, 10, 8, 59, 59),
      ),
      DateTime(2026, 5, 10, 9),
    );
  });

  test('seeks to an old minute schedule and stops at an inclusive end', () {
    final cutoff = DateTime(2045, 7, 5, 13, 3);
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.custom,
        intervalUnit: RecurrenceIntervalUnit.minutes,
        endDate: cutoff,
        isEnabled: true,
      ),
    );
    expect(
      service.occurrencesForRange(
        task: task,
        from: DateTime(2045, 7, 5, 13, 1, 1),
        to: DateTime(2045, 7, 6),
      ),
      [DateTime(2045, 7, 5, 13, 2), cutoff],
    );
    expect(service.nextOccurrenceAfter(task: task, after: cutoff), isNull);
  });

  test('weekly selections repeat in anchored Monday-based weeks only', () {
    final task = taskWithRule(
      RecurrenceRule(
        type: RecurrenceType.weekly,
        interval: 2,
        selectedWeekdays: const [
          DateTime.friday,
          DateTime.monday,
          DateTime.wednesday,
          DateTime.monday,
        ],
        startDate: DateTime(2026, 5, 13),
        isEnabled: true,
      ),
    );
    expect(
      service.occurrencesForRange(
        task: task,
        from: DateTime(2026, 5, 10),
        to: DateTime(2026, 5, 29, 8),
      ),
      [
        for (final day in [13, 15, 25, 27, 29]) DateTime(2026, 5, day, 8),
      ],
    );
  });

  test(
    'custom month stride enumerates only real selected dates, never clamps a filter',
    () {
      final t = taskWithRule(
        RecurrenceRule(
          type: RecurrenceType.custom,
          interval: 2,
          intervalUnit: RecurrenceIntervalUnit.months,
          selectedMonthDays: const [15, 31, 15],
          isEnabled: true,
          startDate: DateTime(2026, 12, 1),
          timesOfDay: const [
            TimeOfDay(hour: 20, minute: 0),
            TimeOfDay(hour: 8, minute: 0),
          ],
          endDate: DateTime(2027, 6, 15, 20),
        ),
      ).copyWith(dueDate: DateTime(2026, 12, 15));
      final entries = service.occurrencesForRange(
        task: t,
        from: DateTime(2026, 12),
        to: DateTime(2027, 7),
      );
      expect(entries, [
        for (final d in [
          DateTime(2026, 12, 15),
          DateTime(2026, 12, 31),
          DateTime(2027, 2, 15),
          DateTime(2027, 4, 15),
          DateTime(2027, 6, 15),
        ])
          for (final h in [8, 20]) DateTime(d.year, d.month, d.day, h),
      ]);
      final resumed = t.copyWith(dueDate: DateTime(2027, 2, 15));
      expect(
        service.nextOccurrenceAfter(
          task: resumed,
          after: DateTime(2027, 2, 15, 20),
        ),
        DateTime(2027, 4, 15, 8),
      );
    },
  );

  test(
    'custom month stride keeps anchor clamp without explicit monthday filter',
    () {
      final t = taskWithRule(
        const RecurrenceRule(
          type: RecurrenceType.custom,
          interval: 2,
          intervalUnit: RecurrenceIntervalUnit.months,
          isEnabled: true,
        ),
      ).copyWith(dueDate: DateTime(2026, 12, 31));
      expect(
        service.occurrencesForRange(
          task: t,
          from: DateTime(2026, 12),
          to: DateTime(2027, 5),
        ),
        [
          DateTime(2026, 12, 31, 8),
          DateTime(2027, 2, 28, 8),
          DateTime(2027, 4, 30, 8),
        ],
      );
    },
  );

  test(
    'a short month clamps without permanently changing the original day',
    () {
      final task = taskWithRule(
        const RecurrenceRule(type: RecurrenceType.monthly, isEnabled: true),
      ).copyWith(dueDate: DateTime(2027, 1, 31));
      expect(
        service.occurrencesForRange(
          task: task,
          from: DateTime(2027),
          to: DateTime(2027, 5),
        ),
        [
          DateTime(2027, 1, 31, 8),
          DateTime(2027, 2, 28, 8),
          DateTime(2027, 3, 31, 8),
          DateTime(2027, 4, 30, 8),
        ],
      );
    },
  );

  test(
    'leap-day anchor returns after non-leap years; supports sparse intervals',
    () {
      final task = taskWithRule(
        const RecurrenceRule(
          type: RecurrenceType.yearly,
          interval: 2,
          isEnabled: true,
        ),
      ).copyWith(dueDate: DateTime(2024, 2, 29));
      expect(
        service.nextOccurrenceAfter(
          task: task,
          after: DateTime(2024, 2, 29, 8),
        ),
        DateTime(2026, 2, 28, 8),
      );
      expect(
        service.nextOccurrenceAfter(
          task: task,
          after: DateTime(2026, 2, 28, 8),
        ),
        DateTime(2028, 2, 29, 8),
      );
    },
  );

  test(
    'explicit times are unique, sorted and not hidden by a later due time',
    () {
      final task = taskWithRule(
        const RecurrenceRule(
          type: RecurrenceType.daily,
          timesOfDay: [
            TimeOfDay(hour: 10, minute: 0),
            TimeOfDay(hour: 8, minute: 0),
            TimeOfDay(hour: 8, minute: 0),
          ],
          isEnabled: true,
        ),
      ).copyWith(dueTime: const TimeOfDay(hour: 20, minute: 0));
      expect(
        service.occurrencesForRange(
          task: task,
          from: DateTime(2026, 5, 10, 7),
          to: DateTime(2026, 5, 10, 10),
        ),
        [DateTime(2026, 5, 10, 8), DateTime(2026, 5, 10, 10)],
      );
    },
  );

  test(
    'date-based rules retain local wall time across spring/autumn DST boundaries',
    () {
      for (final (month, day) in [(3, 28), (10, 24)]) {
        final task = taskWithRule(
          const RecurrenceRule(type: RecurrenceType.daily, isEnabled: true),
        ).copyWith(dueDate: DateTime(2026, month, day));
        expect(
          service.occurrencesForRange(
            task: task,
            from: DateTime(2026, month, day),
            to: DateTime(2026, month, day + 2, 9),
          ),
          [
            for (var offset = 0; offset <= 2; offset++)
              DateTime(2026, month, day + offset, 8),
          ],
        );
      }
    },
  );

  test(
    'impossible or malformed date filters terminate without inventing a next date',
    () {
      for (final rule in [
        const RecurrenceRule(
          type: RecurrenceType.weekly,
          selectedWeekdays: [8],
          isEnabled: true,
        ),
        const RecurrenceRule(
          type: RecurrenceType.yearly,
          selectedMonthDays: [31],
          isEnabled: true,
        ),
      ]) {
        final task = taskWithRule(rule);
        expect(
          service.nextOccurrenceAfter(task: task, after: task.dueDateTime),
          isNull,
        );
      }
    },
  );
  test(
    'elapsed alerts keep real-time cadence but completing a stored wall time advances',
    () {
      final task =
          taskWithRule(
            const RecurrenceRule(
              type: RecurrenceType.custom,
              intervalUnit: RecurrenceIntervalUnit.hours,
              isEnabled: true,
            ),
          ).copyWith(
            dueDate: DateTime(2026, 10, 25),
            dueTime: const TimeOfDay(hour: 0, minute: 0),
          );
      final from = task.dueDateTime;
      final to = DateTime(2026, 10, 25, 4);
      final ticks = service.occurrencesForRange(task: task, from: from, to: to);
      expect(ticks, [
        for (var i = 0; i <= to.difference(from).inHours; i++)
          from.add(Duration(hours: i)),
      ]);
      final saved = task.copyWith(dueTime: const TimeOfDay(hour: 2, minute: 0));
      expect(
        service.nextOccurrenceAfter(task: saved, after: saved.dueDateTime),
        DateTime(2026, 10, 25, 3),
      );
    },
  );
}

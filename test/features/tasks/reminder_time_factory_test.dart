import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/tasks/domain/services/reminder_time_factory.dart';

void main() {
  test('creates default reminder before task due time', () {
    final reminders = buildReminderTimes(
      dueDateTime: DateTime(2026, 5, 10, 20),
      enabled: true,
      offsetsMinutes: const <int>[30],
      now: DateTime(2026, 5, 10, 10),
    );

    expect(reminders, <DateTime>[DateTime(2026, 5, 10, 19, 30)]);
  });

  test('falls back to due time when preferred reminder is already past', () {
    final reminders = buildReminderTimes(
      dueDateTime: DateTime(2026, 5, 10, 20),
      enabled: true,
      offsetsMinutes: const <int>[60],
      now: DateTime(2026, 5, 10, 19, 30),
    );

    expect(reminders, <DateTime>[DateTime(2026, 5, 10, 20)]);
  });

  test('does not create reminders when notifications are disabled', () {
    final reminders = buildReminderTimes(
      dueDateTime: DateTime(2026, 5, 10, 20),
      enabled: false,
      offsetsMinutes: const <int>[15],
      now: DateTime(2026, 5, 10, 10),
    );

    expect(reminders, isEmpty);
  });

  test('supports reminder offsets larger than one day', () {
    final reminders = buildReminderTimes(
      dueDateTime: DateTime(2026, 5, 10, 20),
      enabled: true,
      offsetsMinutes: const <int>[3 * 24 * 60],
      now: DateTime(2026, 5, 1, 10),
    );

    expect(reminders, <DateTime>[DateTime(2026, 5, 7, 20)]);
  });

  test('creates two independently configured reminder times', () {
    final reminders = buildReminderTimes(
      dueDateTime: DateTime(2026, 5, 10, 20),
      enabled: true,
      offsetsMinutes: const <int>[15, 24 * 60],
      now: DateTime(2026, 5, 1, 10),
    );

    expect(reminders, <DateTime>[
      DateTime(2026, 5, 9, 20),
      DateTime(2026, 5, 10, 19, 45),
    ]);
  });

  test('deduplicates identical reminder offsets', () {
    final reminders = buildReminderTimes(
      dueDateTime: DateTime(2026, 5, 10, 20),
      enabled: true,
      offsetsMinutes: const <int>[15, 15],
      now: DateTime(2026, 5, 1, 10),
    );

    expect(reminders, <DateTime>[DateTime(2026, 5, 10, 19, 45)]);
  });

  test('keeps valid second reminder when the earlier one has passed', () {
    final reminders = buildReminderTimes(
      dueDateTime: DateTime(2026, 5, 10, 20),
      enabled: true,
      offsetsMinutes: const <int>[24 * 60, 15],
      now: DateTime(2026, 5, 10, 19),
    );

    expect(reminders, <DateTime>[
      DateTime(2026, 5, 10, 19, 45),
      DateTime(2026, 5, 10, 20),
    ]);
  });
}

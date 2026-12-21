import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';

enum CompletionCadence {
  day(7, 'Последние 7 дней'),
  week(6, 'Последние 6 недель'),
  month(6, 'Последние 6 месяцев'),
  year(5, 'Последние 5 лет');

  const CompletionCadence(this.periodCount, this.caption);

  final int periodCount;
  final String caption;

  static CompletionCadence? forRule(RecurrenceRule rule) {
    if (!rule.isEnabled) return null;
    return switch (rule.type) {
      RecurrenceType.none => null,
      RecurrenceType.daily => day,
      RecurrenceType.weekly => week,
      RecurrenceType.monthly => month,
      RecurrenceType.yearly => year,
      RecurrenceType.custom => switch (rule.intervalUnit) {
        RecurrenceIntervalUnit.weeks => week,
        RecurrenceIntervalUnit.months => month,
        _ => day,
      },
    };
  }
}

class CompletionPeriod {
  const CompletionPeriod({
    required this.start,
    required this.end,
    required this.count,
  });

  // UTC midnights encode date labels, not actual UTC time.
  final DateTime start;
  final DateTime end;
  final int count;
}

class TaskCompletionTrend {
  TaskCompletionTrend(this.cadence, List<CompletionPeriod> periods)
    : periods = List.unmodifiable(periods);

  final CompletionCadence cadence;
  final List<CompletionPeriod> periods;
  int get total => periods.fold(0, (sum, p) => sum + p.count);

  static Future<TaskCompletionTrend> load({
    required TaskRepository repository,
    required String taskId,
    required CompletionCadence cadence,
    required DateTime now,
  }) async {
    final local = now.toLocal();
    final today = DateTime.utc(local.year, local.month, local.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    DateTime startOf(int distance) => switch (cadence) {
      CompletionCadence.day => today.subtract(Duration(days: distance)),
      CompletionCadence.week => monday.subtract(Duration(days: distance * 7)),
      CompletionCadence.month => DateTime.utc(
        today.year,
        today.month - distance,
      ),
      CompletionCadence.year => DateTime.utc(today.year - distance),
    };

    final first = startOf(cadence.periodCount - 1);
    final counts = await repository.readTaskCompletionCounts(
      taskId,
      fromDay: localDayKey(first),
      toDay: localDayKey(today),
    );
    final periods = <CompletionPeriod>[];
    for (var index = cadence.periodCount - 1; index >= 0; index--) {
      final start = startOf(index);
      // The current period is shown up to today; nothing on a future date
      // (including after a device time-zone change) enters this chart.
      final end = index == 0
          ? today
          : startOf(index - 1).subtract(const Duration(days: 1));
      final fromDay = localDayKey(start);
      final toDay = localDayKey(end);
      final count = counts.entries
          .where((entry) => entry.key >= fromDay && entry.key <= toDay)
          .fold(0, (sum, entry) => sum + entry.value);
      periods.add(CompletionPeriod(start: start, end: end, count: count));
    }
    return TaskCompletionTrend(cadence, periods);
  }
}

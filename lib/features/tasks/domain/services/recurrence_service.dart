import 'dart:math' as math;

import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

class RecurrenceService {
  const RecurrenceService();

  List<DateTime> occurrencesForRange({
    required Task task,
    required DateTime from,
    required DateTime to,
  }) => occurrencesInRange(task: task, from: from, to: to).toList();

  /// Inclusive and chronological. Consumers such as the reminder planner can
  /// stop as soon as they have enough occurrences, even for one-minute rules.
  Iterable<DateTime> occurrencesInRange({
    required Task task,
    required DateTime from,
    required DateTime to,
  }) sync* {
    final due = task.dueDateTime;
    final rule = task.recurrenceRule;
    if (!rule.isEnabled || rule.type == RecurrenceType.none) {
      if (!due.isBefore(from) && !due.isAfter(to)) yield due;
      return;
    }
    final last = rule.endDate;
    final end = last != null && last.isBefore(to) ? last : to;
    if (end.isBefore(from)) return;

    final unit = _unit(rule);
    // Matches the supported interval range in the task editor and protects
    // duration arithmetic when reading malformed or very old backups.
    final interval = rule.interval.clamp(1, 999).toInt();
    final weekdays = rule.selectedWeekdays
        .where((d) => d >= 1 && d <= 7)
        .toSet();
    final monthDays = rule.selectedMonthDays
        .where((d) => d >= 1 && d <= 31)
        .toSet();
    if ((weekdays.isEmpty && rule.selectedWeekdays.isNotEmpty) ||
        (monthDays.isEmpty && rule.selectedMonthDays.isNotEmpty)) {
      return;
    }
    bool matches(DateTime date) =>
        (weekdays.isEmpty || weekdays.contains(date.weekday)) &&
        (monthDays.isEmpty || monthDays.contains(date.day));

    final dueDay = _civil(due);
    final startLabel = rule.startDate ?? due;
    final anchor = DateTime.utc(
      startLabel.year,
      startLabel.month,
      startLabel.day,
    );
    if (unit.isElapsed) {
      // The form used to store its default time even for hourly/minute rules.
      // These rules are an elapsed cadence, never a set of fixed times per day.
      final origin = anchor.isAfter(dueDay)
          ? DateTime(
              anchor.year,
              anchor.month,
              anchor.day,
              due.hour,
              due.minute,
            )
          : due;
      final step = unit == RecurrenceIntervalUnit.hours
          ? Duration(hours: interval)
          : Duration(minutes: interval);
      DateTime atOrAfter(DateTime instant) {
        final diff = instant.difference(origin).inMicroseconds;
        final n = diff <= 0 ? 0 : (diff - 1) ~/ step.inMicroseconds + 1;
        return origin.add(step * n);
      }

      var tick = atOrAfter(from);
      while (!tick.isAfter(end)) {
        if (matches(tick)) {
          yield tick;
          tick = tick.add(step);
        } else {
          // A whole local date is excluded; jump to the aligned tick at or
          // after its end instead of checking each excluded minute.
          tick = atOrAfter(DateTime(tick.year, tick.month, tick.day + 1));
        }
      }
      return;
    }

    // UTC midnights here represent civil date labels only. This avoids
    // treating spring/autumn clock changes as shorter or longer calendar days.
    var firstDay = _civil(from);
    if (firstDay.isBefore(dueDay)) firstDay = dueDay;
    if (firstDay.isBefore(anchor)) firstDay = anchor;
    final slots = rule.timesOfDay.isEmpty ? [task.dueTime] : rule.timesOfDay;
    final minutes = {for (final slot in slots) slot.hour * 60 + slot.minute};
    DateTime? previous;
    for (final day in _days(
      anchor,
      firstDay,
      _civil(end),
      unit,
      rule.type == RecurrenceType.yearly ? interval * 12 : interval,
      weekdays,
      // Preserve older built-in monthly/yearly anchor/filter behavior.
      // Custom monthly schedules explicitly enumerate month days.
      rule.type == RecurrenceType.custom &&
              unit == RecurrenceIntervalUnit.months
          ? monthDays
          : const <int>{},
    )) {
      if (!matches(day)) continue;
      // Construct each local wall time independently. Around a DST gap the
      // platform may normalize two configured slots to the same instant.
      final occurrences = {
        for (final minute in minutes)
          DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60),
      }.toList()..sort();
      for (final occurrence in occurrences) {
        if (!occurrence.isBefore(from) &&
            !occurrence.isAfter(end) &&
            (previous == null || occurrence.isAfter(previous))) {
          yield occurrence;
          previous = occurrence;
        }
      }
    }
  }

  DateTime? nextOccurrenceAfter({required Task task, required DateTime after}) {
    final rule = task.recurrenceRule;
    if (!rule.isEnabled || rule.type == RecurrenceType.none) return null;
    final from = after.add(const Duration(microseconds: 1));
    final unit = _unit(rule);
    final interval = rule.interval.clamp(1, 999).toInt();
    final firstYear = [
      from.year,
      task.dueDate.year,
      if (rule.startDate != null) rule.startDate!.year,
    ].reduce(math.max);
    // Leap years, month lengths and weekdays repeat every 400 years. Strides
    // can stretch that cycle; an impossible filter must not loop forever.
    final frames = switch (unit) {
      RecurrenceIntervalUnit.days => 146097,
      RecurrenceIntervalUnit.weeks => 20871,
      RecurrenceIntervalUnit.months =>
        rule.type == RecurrenceType.yearly ? 400 : 4800,
      _ => 1,
    };
    final years = unit.isElapsed
        ? 400
        : 400 * (interval ~/ interval.gcd(frames));
    final end = DateTime(
      math.min(firstYear + years + 1, 9999),
      12,
      31,
      23,
      59,
      59,
    );
    for (final next in occurrencesInRange(task: task, from: from, to: end)) {
      // Task persistence stores a civil date and an hour/minute, not the offset
      // distinguishing two 02:15s during a backward clock change. Completion
      // must advance to a slot that still lies in the future after saving it.
      if (unit.isElapsed &&
          !DateTime(
            next.year,
            next.month,
            next.day,
            next.hour,
            next.minute,
          ).isAfter(after)) {
        continue;
      }
      return next;
    }
    return null;
  }

  RecurrenceIntervalUnit _unit(RecurrenceRule rule) => switch (rule.type) {
    RecurrenceType.weekly => RecurrenceIntervalUnit.weeks,
    RecurrenceType.monthly ||
    RecurrenceType.yearly => RecurrenceIntervalUnit.months,
    RecurrenceType.custom => rule.intervalUnit,
    _ => RecurrenceIntervalUnit.days,
  };

  DateTime _civil(DateTime instant) {
    final local = instant.toLocal();
    return DateTime.utc(local.year, local.month, local.day);
  }

  Iterable<DateTime> _days(
    DateTime anchor,
    DateTime first,
    DateTime last,
    RecurrenceIntervalUnit unit,
    int stride,
    Set<int> weekdays,
    Set<int> selectedMonthDays,
  ) sync* {
    if (last.isBefore(first)) return;
    if (unit == RecurrenceIntervalUnit.days) {
      final distance = first.difference(anchor).inDays;
      final end = last.difference(anchor).inDays;
      for (
        var n = (distance + stride - 1) ~/ stride * stride;
        n <= end;
        n += stride
      ) {
        yield anchor.add(Duration(days: n));
      }
    } else if (unit == RecurrenceIntervalUnit.weeks) {
      final monday = anchor.subtract(Duration(days: anchor.weekday - 1));
      final span = 7 * stride;
      final start = first.difference(monday).inDays;
      final end = last.difference(monday).inDays;
      final days = weekdays.isEmpty
          ? [anchor.weekday]
          : (weekdays.toList()..sort());
      for (var n = start ~/ span * span; n <= end; n += span) {
        for (final weekday in days) {
          final offset = n + weekday - 1;
          if (offset >= start && offset <= end) {
            yield monday.add(Duration(days: offset));
          }
        }
      }
    } else {
      int monthsTo(DateTime day) =>
          (day.year - anchor.year) * 12 + day.month - anchor.month;
      final end = monthsTo(last);
      final explicitDays = selectedMonthDays.toList()..sort();
      for (var n = monthsTo(first) ~/ stride * stride; n <= end; n += stride) {
        final monthEnd = DateTime.utc(anchor.year, anchor.month + n + 1, 0);
        // An explicitly selected 31st is not an implicit 28th/30th.
        // With no selection, retain the longstanding anchor-day clamp.
        final days = explicitDays.isEmpty
            ? [math.min(anchor.day, monthEnd.day)]
            : explicitDays;
        for (final day in days) {
          if (day > monthEnd.day) continue;
          final date = DateTime.utc(monthEnd.year, monthEnd.month, day);
          if (!date.isBefore(first) && !date.isAfter(last)) yield date;
        }
      }
    }
  }
}

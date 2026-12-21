List<DateTime> buildReminderTimes({
  required DateTime dueDateTime,
  required bool enabled,
  required Iterable<int> offsetsMinutes,
  DateTime? now,
}) {
  if (!enabled) {
    return const <DateTime>[];
  }
  final reference = now ?? DateTime.now();
  final uniqueTimes = <int, DateTime>{};
  for (final rawOffset in offsetsMinutes) {
    final offset = Duration(minutes: rawOffset.clamp(0, 525600).toInt());
    final preferred = dueDateTime.subtract(offset);
    final scheduledAt = !preferred.isBefore(reference)
        ? preferred
        : !dueDateTime.isBefore(reference)
        ? dueDateTime
        : null;
    if (scheduledAt != null) {
      uniqueTimes[scheduledAt.microsecondsSinceEpoch] = scheduledAt;
    }
  }
  final result = uniqueTimes.values.toList()..sort();
  return List<DateTime>.unmodifiable(result);
}

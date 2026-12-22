/// Resume events can repeat within seconds. Never debounce across a local
/// calendar-date boundary: the previous day's incomplete tasks must move to
/// overdue even if the app was resumed immediately before midnight.
bool shouldReloadExternalState(DateTime? lastReload, DateTime now) {
  if (lastReload == null) return true;
  final previous = lastReload.toLocal();
  final current = now.toLocal();
  if (previous.year != current.year ||
      previous.month != current.month ||
      previous.day != current.day) {
    return true;
  }
  final elapsed = now.difference(lastReload);
  return elapsed.isNegative || elapsed >= const Duration(seconds: 2);
}

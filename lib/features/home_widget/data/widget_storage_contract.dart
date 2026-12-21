class WidgetStorageContract {
  const WidgetStorageContract._();

  static const flutterPreferencesName = 'FlutterSharedPreferences';
  static const tasksKey = 'qdone.tasks.v1';
  static const settingsKey = 'qdone.settings.v1';
  static const androidTasksKey = 'flutter.$tasksKey';
  static const androidSettingsKey = 'flutter.$settingsKey';

  static const widgetSnapshotKey = 'qdone_widget_snapshot_v1';

  /// Local calendar day rather than UTC date or elapsed 24-hour duration.
  static String localDay(DateTime instant) =>
      instant.toLocal().toIso8601String().split('T').first;

  /// Encode the persisted local day and minute. A stale completion button
  /// must not toggle a moved task.
  static String dueKey(DateTime instant) =>
      instant.toLocal().toIso8601String().substring(0, 16);

  /// Old RemoteViews may still be visible before the launcher redraws after
  /// midnight or an app upgrade. A stale/legacy tap refreshes but never mutates.
  static Future<void> handleToggle({
    required Uri uri,
    required Future<void> Function(String id) toggle,
    required Future<void> Function(DateTime asOf) refresh,
    DateTime Function()? clock,
  }) async {
    if (uri.scheme != 'qdone' || uri.host != 'toggle') return;
    final id = uri.pathSegments.isNotEmpty
        ? uri.pathSegments.first
        : uri.queryParameters['taskId'];
    if (id == null || id.isEmpty) return;
    final now = clock ?? DateTime.now;
    if (uri.queryParameters['day'] == localDay(now())) {
      await toggle(id);
    }
    await refresh(now());
  }
}

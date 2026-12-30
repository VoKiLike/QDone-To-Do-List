import 'dart:convert';

import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';

class QDoneBackup {
  const QDoneBackup._();

  static const schemaVersion = 4;

  static String encode({
    required List<Task> tasks,
    required UserSettings settings,
    List<TaskOccurrenceCompletion> completions = const [],
  }) {
    return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'app': 'QDone',
      // Do not let an older client silently drop checklists on import/export.
      'schemaVersion': schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': settings.toJson()
        ..remove('startupCompositions')
        ..remove('autoStartVoice'),
      'tasks': tasks.map((task) => task.toJson()).toList(),
      if (completions.isNotEmpty)
        'completions': completions.map((c) => c.toJson()).toList(),
    });
  }

  static QDoneBackupPayload decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return QDoneBackupPayload(
        settings: const UserSettings(),
        tasks: _decodeTasks(decoded),
        includesSettings: false,
      );
    }
    if (decoded is! Map) {
      throw const FormatException('Файл должен содержать JSON-объект QDone.');
    }
    final map = Map<String, dynamic>.from(decoded);
    final version = map['schemaVersion'];
    if (map.containsKey('app') && map['app'] != 'QDone' ||
        version != null && (version is! int || version < 1) ||
        map.containsKey('settings') && map['settings'] is! Map) {
      throw const FormatException(
        'Некорректный заголовок резервной копии QDone.',
      );
    }
    if (version is int && version > schemaVersion) {
      throw FormatException(
        'Версия JSON ${version.toInt()} новее поддерживаемой '
        '$schemaVersion.',
      );
    }
    final tasksRaw = map['tasks'];
    final settingsRaw = map['settings'];
    if (tasksRaw is! List) {
      throw const FormatException('В JSON должен быть раздел tasks.');
    }
    final tasks = _decodeTasks(tasksRaw);
    final history = map['completions'];
    final completions = <TaskOccurrenceCompletion>[];
    if (history != null) {
      if (history is! List) {
        throw const FormatException('Раздел completions должен быть списком.');
      }
      final ids = tasks.map((task) => task.id).toSet();
      final keys = <TaskOccurrenceKey>{};
      for (final item in history) {
        final mark = item is Map
            ? TaskOccurrenceCompletion.fromJson(item)
            : null;
        if (mark == null ||
            !ids.contains(mark.key.taskId) ||
            !keys.add(mark.key)) {
          throw const FormatException('История отметок задачи повреждена.');
        }
        completions.add(mark);
      }
    }
    return QDoneBackupPayload(
      settings: settingsRaw is Map
          ? UserSettings.fromJson(Map<String, dynamic>.from(settingsRaw))
          : const UserSettings(),
      settingKeys: settingsRaw is Map
          ? settingsRaw.keys.whereType<String>().toSet()
          : const {},
      tasks: tasks,
      completions: completions,
      includesSettings: settingsRaw is Map,
    );
  }

  static List<Task> _decodeTasks(List<dynamic> source) {
    final tasks = <Task>[];
    final ids = <String>{};
    final reminderIds = <String>{};
    for (var index = 0; index < source.length; index++) {
      final item = source[index];
      if (item is! Map) {
        throw FormatException('Задача ${index + 1} имеет неверный формат.');
      }
      if (item['id'] is! String ||
          (item['id'] as String).trim().isEmpty ||
          item['title'] is! String ||
          (item['title'] as String).trim().isEmpty) {
        throw FormatException(
          'У задачи ${index + 1} нет идентификатора или названия.',
        );
      }
      final dueTime = item['dueTime'];
      final parts = dueTime is String ? dueTime.split(':') : <String>[];
      bool validPart(int index, int limit) {
        final n = int.tryParse(parts[index]);
        return n != null && n >= 0 && n < limit;
      }

      if ((dueTime != null &&
              (parts.length != 2 || !validPart(0, 24) || !validPart(1, 60))) ||
          ['createdAt', 'dueDate', 'completedAt'].any(
            (k) =>
                item[k] != null &&
                (item[k] is! String ||
                    DateTime.tryParse(item[k] as String) == null),
          )) {
        throw FormatException(
          'Некорректная дата или время задачи ${item['id']}.',
        );
      }
      final task = Task.fromJson(Map<String, dynamic>.from(item));
      if (!ids.add(task.id)) {
        throw FormatException('Повторяющийся id задачи: ${task.id}.');
      }
      final reminders = item['reminders'];
      if (reminders != null &&
          (reminders is! List ||
              reminders.any(
                (r) =>
                    r is! Map ||
                    r['id'] is! String ||
                    (r['id'] as String).isEmpty ||
                    r['taskId'] != task.id ||
                    r['dateTime'] is! String ||
                    DateTime.tryParse(r['dateTime'] as String) == null ||
                    !reminderIds.add(r['id'] as String),
              ))) {
        throw FormatException('Некорректное напоминание в задаче ${task.id}.');
      }
      tasks.add(task);
    }
    return tasks;
  }
}

class QDoneBackupPayload {
  const QDoneBackupPayload({
    required this.settings,
    required this.tasks,
    this.includesSettings = true,
    this.settingKeys = const {},
    this.completions = const [],
  });

  final Set<String> settingKeys;
  // Paths in a backup refer to private files of the exporting install. Never
  // open an imported path. Keep this install's artwork and unknown preferences.
  UserSettings settingsFor(UserSettings current) {
    if (!includesSettings) return current;
    final incoming = settings.toJson();
    final merged = current.toJson();
    for (final k in settingKeys) {
      if (incoming.containsKey(k) &&
          !{
            'startupBackgroundPaths',
            'selectedStartupBackgroundPath',
            'startupUseCustomBackground',
            'startupCompositions',
            'autoStartVoice',
          }.contains(k)) {
        merged[k] = incoming[k];
      }
    }
    return UserSettings.fromJson(merged);
  }

  final UserSettings settings;
  final List<Task> tasks;
  final bool includesSettings;
  final List<TaskOccurrenceCompletion> completions;
}

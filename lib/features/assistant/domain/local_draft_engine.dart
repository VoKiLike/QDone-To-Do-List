/// Data, not a command. An adapter may propose a new task but gets no
/// repository, notification service, file paths or permission to write.
final class TaskSuggestion {
  TaskSuggestion({
    required String title,
    String notes = '',
    DateTime? localDue,
    Iterable<String> checklist = const [],
  }) : title = title.trim(),
       notes = notes.trim(),
       localDue = localDue?.toLocal(),
       checklist = List.unmodifiable(checklist.map((line) => line.trim())) {
    if (this.title.isEmpty || this.title.length > 200) {
      throw const FormatException(
        'Название должно содержать от 1 до 200 символов.',
      );
    }
    if (this.notes.length > maxInputLength ||
        this.checklist.length > 24 ||
        this.checklist.any((line) => line.isEmpty || line.length > 200)) {
      throw const FormatException(
        'До 24 подзадач, не более 200 символов в каждой.',
      );
    }
  }

  static const int maxInputLength = 2000;
  final String title;
  final String notes;
  final DateTime? localDue;
  final List<String> checklist;
}

/// Implement only with an installed, offline runtime. No default networking,
/// background service, transcript persistence or automatic model download.
/// Relative dates must be resolved from the explicit local reference.
abstract interface class OnDeviceDraftModel {
  String get displayName;
  Future<TaskSuggestion> suggest(String note, {required DateTime localNow});
}

/// Working manual fallback; it intentionally does NOT guess natural language.
final class TemplateDraftEngine {
  const TemplateDraftEngine();

  static final _slot = RegExp(
    r'^(сегодня|завтра)\s+(?:в\s+)?(\d{1,2}):(\d{2})\s+[—–-]\s*(.*)$',
    caseSensitive: false,
  );
  static final _bullet = RegExp(r'^[-•]\s+(.*)$');

  TaskSuggestion prepare(String note, {required DateTime localNow}) {
    if (note.length > TaskSuggestion.maxInputLength) {
      throw const FormatException('Сократите запись до 2000 символов.');
    }
    final lines = note.trim().split(RegExp(r'\r?\n'));
    var title = lines.first.trim();
    DateTime? due;
    final slot = _slot.firstMatch(title);
    if (slot != null) {
      final hour = int.parse(slot[2]!);
      final minute = int.parse(slot[3]!);
      if (hour > 23 || minute > 59) {
        throw const FormatException(
          'Проверьте время в первой строке: от 00:00 до 23:59.',
        );
      }
      final now = localNow.toLocal();
      final offset = slot[1]!.toLowerCase() == 'завтра' ? 1 : 0;
      final targetDay = DateTime(now.year, now.month, now.day + offset);
      due = DateTime(
        targetDay.year,
        targetDay.month,
        targetDay.day,
        hour,
        minute,
      );
      if (due.hour != hour ||
          due.minute != minute ||
          due.day != targetDay.day) {
        throw const FormatException(
          'Такого местного времени в этот день нет. Выберите другое.',
        );
      }
      title = slot[4]!.trim();
    }
    final checklist = <String>[];
    final notes = <String>[];
    for (final raw in lines.skip(1)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line == '-' || line == '•') {
        throw const FormatException('После маркера подзадачи нужен текст.');
      }
      final bullet = _bullet.firstMatch(line);
      if (bullet != null) {
        checklist.add(bullet[1]!);
      } else {
        notes.add(line);
      }
    }
    return TaskSuggestion(
      title: title,
      notes: notes.join('\n'),
      localDue: due,
      checklist: checklist,
    );
  }
}

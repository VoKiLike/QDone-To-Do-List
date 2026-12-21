/// An ordered checklist item owned by a task, never an independently scheduled
/// task. IDs survive renames and do not depend on the position or title.
class TaskSubtask {
  const TaskSubtask({
    required this.id,
    required this.title,
    this.done = false,
    this.completedAt,
  });

  final String id;
  final String title;
  final bool done;
  final DateTime? completedAt;

  TaskSubtask copyWith({String? title, bool? done}) => TaskSubtask(
    id: id,
    title: title ?? this.title,
    done: done ?? this.done,
    completedAt: done == null || done == this.done
        ? completedAt
        : (done ? DateTime.now() : null),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'done': done,
    'isCompleted': done,
    'completedAt': completedAt?.toIso8601String(),
  };

  static List<TaskSubtask> decodeList(Object? value) {
    if (value == null) return const [];
    if (value is! List) {
      throw const FormatException('Подзадачи должны быть списком.');
    }
    final seen = <String>{};
    final result = <TaskSubtask>[];
    for (final item in value) {
      if (item is! Map ||
          item['id'] is! String ||
          item['title'] is! String ||
          (item['done'] ?? item['isCompleted']) is! bool) {
        throw const FormatException('Некорректная запись подзадачи.');
      }
      final id = item['id'] as String;
      final title = item['title'] as String;
      if (id.trim().isEmpty || title.trim().isEmpty || !seen.add(id)) {
        throw const FormatException(
          'У подзадач должны быть названия и уникальные ID.',
        );
      }
      final stamp = item['completedAt'];
      final when = stamp is String ? DateTime.tryParse(stamp) : null;
      if ((stamp != null && when == null) ||
          (item.containsKey('done') &&
              item.containsKey('isCompleted') &&
              item['done'] != item['isCompleted'])) {
        throw const FormatException('Противоречивые данные подзадачи.');
      }
      result.add(
        TaskSubtask(
          id: id,
          title: title,
          done: (item['done'] ?? item['isCompleted']) as bool,
          completedAt: when,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  /// Apply only the user's edits relative to the draft they first opened.
  /// A later check, rename, addition or deletion from a different view is not
  /// lost merely because a different field was saved in a stale editor.
  static List<TaskSubtask> mergeDraft(
    List<TaskSubtask> original,
    List<TaskSubtask> draft,
    List<TaskSubtask> latest,
  ) {
    final old = {for (final item in original) item.id: item};
    final local = {for (final item in draft) item.id: item};
    final currentIds = {for (final item in latest) item.id};
    final merged = <TaskSubtask>[];
    for (final current in latest) {
      final before = old[current.id];
      final edited = local[current.id];
      if (before == null) {
        merged.add(current);
      } else if (edited != null) {
        merged.add(
          current.copyWith(
            title: before.title == edited.title ? current.title : edited.title,
            done: before.done == edited.done ? current.done : edited.done,
          ),
        );
      }
      // A local removal applies to this specific original ID, never its title.
    }
    for (final item in draft) {
      if (!old.containsKey(item.id) && !currentIds.contains(item.id)) {
        merged.add(item);
      }
    }
    return List.unmodifiable(merged);
  }
}

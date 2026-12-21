import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';

enum TaskSectionKind { overdue, current, future, completed }

class TaskPageCursor {
  const TaskPageCursor({required this.sortAt, required this.id});

  final DateTime sortAt;
  final String id;
}

class TaskPage {
  const TaskPage({required this.tasks, this.nextCursor});

  final List<Task> tasks;
  final TaskPageCursor? nextCursor;
}

class TaskCounts {
  const TaskCounts({
    this.overdue = 0,
    this.current = 0,
    this.future = 0,
    this.completed = 0,
  });

  final int overdue;
  final int current;
  final int future;
  final int completed;

  int forSection(TaskSectionKind section) => switch (section) {
    TaskSectionKind.overdue => overdue,
    TaskSectionKind.current => current,
    TaskSectionKind.future => future,
    TaskSectionKind.completed => completed,
  };

  int get total => overdue + current + future + completed;
}

class TaskDailySummary {
  const TaskDailySummary({
    this.completed = 0,
    this.remaining = 0,
    this.overdue = 0,
    this.nextTask,
    this.extraCompleted = 0,
    this.dayKey,
  });

  final int completed;
  final int remaining;
  final int overdue;
  final Task? nextTask;
  final int extraCompleted;
  final int? dayKey;

  int get planned => completed + remaining;
  bool get planClosed => planned > 0 && remaining == 0;
  double get planFraction => planned == 0 ? 0 : completed / planned;
  double get extraFraction =>
      planned == 0 ? 0 : (extraCompleted / planned).clamp(0, 1);
  int? get planPercent => planned == 0
      ? null
      : planClosed
      ? 100
      : (planFraction * 100).round().clamp(0, 99);
  int? get totalPercent => planClosed && extraCompleted != 0
      ? ((completed + extraCompleted) * 100 / planned).round()
      : null;
}

abstract interface class TaskRepository {
  static const int defaultPageSize = 50;

  Future<void> initialize();
  Future<TaskPage> readSectionPage(
    TaskSectionKind section, {
    TaskPageCursor? cursor,
    int limit = defaultPageSize,
  });
  Future<TaskCounts> readCounts();
  Future<TaskDailySummary> readDailySummary();
  Future<List<Task>> readForDay(DateTime day);
  Future<List<Task>> readForRange(DateTime from, DateTime to);
  Future<List<Task>> readNotificationCandidates(DateTime from, DateTime to);
  Future<List<Task>> readCompletedPage({int limit = 50, int offset = 0});
  Future<Task?> getById(String taskId);
  Future<List<Task>> readAll();
  Future<void> saveAll(List<Task> tasks);
  Future<List<TaskOccurrenceCompletion>> readCompletionHistory();

  /// Counts confirmed records for one task, grouped by the local day when the
  /// user marked each occurrence complete. Both day keys are inclusive.
  Future<Map<int, int>> readTaskCompletionCounts(
    String taskId, {
    required int fromDay,
    required int toDay,
  });
  Future<void> restoreBackup(
    List<Task> tasks,
    List<TaskOccurrenceCompletion> completions,
  );
  Future<T> completionTransaction<T>(Future<T> Function() body);
  Future<TaskOccurrenceCompletion?> completionFor(TaskOccurrenceKey key);
  Future<void> putCompletion(TaskOccurrenceCompletion completion);
  Future<void> removeCompletion(TaskOccurrenceKey key);
  Future<void> removeTerminalCompletion(String taskId, String eventId);
  Future<Task?> setSubtaskDone(String taskId, String subtaskId, bool done);
  Future<void> upsert(Task task);
  Future<void> delete(String taskId);
  Future<void> clearCompleted();
  Future<void> reloadExternal();
}

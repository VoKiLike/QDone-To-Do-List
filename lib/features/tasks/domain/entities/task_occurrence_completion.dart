import 'package:qdone/features/tasks/domain/entities/task.dart';

/// QDone stores a local calendar date and minute, not a zone offset, for slots.
/// The autumn clock overlap therefore has one identity per displayed slot.
typedef TaskOccurrenceKey = ({String taskId, int day, int minute});

int localDayKey(DateTime local) =>
    local.year * 10000 + local.month * 100 + local.day;

TaskOccurrenceKey occurrenceKey(Task task) => (
  taskId: task.id,
  day: localDayKey(task.dueDate),
  minute: task.dueTime.hour * 60 + task.dueTime.minute,
);

DateTime keyDate(int day, [int minute = 0]) => DateTime(
  day ~/ 10000,
  day % 10000 ~/ 100,
  day % 100,
  minute ~/ 60,
  minute % 60,
);

class TaskOccurrenceCompletion {
  const TaskOccurrenceCompletion({
    required this.id,
    required this.key,
    required this.completedAt,
    required this.completedDay,
  });

  final String id;
  final TaskOccurrenceKey key;
  final DateTime completedAt;
  final int completedDay;

  Map<String, Object> toJson() => {
    'id': id,
    'taskId': key.taskId,
    'scheduledDay': key.day,
    'scheduledMinute': key.minute,
    'completedAt': completedAt.toUtc().toIso8601String(),
    'completedDay': completedDay,
  };

  static TaskOccurrenceCompletion? fromJson(Map<Object?, Object?> json) {
    final id = json['id'];
    final taskId = json['taskId'];
    final day = json['scheduledDay'];
    final minute = json['scheduledMinute'];
    final dayDone = json['completedDay'];
    final stamp = json['completedAt'];
    if (id is! String ||
        id.isEmpty ||
        taskId is! String ||
        taskId.isEmpty ||
        day is! int ||
        !_validDay(day) ||
        minute is! int ||
        minute < 0 ||
        minute >= 1440 ||
        dayDone is! int ||
        !_validDay(dayDone) ||
        stamp is! String) {
      return null;
    }
    final when = DateTime.tryParse(stamp);
    if (when == null) return null;
    return TaskOccurrenceCompletion(
      id: id,
      key: (taskId: taskId, day: day, minute: minute),
      completedAt: when,
      completedDay: dayDone,
    );
  }

  static bool _validDay(int day) =>
      day >= 10101 && day <= 99991231 && localDayKey(keyDate(day)) == day;
}

/// An in-app undo must match the persisted action and the pointer it advanced.
class TaskCompletionReceipt {
  const TaskCompletionReceipt({
    required this.completed,
    required this.before,
    required this.after,
    required this.movedPointer,
  });
  final TaskOccurrenceCompletion completed;
  final Task before;
  final Task after;
  final bool movedPointer;
}

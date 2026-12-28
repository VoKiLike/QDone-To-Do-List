import 'dart:convert';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_draft_validation.dart';

/// App-owned reviewed single-row action, never model output. Full snapshot
/// serves as a revision token without changing the persistent database schema.
enum TaskReviewedOperation { reschedule, snooze, complete, archive, restore }

final class TaskReviewedAction {
  TaskReviewedAction({required this.operation, required this.task, this.due})
    : _revision = jsonEncode(task.toJson());
  final TaskReviewedOperation operation;
  final Task task;
  final DateTime? due;
  final String _revision;

  bool matches(Task latest) =>
      latest.id == task.id &&
      !latest.isCompletedOccurrenceProjection &&
      jsonEncode(latest.toJson()) == _revision;

  String? validationError(DateTime now, {Task? latest}) {
    final current = latest ?? task;
    if (current.isCompletedOccurrenceProjection || current.id != task.id) {
      return 'Выберите текущую задачу, а не исторический повтор.';
    }
    final archived =
        current.isArchived || current.status == TaskStatus.archived;
    final active = !archived && !current.isCompleted;
    switch (operation) {
      case TaskReviewedOperation.archive:
        if (archived) return 'Задача уже в архиве.';
        break;
      case TaskReviewedOperation.restore:
        if (!archived && !current.isCompleted) return 'Задача уже активна.';
        break;
      case TaskReviewedOperation.complete:
        if (!active) return 'Задача уже завершена или в архиве.';
        break;
      case TaskReviewedOperation.reschedule:
      case TaskReviewedOperation.snooze:
        if (!active) return 'Сначала восстановите задачу.';
        final destination = due;
        if (destination == null || !destination.isAfter(now.toLocal())) {
          return 'Укажите точные дату и время в будущем.';
        }
        if (destination.isUtc ||
            destination.second != 0 ||
            destination.millisecond != 0 ||
            destination.microsecond != 0) {
          return 'Укажите локальное время с точностью до минуты.';
        }
        if (destination == current.dueDateTime &&
            operation == TaskReviewedOperation.reschedule) {
          return 'Срок задачи не изменится.';
        }
        final rule = current.recurrenceRule;
        if (rule.isEnabled && rule.type != RecurrenceType.none) {
          final sameDay =
              destination.year == current.dueDate.year &&
              destination.month == current.dueDate.month &&
              destination.day == current.dueDate.day;
          final moved = sameDay
              ? rule
              : rule.copyWith(
                  startDate: DateTime(
                    destination.year,
                    destination.month,
                    destination.day,
                  ),
                );
          if (recurrenceDraftError(moved, destination) != null) {
            return 'Новый срок противоречит повтору. Измените расписание в форме задачи.';
          }
        }
        break;
    }
    if (operation != TaskReviewedOperation.reschedule &&
        operation != TaskReviewedOperation.snooze &&
        due != null) {
      return 'Некорректный срок операции.';
    }
    return null;
  }
}

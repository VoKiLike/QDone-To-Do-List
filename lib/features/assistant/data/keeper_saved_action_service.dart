import 'package:qdone/features/assistant/domain/keeper_saved_action.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_reviewed_action.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';

final class KeeperSavedCandidate {
  const KeeperSavedCandidate({required this.task, this.review, this.error});
  final Task task;
  final TaskReviewedAction? review;
  final String? error;
}

final class KeeperSavedResponse {
  KeeperSavedResponse({
    required this.text,
    Iterable<KeeperSavedCandidate> candidates = const [],
    this.requiresSelection = false,
  }) : candidates = List.unmodifiable(candidates);
  final String text;
  final List<KeeperSavedCandidate> candidates;
  final bool requiresSelection;
}

/// App-owned read-only search. No neural or write entry point.
final class KeeperSavedActionService {
  KeeperSavedActionService({required Future<List<Task>> Function() readAll})
    : _readAll = readAll;
  factory KeeperSavedActionService.fromRepository(TaskRepository repository) =>
      KeeperSavedActionService(readAll: repository.readAll);
  final Future<List<Task>> Function() _readAll;
  static const _limit = 8;

  Future<KeeperSavedResponse?> prepare(
    String input, {
    required DateTime localNow,
    bool hasOpenDraft = false,
  }) async {
    final match = KeeperSavedRequest.parse(
      input,
      localNow: localNow,
      hasOpenDraft: hasOpenDraft,
    );
    if (match == null) return null;
    if (match.problem case final message?) {
      return KeeperSavedResponse(text: message);
    }
    final request = match.request!;
    try {
      final rows =
          (await _readAll()).where((t) {
            if (t.isCompletedOccurrenceProjection) return false;
            final day = request.sourceDate, time = request.sourceTime;
            return (day == null ||
                    (t.dueDate.year == day.year &&
                        t.dueDate.month == day.month &&
                        t.dueDate.day == day.day)) &&
                (time == null || t.dueTime == time);
          }).toList()..sort((a, b) {
            final date = a.dueDateTime.compareTo(b.dueDateTime);
            return date == 0 ? a.id.compareTo(b.id) : date;
          });
      String name(Task task) => KeeperSavedRequest.normalized(task.title);
      final target = KeeperSavedRequest.normalized(request.target);
      var matches = rows
          .where(
            (t) => request.byId ? t.id == request.target : name(t) == target,
          )
          .toList();
      var partial = false;
      if (matches.isEmpty && !request.byId && target.length >= 3) {
        matches = rows.where((t) => name(t).contains(target)).toList();
        partial = matches.isNotEmpty;
      }
      if (matches.isEmpty) {
        return KeeperSavedResponse(
          text:
              'Сохранённая задача не найдена. Укажите точное название, дату или ID.',
        );
      }
      if (matches.length > _limit) {
        return KeeperSavedResponse(
          text:
              'Найдено задач: ${matches.length}. Уточните полное название, дату или ID.',
        );
      }
      if (request.operation == null) {
        return KeeperSavedResponse(
          text: [
            'Найдено задач: ${matches.length}. Ничего не изменено.',
            for (final t in matches)
              '• ${safeTitle(t)} — ${formatDue(t.dueDateTime)}, ${t.statusAt(localNow).label}',
            'Для изменения укажите действие и название задачи.',
          ].join('\n'),
        );
      }
      final candidates = [
        for (final task in matches) _candidate(task, request, localNow),
      ];
      return KeeperSavedResponse(
        text: partial || candidates.length > 1
            ? 'Уточните, какую сохранённую задачу изменить. После выбора проверьте действие и подтвердите отдельно.'
            : candidates.single.error ??
                  'Проверьте выбранное действие. Задача ещё не изменена.',
        candidates: candidates,
        requiresSelection: partial || candidates.length > 1,
      );
    } catch (_) {
      throw const FormatException(
        'Не удалось прочитать сохранённые задачи. Ничего не изменено.',
      );
    }
  }

  static KeeperSavedCandidate _candidate(
    Task task,
    KeeperSavedRequest req,
    DateTime now,
  ) {
    final action = TaskReviewedAction(
      operation: req.operation!,
      task: task,
      due: req.destination(task, now),
    );
    final error = action.validationError(now);
    return KeeperSavedCandidate(
      task: task,
      review: error == null ? action : null,
      error: error,
    );
  }

  static String safeTitle(Task task) {
    final s = task.title
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\u2028\u2029]'), ' ')
        .trim();
    return s.runes.length > 120
        ? '${String.fromCharCodes(s.runes.take(119))}…'
        : s;
  }

  static String formatDue(DateTime due) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(due.day)}.${two(due.month)}.${due.year} · ${two(due.hour)}:${two(due.minute)}';
  }
}

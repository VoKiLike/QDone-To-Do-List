import 'package:qdone/features/assistant/domain/keeper_calendar.dart';
import 'package:qdone/features/assistant/domain/keeper_task_query.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/domain/services/task_calendar_service.dart';

/// QDone's read-only tool boundary. It retains only read functions, never a
/// mutable repository or a model handle. A recognized request produces text,
/// not a task draft, action, or database write. No task content is fed to ONNX.
final class KeeperTaskQueryService {
  KeeperTaskQueryService({
    required Future<List<Task>> Function(DateTime, DateTime) readForRange,
    required Future<List<Task>> Function() readAll,
    TaskCalendarService calendar = const TaskCalendarService(),
  }) : _readForRange = readForRange,
       _readAll = readAll,
       _calendar = calendar;

  factory KeeperTaskQueryService.fromRepository(TaskRepository repository) =>
      KeeperTaskQueryService(
        readForRange: repository.readForRange,
        readAll: repository.readAll,
      );

  final Future<List<Task>> Function(DateTime, DateTime) _readForRange;
  final Future<List<Task>> Function() _readAll;
  final TaskCalendarService _calendar;

  static const _displayLimit = 15;
  static const _calendarCountLimit = 5000;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _tomorrow(DateTime d) => DateTime(d.year, d.month, d.day + 1);
  static DateTime _end(DateTime d) =>
      _tomorrow(d).subtract(const Duration(microseconds: 1));
  static int _compare(Task a, Task b) {
    final order = a.dueDateTime.compareTo(b.dueDateTime);
    return order == 0 ? a.id.compareTo(b.id) : order;
  }

  /// Returns null for a non-query. Actual read failures become an explicit
  /// format error; never claim an empty plan or fall back into draft creation.
  Future<LocalReply?> reply(String input, {required DateTime localNow}) async {
    final match = KeeperTaskQuery.parse(input, localNow: localNow);
    if (match == null) return null;
    if (match.clarification case final String message) {
      return LocalReply(text: message);
    }
    final query = match.query!;
    final now = localNow.toLocal();
    try {
      if (query.kind == KeeperTaskQueryKind.overdue) {
        final tasks = [
          ...await _readAll(),
        ].where((t) => t.isOverdueAt(now)).toList()..sort(_compare);
        return LocalReply(
          text: _overdueText(tasks, countOnly: query.countOnly),
        );
      }
      return LocalReply(text: await _scheduleText(query, now));
    } catch (_) {
      throw const FormatException(
        'Не удалось прочитать задачи. Повторите запрос.',
      );
    }
  }

  Future<String> _scheduleText(KeeperTaskQuery query, DateTime now) async {
    final from = query.from!, to = query.to!;
    // One transaction-backed range read includes historical completion
    // projections. Expand each civil day with the same service as Calendar.
    final candidates = await _readForRange(from, _end(to));
    final visible = <Task>[];
    int count = 0, completed = 0, collisions = 0, scanned = 0;
    bool truncated = false;
    for (var day = from; !day.isAfter(to); day = _tomorrow(day)) {
      final tasks = _calendar.tasksForDay(candidates, day, now: now)
        ..sort(_compare);
      // The service deduplicates by task/day/minute; exclude completed slots
      // from simultaneous pending-task groups and use distinct parent IDs.
      final atMinute = <int, Set<String>>{};
      for (final task in tasks) {
        scanned++;
        if (query.pendingOnly && task.isCompleted) continue;
        if (count < _displayLimit) visible.add(task);
        count++;
        if (task.isCompleted) {
          completed++;
        } else {
          final minute = occurrenceKey(task).minute;
          (atMinute[minute] ??= <String>{}).add(task.id);
        }
      }
      collisions += atMinute.values.where((ids) => ids.length > 1).length;
      // We have completed today's calendar expansion. Stop before another
      // day when the range is unusually dense. Counts describe only the
      // scanned subset and are presented explicitly as lower bounds.
      if (scanned >= _calendarCountLimit && day.isBefore(to)) {
        truncated = true;
        break;
      }
    }
    final subject = query.pendingOnly ? 'Невыполненные задачи' : 'Задачи';
    final title = from == to
        ? '$subject на ${_labelDay(from)}'
        : '$subject с ${_labelDay(from)} по ${_labelDay(to)}';
    if (count == 0 && !truncated) {
      return '$title\n${query.pendingOnly ? 'Невыполненных задач нет.' : 'Запланированных задач нет.'}';
    }
    final lines = <String>[
      title,
      if (truncated)
        'Найдено не менее $count ${_taskWord(count)}. Период очень насыщенный; уточните даты для полного подсчёта.'
      else if (query.pendingOnly)
        'Осталось: $count.'
      else
        'Всего: $count. Выполнено: $completed. Осталось: ${count - completed}.',
    ];
    if (!query.countOnly) {
      lines.addAll(visible.map((t) => _taskLine(t, includeDate: from != to)));
      if (count > visible.length) {
        lines.add(
          truncated
              ? 'Показаны первые ${visible.length}.'
              : 'Показаны первые ${visible.length} из $count; уточните период для остальных.',
        );
      }
    }
    if (collisions > 0) {
      lines.add(
        'Совпадений точного времени невыполненных задач: ${truncated ? 'не менее ' : ''}$collisions. Длительность задач не учитывается.',
      );
    }
    return lines.join('\n');
  }

  String _overdueText(List<Task> tasks, {required bool countOnly}) {
    if (tasks.isEmpty) return 'Просроченных задач нет.';
    final lines = <String>[
      'Просрочено: ${tasks.length}. Срок задачи истекает после местной полуночи.',
    ];
    if (!countOnly) {
      lines.addAll(
        tasks.take(_displayLimit).map((t) => _taskLine(t, includeDate: true)),
      );
      if (tasks.length > _displayLimit) {
        lines.add('Показаны первые $_displayLimit из ${tasks.length}.');
      }
    }
    return lines.join('\n');
  }

  /// Returns exact same displayed local-minute slots only. A task's duration
  /// is not in the schema. Archived/done occurrences are not conflicts. Use
  /// the Calendar projection (including completion history and recurrence).
  Future<List<Task>> coincidentTasks(
    DateTime due, {
    required DateTime localNow,
  }) async {
    final wall = due.toLocal();
    final day = _day(wall);
    final candidates = await _readForRange(day, _end(day));
    final tasks = _calendar.tasksForDay(
      candidates,
      day,
      now: localNow.toLocal(),
    );
    final ids = <String>{};
    final result =
        tasks
            .where(
              (t) =>
                  !t.isCompleted &&
                  !t.isArchived &&
                  t.dueTime.hour == wall.hour &&
                  t.dueTime.minute == wall.minute &&
                  ids.add(t.id),
            )
            .toList()
          ..sort(_compare);
    return List.unmodifiable(result);
  }

  static String _labelDay(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year.toString().padLeft(4, '0')}';
  static String _taskLine(Task task, {required bool includeDate}) {
    // A task title is plain data; control characters and newlines cannot turn
    // a title into extra assistant instructions or fake schedule lines.
    final title = task.title
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\u2028\u2029]'), ' ')
        .trim();
    final compact = title.runes.length > 120
        ? '${String.fromCharCodes(title.runes.take(119))}…'
        : title;
    final day = includeDate ? '${_labelDay(task.dueDate)} ' : '';
    final state = task.isCompleted ? '✓ ' : '';
    return '• $day${KeeperCalendar.clockKey(task.dueTime)} — $state$compact';
  }

  static String _taskWord(int n) {
    if (n % 100 >= 11 && n % 100 <= 14) return 'задач';
    return switch (n % 10) {
      1 => 'задача',
      2 || 3 || 4 => 'задачи',
      _ => 'задач',
    };
  }
}

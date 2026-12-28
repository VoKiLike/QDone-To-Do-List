import 'package:flutter/material.dart' show TimeOfDay;
import 'package:qdone/features/assistant/domain/keeper_calendar.dart';
import 'package:qdone/features/assistant/domain/keeper_russian_temporal.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_reviewed_action.dart';

/// One local saved-task command, separate from P1/P2 creation. No model or I/O.
final class KeeperSavedRequest {
  const KeeperSavedRequest({
    required this.operation,
    required this.target,
    this.byId = false,
    this.sourceDate,
    this.sourceTime,
    this.newDate,
    this.newTime,
    this.snooze,
  });
  final TaskReviewedOperation? operation; // Null is read-only lookup.
  final String target;
  final bool byId;
  final DateTime? sourceDate;
  final TimeOfDay? sourceTime;
  final DateTime? newDate;
  final TimeOfDay? newTime;
  final Duration? snooze;

  DateTime? destination(Task task, DateTime localNow) {
    if (operation == TaskReviewedOperation.snooze) {
      final next = localNow.toLocal().add(snooze!);
      return DateTime(next.year, next.month, next.day, next.hour, next.minute);
    }
    if (operation != TaskReviewedOperation.reschedule) return null;
    final d = newDate ?? task.dueDate;
    final t = newTime ?? task.dueTime;
    final result = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (result.year != d.year ||
        result.month != d.month ||
        result.day != d.day ||
        result.hour != t.hour ||
        result.minute != t.minute) {
      return null;
    }
    return result;
  }

  static String normalized(String text) => text
      .toLowerCase()
      .replaceAll('ё', 'е')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');

  static final _head = RegExp(
    r'^(найди|покажи|отыщи|перенеси|перепланируй|измени срок|сдвинь|'
    r'отложи|отсрочь|выполни|заверши|закрой|отметь выполненной|'
    r'отметь как выполненную|отметь|архивируй|убери в архив|'
    r'отправь в архив|перемести в архив|восстанови|верни из архива|'
    r'верни в план|разархивируй)(?:\s+|$)',
  );
  static final _noun = RegExp(
    r'^(?:(?:мою|эту|уже) )?(?:(сохраненную|существующую|созданную|архивную|выполненную) )?задачу(?:\s*[:：]\s*|\s+|$)',
  );
  static final _unsafe = RegExp(
    r'(?<![а-яa-z0-9])(?:не|нет|или|либо|все|несколько|удали|сотри|очисти)(?![а-яa-z0-9])',
  );
  static final _actionWord = RegExp(
    r'(?<![а-яa-z0-9])(?:перенеси|отложи|архивируй|восстанови|заверши|выполни)(?![а-яa-z0-9])',
  );
  static final _clock = RegExp(r'^(?:в |во |на )?((?:[0-2]?\d):\d{2})$');
  static const _help =
      'Укажите одну сохранённую задачу по точному названию, например: '
      '«Перенеси задачу „Звонок“ на завтра в 15:00». Для удаления откройте саму задачу.';

  /// Null is the ordinary draft flow. Recognized unsafe input yields local
  /// clarification. Open drafts keep their implicit correction context.
  static KeeperSavedMatch? parse(
    String input, {
    required DateTime localNow,
    bool hasOpenDraft = false,
  }) {
    final now = localNow.toLocal();
    final s = normalized(input).replaceFirst(RegExp(r'^пожалуйста,?\s+'), '');
    if (RegExp(
      r'^(?:не\s+)?(?:удали|удалить|сотри|очисти)(?:\s|$)',
    ).hasMatch(s)) {
      if (hasOpenDraft &&
          RegExp(r'^(?:не )?(?:удали|удалить) подзадачу(?:\s|$)').hasMatch(s)) {
        return null;
      }
      return const KeeperSavedMatch(
        problem:
            'Удаление через Кипера недоступно. Откройте нужную задачу в плане.',
      );
    }
    if (s.startsWith('не ')) {
      if (_head.hasMatch(s.substring(3)) &&
          (!hasOpenDraft || _explicitSaved(s))) {
        return const KeeperSavedMatch(
          problem: 'Изменение не выполнено: команда содержит отрицание.',
        );
      }
      return null;
    }
    final h = _head.firstMatch(s);
    if (h == null) return null;
    final verb = h[1]!;
    final operation = switch (verb) {
      'найди' || 'покажи' || 'отыщи' => null,
      'перенеси' ||
      'перепланируй' ||
      'измени срок' ||
      'сдвинь' => TaskReviewedOperation.reschedule,
      'отложи' || 'отсрочь' => TaskReviewedOperation.snooze,
      'выполни' ||
      'заверши' ||
      'закрой' ||
      'отметь выполненной' ||
      'отметь как выполненную' ||
      'отметь' => TaskReviewedOperation.complete,
      'архивируй' ||
      'убери в архив' ||
      'отправь в архив' ||
      'перемести в архив' => TaskReviewedOperation.archive,
      _ => TaskReviewedOperation.restore,
    };
    var rest = s
        .substring(h.end)
        .trim()
        .replaceFirst(RegExp(r',? пожалуйста$'), '')
        .trim();
    final noun = _noun.firstMatch(rest);
    final saved = _explicitSaved(rest);
    if (verb == 'покажи' && noun == null && !saved) return null;
    if (hasOpenDraft && operation != null && !saved) return null;
    if (noun != null) rest = rest.substring(noun.end).trim();
    if (s.length > 500 ||
        input.contains('\n') ||
        input.contains('\r') ||
        s.endsWith('?')) {
      return const KeeperSavedMatch(problem: _help);
    }
    String? target;
    var tail = '';
    bool byId = false;
    bool completionMarker = false;
    final quoted = RegExp(
      r'^(?:«([^»]+)»|"([^"]+)"|„([^“]+)“|“([^”]+)”)',
    ).firstMatch(rest);
    if (quoted != null) {
      target = quoted[1] ?? quoted[2] ?? quoted[3] ?? quoted[4];
      tail = rest.substring(quoted.end).trim();
    } else {
      final id = RegExp(
        r'^id\s*[:=]\s*([\w.:-]{1,128})(?:\s+|$)',
      ).firstMatch(rest);
      if (id != null) {
        byId = true;
        target = RegExp(
          r'\bid\s*[:=]\s*([\w.:-]{1,128})(?:\s+|$)',
          caseSensitive: false,
        ).firstMatch(input)?.group(1);
        tail = rest.substring(id.end).trim();
      } else {
        // Only scheduling-like boundaries. Internal prepositions in titles
        // ("Позвонить в банк") remain title text.
        final boundary = RegExp(
          r'(?:^|\s)(?:на|в|во|с|со|за|через)\s+(?=(?:\d|сегодня|завтра|послезавтра|вчера|понедельник|вторник|сред[уы]|четверг|пятниц[ау]|суббот[ау]|воскресенье|этой|следующей))',
        ).firstMatch(rest);
        if (boundary != null) {
          target = rest.substring(0, boundary.start).trim();
          tail = rest.substring(boundary.start).trim();
        } else {
          target = rest.replaceFirst(RegExp(r'[.!]+$'), '').trim();
          final qualifier = RegExp(
            r'\s+(сегодня|завтра|вчера|послезавтра)$',
          ).firstMatch(target);
          if (qualifier != null &&
              operation != TaskReviewedOperation.reschedule &&
              operation != TaskReviewedOperation.snooze) {
            tail = qualifier[1]!;
            target = target.substring(0, qualifier.start).trim();
          }
        }
        if (operation == TaskReviewedOperation.complete && verb == 'отметь') {
          final marker = RegExp(r'\s+(?:как )?выполненн(?:ой|ую)$');
          completionMarker = marker.hasMatch(target);
          target = target.replaceFirst(marker, '').trim();
        }
      }
    }
    if (target == null ||
        target.isEmpty ||
        target.length > 180 ||
        (!byId &&
            quoted == null &&
            (_unsafe.hasMatch(target) || _actionWord.hasMatch(target))) ||
        RegExp(
          r'^(?:ее|ее же|его|эту|это|ту|задачу|все|задачи|дела)$',
        ).hasMatch(target)) {
      return const KeeperSavedMatch(problem: _help);
    }
    tail = tail
        .replaceFirst(RegExp(r'^[,;:]\s*'), '')
        .replaceFirst(RegExp(r'[.!]+$'), '')
        .trim();
    if (_unsafe.hasMatch(tail) ||
        _actionWord.hasMatch(tail) ||
        tail.contains(';') ||
        tail.contains('«') ||
        tail.contains('"')) {
      return const KeeperSavedMatch(
        problem: 'Уточните одно действие и одну задачу. Ничего не изменено.',
      );
    }
    if (operation == TaskReviewedOperation.complete && verb == 'отметь') {
      final marker = RegExp(r'^(?:как )?выполненн(?:ой|ую)(?:\s+|$)');
      completionMarker = completionMarker || marker.hasMatch(tail);
      tail = tail.replaceFirst(marker, '').trim();
      if (!completionMarker) {
        return const KeeperSavedMatch(problem: _help);
      }
    }
    DateTime? oldDate, newDate;
    TimeOfDay? oldTime, newTime;
    Duration? snooze;
    if (operation == TaskReviewedOperation.reschedule ||
        operation == TaskReviewedOperation.snooze) {
      final old = RegExp(r'^(?:с|со|за)\s+(.+?)\s+на\s+(.+)$').firstMatch(tail);
      final implicitOld = RegExp(
        r'^(сегодня|завтра|вчера|послезавтра)\s+на\s+(.+)$',
      ).firstMatch(tail);
      if (old != null || implicitOld != null) {
        final source = _dateAndTime(
          (old ?? implicitOld)![1]!,
          now,
          historical: true,
        );
        if (source == null || source.date == null) {
          return const KeeperSavedMatch(
            problem: 'Не удалось определить прежнюю дату задачи.',
          );
        }
        oldDate = source.date;
        oldTime = source.time;
        tail = 'на ${(old ?? implicitOld)![2]}';
      }
      if (operation == TaskReviewedOperation.snooze) {
        final duration = RegExp(
          r'^(?:на|через)\s+(\d{1,4})\s+(минуту|минуты|минут|мин\.?|час|часа|часов|ч\.?)$',
        ).firstMatch(tail);
        if (duration == null) {
          return const KeeperSavedMatch(
            problem:
                'Укажите длительность отсрочки, например «на 15 минут» или «на 2 часа».',
          );
        }
        final count = int.tryParse(duration[1]!)!;
        final minutes = duration[2]!.startsWith('ч') ? count * 60 : count;
        if (minutes < 1 || minutes > 1440) {
          return const KeeperSavedMatch(
            problem:
                'Отсрочка — от 1 минуты до 24 часов. Для другого срока используйте перенос.',
          );
        }
        snooze = Duration(minutes: minutes);
      } else {
        final times = _dateAndTime(tail, now);
        if (times == null || (times.date == null && times.time == null)) {
          return const KeeperSavedMatch(
            problem:
                'Уточните новый точный срок, например «на завтра в 15:00».',
          );
        }
        newDate = times.date;
        newTime = times.time;
      }
    } else if (tail.isNotEmpty) {
      final source = _dateAndTime(tail, now, historical: true);
      if (source == null) {
        return const KeeperSavedMatch(
          problem: 'Уточните дату или время сохранённой задачи.',
        );
      }
      oldDate = source.date;
      oldTime = source.time;
    }
    return KeeperSavedMatch(
      request: KeeperSavedRequest(
        operation: operation,
        target: target,
        byId: byId,
        sourceDate: oldDate,
        sourceTime: oldTime,
        newDate: newDate,
        newTime: newTime,
        snooze: snooze,
      ),
    );
  }

  static bool _explicitSaved(String text) =>
      RegExp(
        r'(?<![а-я])(?:сохраненн(?:ую|ая)|существующ(?:ую|ая)|созданн(?:ую|ая)|архивн(?:ую|ая)|выполненн(?:ую|ая)) задачу(?![а-я])',
      ).hasMatch(text) ||
      RegExp(r'(?<![а-яa-z])id\s*[:=]').hasMatch(text) ||
      RegExp(r'(?:«[^»]+»|"[^"]+"|„[^“]+“|“[^”]+”)').hasMatch(text);

  static ({DateTime? date, TimeOfDay? time})? _dateAndTime(
    String raw,
    DateTime now, {
    bool historical = false,
  }) {
    final s = normalized(raw).replaceFirst(RegExp(r'^(?:на|с|со|за)\s+'), '');
    if (s.isEmpty) return null;
    final clock = _clock.firstMatch(s);
    if (clock != null) {
      final time = KeeperCalendar.time(clock[1]!);
      return time == null ? null : (date: null, time: time);
    }
    if (RegExp(r'^(?:в|во)\s+|^\d{1,2}$').hasMatch(s)) {
      final explicit = KeeperCalendar.time(s);
      if (explicit != null) return (date: null, time: explicit);
    }
    var datePhrase = s;
    TimeOfDay? time;
    final suffix = RegExp(r'\s+(?:в|во)\s+').allMatches(s).toList();
    for (final m in suffix.reversed) {
      final tryTime = KeeperCalendar.time(s.substring(m.end));
      if (tryTime != null) {
        datePhrase = s.substring(0, m.start).trim();
        time = tryTime;
        break;
      }
    }
    if (time == null) {
      final numeric = RegExp(r'\s+([0-2]?\d:\d{2})$').firstMatch(s);
      if (numeric != null) {
        time = KeeperCalendar.time(numeric[1]!);
        if (time == null) return null;
        datePhrase = s.substring(0, numeric.start).trim();
      }
    }
    if (datePhrase.isEmpty) {
      return time == null ? null : (date: null, time: time);
    }
    final date = _sourceDay(datePhrase, now, historical: historical);
    return date == null ? null : (date: date, time: time);
  }

  static DateTime? _sourceDay(
    String raw,
    DateTime now, {
    required bool historical,
  }) {
    if (historical && raw == 'вчера') {
      return DateTime(now.year, now.month, now.day - 1);
    }
    final date = KeeperCalendar.date(raw, anchor: now);
    if (date != null || !historical) return date;
    final dm = RegExp(r'^(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?$').firstMatch(raw);
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
    final month = RegExp(
      '^(${KeeperRussianTemporal.dayWordsPattern}) (${KeeperRussianTemporal.months.keys.join('|')})(?: (\\d{4})(?: года)?)?\$',
    ).firstMatch(raw);
    int? d, m, y;
    if (dm != null) {
      d = int.parse(dm[1]!);
      m = int.parse(dm[2]!);
      y = int.tryParse(dm[3] ?? '') ?? now.year;
    } else if (iso != null) {
      d = int.parse(iso[3]!);
      m = int.parse(iso[2]!);
      y = int.parse(iso[1]!);
    } else if (month != null) {
      d = KeeperRussianTemporal.ordinal(month[1]!);
      m = KeeperRussianTemporal.months[month[2]]!;
      y = int.tryParse(month[3] ?? '') ?? now.year;
    }
    if (d == null || m == null || y == null || y < 1 || y > 9999) return null;
    final result = DateTime(y, m, d);
    return result.year == y && result.month == m && result.day == d
        ? result
        : null;
  }
}

final class KeeperSavedMatch {
  const KeeperSavedMatch({this.request, this.problem})
    : assert((request == null) != (problem == null));
  final KeeperSavedRequest? request;
  final String? problem;
}

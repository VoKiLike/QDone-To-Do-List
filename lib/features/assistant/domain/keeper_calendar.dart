import 'package:flutter/material.dart' show TimeOfDay;
import 'keeper_russian_temporal.dart';

/// Converts a bounded Russian schedule phrase into local civil fields. No I/O.
class KeeperCalendar {
  static DateTime? date(
    String raw, {
    required DateTime anchor,
    DateTime? previous,
  }) {
    // This API also serves recurrence bounds and saved-record lookup: keep
    // their established year semantics independent of forward draft dates.
    final key = _dateKey(
      raw,
      anchor,
      previous: previous,
      nextOccurrence: false,
    );
    return key == null ? null : DateTime.tryParse(key);
  }

  static String dayKey(DateTime day) => day.toIso8601String().substring(0, 10);
  static TimeOfDay? time(String raw) {
    final key = timeKey(raw);
    return key == null
        ? null
        : TimeOfDay(
            hour: int.parse(key.substring(0, 2)),
            minute: int.parse(key.substring(3)),
          );
  }

  static String clockKey(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  static String _clean(String s) => s
      .toLowerCase()
      .replaceAll('ё', 'е')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  static const weekday =
      r'понедельник|вторник|среду|среда|четверг|пятницу|пятница|субботу|суббота|воскресенье';
  static const wk =
      r'(?:на )?(?:этой|следующей) неделе|(?:этой|следующей) недели';
  static final datePattern =
      '(?:${KeeperRussianTemporal.monthDatePattern}|${KeeperRussianTemporal.relativeDatePattern}'
      r'|послезавтра|завтра|сегодня|на (?:один )?день (?:позже|раньше)|\d{4}-\d{2}-\d{2}|\d{1,2}\.\d{1,2}(?:\.\d{4})?|(?:(?:'
      '$wk'
      r') )?(?:в |во )?(?:(?:этот|эту|это|следующий|следующую|следующее) )?(?:'
      '$weekday'
      r')(?: (?:'
      '$wk'
      r'))?)';
  static const timePattern = r'(?:[0-2]?[0-9]:[0-9]{2})';
  static final _dRE = RegExp(
    '(?<![а-яa-z0-9.])$datePattern'
    r'(?![а-яa-z0-9]|\.\d)',
    caseSensitive: false,
  );
  static final _tRE = RegExp(
    r'(?<![\d:])' +
        timePattern +
        r'(?: ' +
        KeeperRussianTemporal.partPattern +
        r')?(?=$|[^\d:а-яa-z]|:\s+(?=[а-яёa-z«“"]))',
  );
  // Spoken recovery requires explicit scheduling syntax, never a bare number
  // guessed from a task name or shopping quantity.
  static final _spokenRE = RegExp(
    r'(?<![а-яa-z0-9])(?:(?:' +
        KeeperRussianTemporal.partPattern +
        r') в |(?:время|в|во|на|к)\s*:?\s+)(' +
        KeeperRussianTemporal.spokenClockPattern +
        r')(?![а-яa-z0-9])',
  );
  static final _monthRE = RegExp(
    '^(${KeeperRussianTemporal.dayWordsPattern}) (${KeeperRussianTemporal.months.keys.join('|')})'
    r'(?: (\d{4})(?: года)?)?$',
  );
  static final _relativeRE = RegExp(
    '^через (${KeeperRussianTemporal.numberPattern}) (?:день|дня|дней)\$',
  );

  /// Repair only fragmented DATE spans that are both within the same complete,
  /// contiguous supported week+weekday phrase. Never reconcile separate dates.
  /// Offsets are already-validated UTF-16 offsets into the original input.
  static String? coalesceWeekDate(
    String input,
    List<({int start, int end})> fragments, {
    required DateTime anchor,
    ({int start, int end})? titleRange,
    String? titleSpan,
    required bool update,
  }) {
    if (fragments.length != 2 ||
        RegExp(
          r'(?:^|[^а-я])(?:не|нет|или|либо)(?:[^а-я]|$)',
          caseSensitive: false,
        ).hasMatch(input)) {
      return null;
    }
    final dates = _dRE.allMatches(input).toList();
    if (dates.length != 1) return null;
    final found = dates.single;
    final phrase = found[0]!;
    if (!RegExp(
      '^(?:(?:на )?(?:этой|следующей) неделе (?:в |во )?(?:$weekday)|'
      '(?:в |во )?(?:$weekday) (?:этой|следующей) недели)\$',
      caseSensitive: false,
    ).hasMatch(phrase)) {
      return null;
    }
    if (titleRange != null &&
        titleRange.start < found.end &&
        titleRange.end > found.start) {
      return null;
    }
    final outside =
        '${input.substring(0, found.start)} ${input.substring(found.end)}';
    if (RegExp(
      r'(?<![а-я])(?:на выходных|в выходные|на (?:этой|следующей) неделе|на днях|потом)(?![а-я])',
      caseSensitive: false,
    ).hasMatch(outside)) {
      return null;
    }
    final weekWord = RegExp(
      r'(?<![а-я])(?:этой|следующей)(?![а-я])',
      caseSensitive: false,
    ).firstMatch(phrase);
    final dayWord = RegExp(
      '(?<![а-я])(?:$weekday)(?![а-я])',
      caseSensitive: false,
    ).firstMatch(phrase);
    if (weekWord == null ||
        dayWord == null ||
        dateKey(phrase, anchor) == null) {
      return null;
    }
    final ordered = [...fragments]..sort((a, b) => a.start.compareTo(b.start));
    if (ordered.first.end > ordered.last.start ||
        ordered.any(
          (f) => f.start < found.start || f.end > found.end || f.end <= f.start,
        )) {
      return null;
    }
    bool touches(({int start, int end}) f, RegExpMatch word) =>
        f.start < found.start + word.end && f.end > found.start + word.start;
    if (!((touches(ordered.first, weekWord) &&
            touches(ordered.last, dayWord)) ||
        (touches(ordered.first, dayWord) && touches(ordered.last, weekWord)))) {
      return null;
    }
    if (titleSpan != null && _clean(titleSpan).contains(_clean(phrase))) {
      return null;
    }
    final result = phrases(
      input,
      dateSpan: phrase,
      titleSpan: titleSpan,
      update: update,
      anchor: anchor,
    );
    return result.date == _clean(phrase) ? phrase : null;
  }

  static RegExpMatch? _correction(String raw) => RegExp(
    r'^(?:(?:ой|нет|поправка|перенеси|исправь)[,\s]+)*не\s+(?:на\s+|в\s+)?(.+?)\s*,?\s*а\s+(?:на\s+|в\s+)?(.+?)[.!]?$',
  ).firstMatch(_clean(raw));

  /// Extract two fully specified values only from an exact correction.
  static ({String oldTime, String newTime})? clockCorrection(String raw) {
    final m = _correction(raw);
    if (m == null) return null;
    final oldTime = timeKey(m[1]), newTime = timeKey(m[2]);
    return oldTime == null || newTime == null
        ? null
        : (oldTime: oldTime, newTime: newTime);
  }

  static ({String oldDate, String newDate})? dateCorrection(
    String raw,
    DateTime now,
  ) {
    final m = _correction(raw);
    if (m == null) return null;
    final oldDate = dateKey(m[1], now), newDate = dateKey(m[2], now);
    return oldDate == null || newDate == null
        ? null
        : (oldDate: oldDate, newDate: newDate);
  }

  static String? timeKey(String? raw) {
    if (raw == null) return null;
    return KeeperRussianTemporal.clock(
      _clean(raw).replaceFirst(RegExp(r'^время\s*:\s*'), ''),
    );
  }

  static String? dateKey(
    String? raw,
    DateTime localNow, {
    DateTime? previous,
  }) => _dateKey(raw, localNow, previous: previous, nextOccurrence: true);

  static String? _dateKey(
    String? raw,
    DateTime localNow, {
    DateTime? previous,
    required bool nextOccurrence,
  }) {
    if (raw == null) return null;
    var s = _clean(raw);
    final now = localNow.toLocal();
    final base = DateTime(now.year, now.month, now.day);
    DateTime plus(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
    DateTime? value;
    if (RegExp(r'^(?:на )?(?:сегодня|завтра|послезавтра)$').hasMatch(s)) {
      s = s.split(' ').last;
      value = plus(
        base,
        s == 'сегодня'
            ? 0
            : s == 'завтра'
            ? 1
            : 2,
      );
    } else if (RegExp(
      r'^(?:на )?(?:один )?день (?:позже|раньше)$',
    ).hasMatch(s)) {
      if (previous == null) return null;
      value = plus(previous, s.endsWith('позже') ? 1 : -1);
    } else if (_relativeRE.hasMatch(s)) {
      final n = KeeperRussianTemporal.number(_relativeRE.firstMatch(s)![1]!);
      if (n == null || n < 1 || n > 59) return null;
      value = plus(base, n);
    } else if (_monthRE.hasMatch(s.replaceFirst(RegExp(r'^на '), ''))) {
      final m = _monthRE.firstMatch(s.replaceFirst(RegExp(r'^на '), ''))!;
      final day = KeeperRussianTemporal.ordinal(m[1]!);
      final month = KeeperRussianTemporal.months[m[2]]!;
      if (day == null) return null;
      value = _civilDate(
        day,
        month,
        int.tryParse(m[3] ?? '') ?? (nextOccurrence ? null : base.year),
        base,
      );
    } else {
      s = s.replaceFirst(RegExp(r'^(?:дата|на)\s+(?=\d)'), '');
      final dm = RegExp(r'^(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?$').firstMatch(s);
      final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
      if (dm != null || iso != null) {
        final day = int.parse(dm != null ? dm[1]! : iso![3]!);
        final month = int.parse(dm != null ? dm[2]! : iso![2]!);
        final year = dm != null
            ? int.tryParse(dm[3] ?? '')
            : int.parse(iso![1]!);
        value = _civilDate(
          day,
          month,
          year ?? (nextOccurrence ? null : base.year),
          base,
        );
      } else {
        final m = RegExp(
          r'^(?:(?:' +
              wk +
              r') )?(?:в |во )?(?:(?:этот|эту|это|следующий|следующую|следующее) )?(' +
              weekday +
              r')(?: (?:' +
              wk +
              r'))?$',
        ).firstMatch(s);
        if (m == null) return null;
        final n = {
          'понедельник': 1,
          'вторник': 2,
          'среду': 3,
          'среда': 3,
          'четверг': 4,
          'пятницу': 5,
          'пятница': 5,
          'субботу': 6,
          'суббота': 6,
          'воскресенье': 7,
        }[m[1]]!;
        var days = n - base.weekday;
        if (s.contains('следующ')) {
          days += 7;
        } else if (!RegExp(r'этой|этот|эту|это ').hasMatch(s) && days < 0) {
          days += 7;
        }
        value = plus(base, days);
      }
    }
    if (value == null || value.isBefore(base)) return null;
    return dayKey(value);
  }

  /// A day/month without a year denotes its next occurrence within this or
  /// next civil year. Never normalize invalid dates, shift an explicit year,
  /// or silently skip several years in search of a leap day.
  static DateTime? _civilDate(int d, int m, int? explicitYear, DateTime base) {
    final crossesYear = m < base.month || (m == base.month && d < base.day);
    final year = explicitYear ?? base.year + (crossesYear ? 1 : 0);
    final candidate = DateTime(year, m, d);
    return candidate.year == year && candidate.month == m && candidate.day == d
        ? candidate
        : null;
  }

  // Distinguish a dated *object* (document, tickets, reference period) from
  // the schedule. Require a unique, complete TITLE in the untouched clause
  // and a native DATE corroborating the sole outside candidate, or an
  // explicitly historical/object reference with no requested deadline.
  static final _referenceDateCue = RegExp(
    r'(?:^|\s)(?:за|от|по состоянию на)\s+$',
  );
  // Unhandled explicit year-qualified expressions must not collapse to a
  // yearless date. Include common Russian case forms and numeric year prefixes.
  // "Новый год" is an occasion name, not a calendar-year qualifier.
  static final _yearQualifier = RegExp(
    r'(?<![а-я0-9])(?:(?:прошл|позапрошл|прошедш|предыдущ|следующ|будущ|текущ)'
    r'(?:ый|ий|ого|его|ому|ему|ом|ем|ым|им) год(?:а|у|ом|е)?|'
    r'(?:этот|этого|этому|этом|этим) год(?:а|у|ом|е)?|'
    r'(?:в|на|за|к|с|от) \d{2,4}(?:-м|-го)? год(?:а|у|ом|е)?|'
    r'\d{2} года|\d{1,2}\.\d{1,2}\.\d{2})(?![а-я0-9])',
  );
  static final _pastCue = RegExp(
    r'(?<![а-я])(?:вчера|позавчера|(?:день|дня|дней|недел[ьюия]|недель|месяц(?:а|ев)?|год|года|лет) назад)(?![а-я])',
  );
  static final _occasionDateCue = RegExp(
    r'(?:^|\s)(?:(?:билет[а-я]*|афиш[а-я]*|открытк[а-я]*|подар[а-я]*|'
    r'приглашени[а-я]*|плакат[а-я]*|расписани[а-я]*|брон[а-я]*)\s+'
    r'(?:на|к|ко)|к (?:празднику|выставке|встрече)|'
    r'(?:рейса|спектакля|сеанса|заседания|выставки|конференции))\s+$',
  );

  static List<RegExpMatch> _scheduleDates(
    String body,
    List<RegExpMatch> all,
    String? title,
    String? ds,
    bool update,
  ) {
    if (update || title == null || title.isEmpty || all.isEmpty) return all;
    final start = body.indexOf(title), end = start + title.length;
    if (start < 0 || body.indexOf(title, start + 1) != -1) return all;
    final word = RegExp(r'[а-яa-z0-9]');
    if ((start > 0 && word.hasMatch(body[start - 1])) ||
        (end < body.length && word.hasMatch(body[end]))) {
      return all;
    }
    final inside = all.where((d) => d.start >= start && d.end <= end).toList();
    if (inside.isEmpty) return all;
    final outside = all.where((d) => d.end <= start || d.start >= end).toList();
    if (inside.length + outside.length != all.length) return all;
    final confirmed =
        ds != null && outside.length == 1 && outside.single[0] == ds;
    if (!confirmed && (ds != null || outside.isNotEmpty)) return all;
    for (final m in inside) {
      final left = body.substring(start, m.start);
      if (!_referenceDateCue.hasMatch(left) &&
          !(confirmed && _occasionDateCue.hasMatch(left))) {
        return all;
      }
    }
    return outside;
  }

  /// Parse only the parent schedule, never a shopping list or reminder timer.
  static ({String? date, String? time, bool attemptedDate, bool attemptedTime})
  phrases(
    String input, {
    String? dateSpan,
    String? timeSpan,
    String? titleSpan,
    DateTime? anchor,
    required bool update,
  }) {
    final clean = _clean(
      input,
    ).replaceAll(RegExp(r'«[^»]*(?:»|$)|“[^”]*(?:”|$)|"[^"]*(?:"|$)'), ' ');
    final parts = clean.split(RegExp(r'[,;\n]'));
    final kept = <String>[];
    var subordinate = false;
    for (final part in parts) {
      final s = part.trim();
      if (RegExp(r'^(?:дата|время)(?:\s|:)').hasMatch(s)) subordinate = false;
      final stop = RegExp(
        r'(?:^|\s)(?:(?:первая|вторая|третья) )?(?:подзадач[аиу]|место|заметк[аиу]|напомни(?:ть)?|напоминани[ея])(?:\s|:|$)',
      ).firstMatch(s);
      if (stop != null) {
        if (!subordinate) kept.add(s.substring(0, stop.start));
        subordinate = true;
        continue;
      }
      if (!subordinate) kept.add(s);
    }
    final body = kept.join(', ');
    String? safe(String? span) =>
        span != null && body.contains(_clean(span)) ? _clean(span) : null;
    final ds = safe(dateSpan), ts = safe(timeSpan), title = safe(titleSpan);
    final allDates = _dRE.allMatches(body).toList(),
        times = _tRE.allMatches(body).toList();
    final dates = _scheduleDates(body, allDates, title, ds, update);
    // Do not turn a clipped yearless match ("5 марта прошлого года") into
    // a future date. Explicit modifiers outside the bounded grammar require
    // clarification instead; do not erase or guess an otherwise valid TIME.
    final qualifiedYear =
        (dates.isNotEmpty || ds != null) &&
        (_yearQualifier.hasMatch(body) || _pastCue.hasMatch(body));
    // A standalone colon followed by prose can delimit the title after a
    // valid HH:MM; it is not the first colon of seconds. Conversely, never
    // truncate a malformed/seconds clock to a shorter model or spoken span.
    final malformedClock = RegExp(r'(?<![\d:])\d{1,2}:+\d+(?::+\s*\d+)*')
        .allMatches(body)
        .any((m) {
          final token = m[0]!;
          if (RegExp(r'^\d{1,2}:\d{2}$').hasMatch(token) &&
              timeKey(token) != null) {
            return false;
          }
          final before = body.substring(0, m.start).trimRight();
          return before.isEmpty ||
              RegExp(r'(?:^|[\s,])(?:в|на|время)\s*:?$').hasMatch(before) ||
              (ts != null && (token.contains(ts) || ts.contains(token)));
        });
    final negative = RegExp(r'(?:^|[\s,])не(?:\s|$)').hasMatch(body);
    final interval = RegExp(
      r'(?:^|[\s,])(?:до|после|между|около|примерно|раньше|позже|с)\s+(?:(?:этой|следующей)\s+недел[еи]\s+)?(?:в\s+|во\s+)?(?:\d|сегодня|завтра|послезавтра|понедельник|вторник|сред[уы]|четверг|пятниц|суббот|воскресень)',
    ).hasMatch(body);
    final edit = update ? _correction(body) : null;
    final correction = update ? clockCorrection(body) : null;
    final dateEdit = update && anchor != null
        ? dateCorrection(body, anchor)
        : null;
    final spoken = _spokenRE
        .allMatches(body)
        .where((m) => !times.any((n) => n.start < m.end && n.end > m.start))
        .where((m) {
          final part = m[0]!;
          final value = m[1]!;
          final pre = body.substring(0, m.start).trimRight();
          if (title != null &&
              title.contains(part) &&
              (ts == null || !value.contains(ts))) {
            return false;
          }
          // If the model yielded a validated time fragment, require actual
          // overlap. Otherwise allow only a clearly leading clock, or a label.
          final labeled = part.startsWith('время');
          final leading =
              pre.isEmpty ||
              RegExp(
                r'^(?:поставь|создай|запиши|добавь|запланируй)(?: задачу)?$',
              ).hasMatch(pre);
          final spanOverlap =
              ts != null &&
              (value.contains(ts) || part.contains(ts) || ts.contains(value));
          if (!labeled && !leading && !spanOverlap) return false;
          // 'на три дня' is a duration, never a 15:00 clock.
          if (part.startsWith('на ') &&
              value.endsWith(' дня') &&
              !value.contains('час') &&
              !value.contains('минут') &&
              ts == null) {
            return false;
          }

          // Dates are matched independently; don't treat a date prefix as a clock.
          if (allDates.any((d) => d.start < m.end && d.end > m.start)) {
            return false;
          }
          // Bare numeric clock recovery is permitted only with existing explicit
          // model TIME or a literal label. Number phrases require a word.
          return RegExp(r'[а-я]').hasMatch(value) || spanOverlap || labeled;
        })
        .toList();
    bool boundedSpan(String? span) {
      if (span == null) return false;
      final pattern = RegExp(
        r'(?:^|[\s,])(?:до|после|между|около|примерно|раньше|позже|с)\s+(?:в\s+)?' +
            RegExp.escape(span) +
            r'(?![а-яa-z0-9])',
      );
      return pattern.hasMatch(body);
    }

    final ambiguous =
        interval ||
        boundedSpan(ts) ||
        boundedSpan(ds) ||
        RegExp(r'(?:^|\s)(?:или|либо)(?:\s|$)').hasMatch(body) ||
        RegExp(
          r'(?:^|[\s,])(?:до|после|между|около|примерно)\s+(?:в\s+)?(?:' +
              KeeperRussianTemporal.spokenClockPattern +
              r')(?![а-я])',
        ).hasMatch(body);
    bool schedulingCue(RegExpMatch m, bool date) {
      final pre = body.substring(0, m.start).trimRight(),
          post = body.substring(m.end).trimLeft();
      if (date &&
          (ds != null ||
              RegExp(
                r'^(?:на )?(?:этой|следующей) неделе | этой недели$| следующей недели$|^на (?:один )?день ',
              ).hasMatch(m[0]!))) {
        return true;
      }
      if (!date && ts != null) return true;
      return pre.isEmpty ||
          RegExp(
            date
                ? r'(?:^|[\s,])(?:на|дата|перенеси|поставь)\s*:?$'
                : r'(?:^|[\s,])(?:в|на|время)\s*:?$',
          ).hasMatch(pre) ||
          (date && RegExp(r'^в\s+\d{1,2}(?:[:\s]|$)').hasMatch(post));
    }

    final date = dateEdit != null
        ? edit![2]
        : dates.length == 1 && schedulingCue(dates.single, true)
        ? dates.single[0]
        : dates.isEmpty
        ? ds
        : null;
    final time = correction != null
        ? edit![2]
        : times.isEmpty && spoken.length == 1
        ? spoken.single[0]
        : times.length == 1 &&
              spoken.isEmpty &&
              schedulingCue(times.single, false)
        ? times.single[0]
        : times.isEmpty && spoken.isEmpty
        ? ts
        : null;
    return (
      date: !qualifiedYear && !ambiguous && (!negative || dateEdit != null)
          ? date
          : null,
      time: !ambiguous && !malformedClock && (!negative || correction != null)
          ? time
          : null,
      attemptedDate:
          dates.isNotEmpty ||
          ds != null ||
          RegExp(
            r'(?:^|\s)(?:дат[ау]|на (?:этой|следующей) неделе|на выходных)(?:\s|:|$)',
          ).hasMatch(body),
      attemptedTime:
          malformedClock ||
          times.isNotEmpty ||
          spoken.isNotEmpty ||
          ts != null ||
          RegExp(r'(?:^|\s)(?:время|полвосьмого)(?:\s|:|$)').hasMatch(body),
    );
  }
}

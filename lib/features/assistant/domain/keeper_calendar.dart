import 'package:flutter/material.dart' show TimeOfDay;

/// Converts a bounded Russian schedule phrase into local civil fields. No I/O.
class KeeperCalendar {
  static DateTime? date(
    String raw, {
    required DateTime anchor,
    DateTime? previous,
  }) {
    final key = dateKey(raw, anchor, previous: previous);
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
  static const datePattern =
      r'(?:послезавтра|завтра|сегодня|на (?:один )?день (?:позже|раньше)|\d{4}-\d{2}-\d{2}|\d{1,2}\.\d{1,2}(?:\.\d{4})?|(?:(?:' +
      wk +
      r') )?(?:в |во )?(?:' +
      weekday +
      r')(?: (?:' +
      wk +
      r'))?)';
  static const timePattern = r'(?:[0-2]?[0-9]:[0-9]{2})';
  static final _dRE = RegExp(
    r'(?<![а-яa-z0-9.])' + datePattern + r'(?![а-яa-z0-9]|\.\d)',
    caseSensitive: false,
  );
  static final _tRE = RegExp(r'(?<![\d:])' + timePattern + r'(?![\d:])');
  static String? timeKey(String? raw) {
    if (raw == null) return null;
    final m = RegExp(
      r'^(?:(?:время|в|на)\s+)?(\d{1,2})(?::(\d{2}))?$',
    ).firstMatch(_clean(raw));
    if (m == null) return null;
    final h = int.parse(m[1]!);
    final min = int.parse(m[2] ?? '0');
    if (h > 23 || min > 59) return null;
    return clockKey(TimeOfDay(hour: h, minute: min));
  }

  static String? dateKey(String? raw, DateTime localNow, {DateTime? previous}) {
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
    } else {
      s = s.replaceFirst(RegExp(r'^(?:дата|на)\s+(?=\d)'), '');
      final dm = RegExp(r'^(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?$').firstMatch(s);
      final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
      if (dm != null || iso != null) {
        final day = int.parse(dm != null ? dm[1]! : iso![3]!);
        final month = int.parse(dm != null ? dm[2]! : iso![2]!);
        final year = dm != null
            ? int.tryParse(dm[3] ?? '') ?? base.year
            : int.parse(iso![1]!);
        value = DateTime(year, month, day);
        if (value.year != year || value.month != month || value.day != day) {
          return null;
        }
      } else {
        final m = RegExp(
          r'^(?:(?:' +
              wk +
              r') )?(?:в |во )?(' +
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
        } else if (!s.contains('этой') && days < 0) {
          days += 7;
        }
        value = plus(base, days);
      }
    }
    if (value.isBefore(base)) return null;
    return dayKey(value);
  }

  /// Parse only the parent schedule, never a shopping list or reminder timer.
  static ({String? date, String? time, bool attemptedDate, bool attemptedTime})
  phrases(
    String input, {
    String? dateSpan,
    String? timeSpan,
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
    final ds = safe(dateSpan), ts = safe(timeSpan);
    final dates = _dRE.allMatches(body).toList(),
        times = _tRE.allMatches(body).toList();
    final negative = RegExp(r'(?:^|[\s,])не(?:\s|$)').hasMatch(body);
    final interval = RegExp(
      r'(?:^|[\s,])(?:до|после|между|около|примерно|раньше|позже|с)\s+(?:(?:этой|следующей)\s+недел[еи]\s+)?(?:в\s+|во\s+)?(?:\d|сегодня|завтра|послезавтра|понедельник|вторник|сред[уы]|четверг|пятниц|суббот|воскресень)',
    ).hasMatch(body);
    final correction = update
        ? RegExp(
            r'^(?:(?:ой|нет|поправка|перенеси|исправь)[,\s]+)*не\s+(?:на\s+|в\s+)?(\d{1,2}(?::\d{2})?)\s*,?\s*а\s+(?:на\s+|в\s+)?(\d{1,2}(?::\d{2})?)[.!]?$',
          ).firstMatch(body.trim())
        : null;
    final ambiguous =
        interval || RegExp(r'(?:^|\s)(?:или|либо)(?:\s|$)').hasMatch(body);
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

    final date = dates.length == 1 && schedulingCue(dates.single, true)
        ? dates.single[0]
        : dates.isEmpty
        ? ds
        : null;
    final time = correction != null
        ? correction[2]
        : times.length == 1 && schedulingCue(times.single, false)
        ? times.single[0]
        : times.isEmpty
        ? ts
        : null;
    return (
      date: !ambiguous && !negative ? date : null,
      time: !ambiguous && (!negative || correction != null) ? time : null,
      attemptedDate:
          dates.isNotEmpty ||
          ds != null ||
          RegExp(
            r'(?:^|\s)(?:дат[ау]|на (?:этой|следующей) неделе|на выходных)(?:\s|:|$)',
          ).hasMatch(body),
      attemptedTime:
          times.isNotEmpty ||
          ts != null ||
          RegExp(r'(?:^|\s)(?:время|полвосьмого)(?:\s|:|$)').hasMatch(body),
    );
  }
}

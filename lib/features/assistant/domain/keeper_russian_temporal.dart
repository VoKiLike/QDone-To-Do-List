/// Bounded, deterministic Russian civil-time language. No model or I/O.
///
/// Spoken 1–12 without a daypart is deliberately ambiguous. A typed 24-hour
/// clock retains the existing numeric behavior. Unsupported ranges are not
/// rounded. KeeperCalendar resolves yearless civil dates for task creation.
class KeeperRussianTemporal {
  static const units = <String, int>{
    'ноль': 0,
    'нуль': 0,
    'один': 1,
    'одна': 1,
    'одну': 1,
    'два': 2,
    'две': 2,
    'три': 3,
    'четыре': 4,
    'пять': 5,
    'шесть': 6,
    'семь': 7,
    'восемь': 8,
    'девять': 9,
    'десять': 10,
    'одиннадцать': 11,
    'двенадцать': 12,
    'тринадцать': 13,
    'четырнадцать': 14,
    'пятнадцать': 15,
    'шестнадцать': 16,
    'семнадцать': 17,
    'восемнадцать': 18,
    'девятнадцать': 19,
    'двадцать': 20,
    'тридцать': 30,
    'сорок': 40,
    'пятьдесят': 50,
    'час': 1,
  };
  static const genitiveHours = <String, int>{
    'первого': 1,
    'второго': 2,
    'третьего': 3,
    'четвертого': 4,
    'пятого': 5,
    'шестого': 6,
    'седьмого': 7,
    'восьмого': 8,
    'девятого': 9,
    'десятого': 10,
    'одиннадцатого': 11,
    'двенадцатого': 12,
  };
  static const months = <String, int>{
    'января': 1,
    'февраля': 2,
    'марта': 3,
    'апреля': 4,
    'мая': 5,
    'июня': 6,
    'июля': 7,
    'августа': 8,
    'сентября': 9,
    'октября': 10,
    'ноября': 11,
    'декабря': 12,
  };
  static const dayOrdinals = <String, int>{
    ...genitiveHours,
    'тринадцатого': 13,
    'четырнадцатого': 14,
    'пятнадцатого': 15,
    'шестнадцатого': 16,
    'семнадцатого': 17,
    'восемнадцатого': 18,
    'девятнадцатого': 19,
    'двадцатого': 20,
    'тридцатого': 30,
  };
  static const genitiveNumbers = <String, int>{
    'одной': 1,
    'двух': 2,
    'трех': 3,
    'четырех': 4,
    'пяти': 5,
    'шести': 6,
    'семи': 7,
    'восьми': 8,
    'девяти': 9,
    'десяти': 10,
    'пятнадцати': 15,
    'двадцати': 20,
    'двадцати пяти': 25,
  };
  static final _numberWord = '(?:${units.keys.join('|')})';
  static final numberPattern =
      '(?:[0-9]{1,2}|(?:ноль|нуль) $_numberWord|(?:двадцать|тридцать|сорок|пятьдесят) $_numberWord|$_numberWord)';
  static final _hourGen = '(?:${genitiveHours.keys.join('|')})';
  static final _minuteGen =
      '(?:${genitiveNumbers.keys.toList().reversed.join('|')}|[0-9]{1,2})';
  static const partPattern =
      r'(?:утра|утром|дня|днем|вечера|вечером|ночи|ночью)';
  static final _ordinary =
      '(?:$numberPattern(?: (?:часа|часов|час))?(?: $numberPattern(?: (?:минуты|минуту|минут))?)?)';
  static final spokenClockPattern =
      '(?:полдень|полночь|(?:пол(?:овину|овине|овина)? ?|четверт(?:ь|и) )$_hourGen|без (?:четверти|$_minuteGen) $numberPattern|$_ordinary)(?: $partPattern)?';
  // The day can be dictated in the genitive ("седьмого") or as the
  // neuter calendar date ("на седьмое"). Keep clock ordinals separate.
  static final _calendarOrdinals = <String, int>{
    ...dayOrdinals,
    for (final e in dayOrdinals.entries)
      e.key.replaceFirst(
        RegExp(r'(?:его|ого)$'),
        e.key.endsWith('его') ? 'е' : 'ое',
      ): e.value,
  };
  static final dayWordsPattern =
      '(?:${_calendarOrdinals.keys.join('|')}|(?:двадцать|тридцать) (?:${_calendarOrdinals.keys.join('|')})|[0-9]{1,2})';
  static final monthDatePattern =
      '$dayWordsPattern (?:${months.keys.join('|')})(?: [0-9]{4}(?: года)?)?';
  static final relativeDatePattern = 'через $numberPattern (?:день|дня|дней)';
  static int? number(String raw) {
    final s = raw.trim();
    if (RegExp(r'^\d{1,2}$').hasMatch(s)) return int.parse(s);
    final direct = units[s];
    if (direct != null) return direct;
    final words = s.split(' ');
    if (words.length != 2) return null;
    final a = units[words[0]], b = units[words[1]];
    if (a == null || b == null || words[1] == 'час' || b < 1 || b > 9) {
      return null;
    }
    return a == 0 || (a >= 20 && a <= 50 && a % 10 == 0) ? a + b : null;
  }

  static int? ordinal(String raw) {
    final direct = _calendarOrdinals[raw] ?? int.tryParse(raw);
    if (direct != null) return direct;
    final w = raw.split(' ');
    if (w.length != 2) return null;
    final a = units[w[0]], b = _calendarOrdinals[w[1]];
    return (a == 20 || a == 30) && b != null && b <= 9 ? a! + b : null;
  }

  static String? clock(String raw) {
    var s = raw.toLowerCase().replaceAll('ё', 'е').trim();
    s = s.replaceFirst(RegExp(r'^(?:время|в|во|на|к)\s+'), '');
    String? daypart;
    final part = RegExp('(?:^| )($partPattern)\$').firstMatch(s);
    if (part != null) {
      daypart = part[1];
      s = s.substring(0, part.start).trimRight();
    }
    final leadingPart = RegExp('^($partPattern) ').firstMatch(s);
    if (leadingPart != null) {
      if (daypart != null) return null;
      daypart = leadingPart[1];
      s = s.substring(leadingPart.end).replaceFirst(RegExp(r'^в\s+'), '');
    }
    String key(int h, int m) =>
        '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
    if (s == 'полдень' || s == 'полночь') {
      return daypart == null ? key(s == 'полдень' ? 12 : 0, 0) : null;
    }
    int? applyPart(int h, {required bool explicit24}) {
      if (h < 0 || h > 23) return null;
      if (daypart == null) return explicit24 || h == 0 || h > 12 ? h : null;
      if (h == 0) return daypart.startsWith('ноч') ? 0 : null;
      if (daypart.startsWith('утр')) return h >= 4 && h <= 11 ? h : null;
      if (daypart == 'дня' || daypart == 'днем') {
        return h == 12
            ? 12
            : h >= 1 && h <= 5
            ? h + 12
            : h >= 13 && h <= 17
            ? h
            : null;
      }
      if (daypart.startsWith('вечер')) {
        return h >= 5 && h <= 11
            ? h + 12
            : h >= 17
            ? h
            : null;
      }
      if (daypart.startsWith('ноч')) {
        return h == 12
            ? 0
            : h >= 1 && h <= 5
            ? h
            : h == 23
            ? 23
            : null;
      }
      return null;
    }

    final digit = RegExp(r'^(\d{1,2})(?::(\d{2}))?$').firstMatch(s);
    if (digit != null) {
      final h = applyPart(int.parse(digit[1]!), explicit24: true);
      final m = int.parse(digit[2] ?? '0');
      return h != null && m < 60 ? key(h, m) : null;
    }
    final fraction = RegExp(
      '^(пол(?:овину|овине|овина)? ?|четверт(?:ь|и) )($_hourGen)\$',
    ).firstMatch(s);
    if (fraction != null) {
      final target = genitiveHours[fraction[2]]!;
      final h = applyPart(target == 1 ? 12 : target - 1, explicit24: false);
      return h == null
          ? null
          : key(h, fraction[1]!.startsWith('пол') ? 30 : 15);
    }
    final minus = RegExp(
      '^без (четверти|$_minuteGen) ($numberPattern)\$',
    ).firstMatch(s);
    if (minus != null) {
      final m = minus[1] == 'четверти'
          ? 15
          : genitiveNumbers[minus[1]] ?? int.tryParse(minus[1]!);
      final target = number(minus[2]!);
      if (m == null || target == null || m <= 0 || m >= 60) return null;
      // The linguistic daypart describes the target hour, not a minute count.
      final h = applyPart(target, explicit24: target > 12 || target == 0);
      return h == null ? null : key((h + 23) % 24, 60 - m);
    }
    final whole = number(s);
    if (whole != null && whole > 23) return null;
    final tokens = s
        .replaceAll(
          RegExp(r'(?<![а-я])(?:часа|часов|минуту|минуты|минут)(?![а-я])'),
          ' ',
        )
        .trim()
        .split(RegExp(r'\s+'));
    final possible = <String>{};
    for (var split = 1; split <= tokens.length; split++) {
      final hRaw = tokens.take(split).join(' ');
      final h = number(hRaw);
      final m = split == tokens.length
          ? 0
          : number(tokens.skip(split).join(' '));
      if (h == null || m == null || m > 59) continue;
      final hh = applyPart(
        h,
        explicit24: hRaw.startsWith('ноль ') || hRaw.startsWith('нуль '),
      );
      if (hh != null) possible.add(key(hh, m));
    }
    return possible.length == 1 ? possible.single : null;
  }
}

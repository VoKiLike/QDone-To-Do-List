import 'package:flutter/material.dart' show TimeOfDay;
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'keeper_calendar.dart';
import 'keeper_russian_temporal.dart';

/// App-owned schedule proposal; never writes tasks. Absent and invalid results
/// preserve the input; explicit disable is a non-null disabled rule.
final class KeeperRepeatSpec {
  const KeeperRepeatSpec._(this.input, this.rule, this.error);
  final String input;
  final RecurrenceRule? rule;
  final String? error;

  static KeeperRepeatSpec parse(String source, {required DateTime localNow}) {
    final absent = KeeperRepeatSpec._(source, null, null);
    if (!_maybe.hasMatch(source)) return absent;
    if (source.length > 4096) {
      return KeeperRepeatSpec._(source, null, 'Разделите длинную команду.');
    }
    try {
      final fields = _RepeatFields.take(source, _mask(source), localNow);
      final clean = fields.input;
      final mask = _mask(clean);
      final start = _head.firstMatch(mask);
      if (start == null) {
        if (fields.found) {
          throw const FormatException(
            'Укажите интервал вместе с границами повтора.',
          );
        }
        if (_broken.hasMatch(mask) || _incomplete.hasMatch(mask)) {
          throw const FormatException(
            'Уточните один интервал повтора от 1 до 999.',
          );
        }
        return absent;
      }
      final before = mask.substring(0, start.start);
      // A prefix «начиная с <date>» directly attached to cadence is
      // source-proven recurrence start. A bare date before cadence stays
      // a parent deadline, not a recurrent anchor.
      final prefix = _startPrefix.firstMatch(before);
      final begin = prefix?.start ?? start.start;
      final parentBefore = mask.substring(0, begin);
      final prefixStart = prefix == null
          ? null
          : KeeperCalendar.date(
              prefix[1]!
                  .replaceAll('завтрашнего дня', 'завтра')
                  .replaceAll('сегодняшнего дня', 'сегодня'),
              anchor: localNow,
            );
      if (prefix != null && prefixStart == null) {
        throw const FormatException('Уточните дату начала повтора.');
      }
      if (_neg.hasMatch(before) ||
          _neg.hasMatch(parentBefore) ||
          _question.hasMatch(mask)) {
        throw const FormatException('Уточните, нужно ли повторять задачу.');
      }
      final reader = _RepeatReader(mask.substring(start.start), localNow);
      final rule = fields.apply(reader.read(), prefixStart, localNow);
      final stop = start.start + reader.i;
      final tail = mask.substring(stop);
      if (_head.hasMatch(tail) ||
          _unsafeTail.hasMatch(tail) ||
          (tail.trim().isNotEmpty &&
              parentBefore.trim().isNotEmpty &&
              !_transition.hasMatch(tail) &&
              !_parentField.hasMatch(tail) &&
              !_create.hasMatch(parentBefore.trim()))) {
        throw const FormatException(
          'Уточните одно расписание без альтернатив.',
        );
      }
      final a = clean.substring(0, begin).trimRight();
      final b = clean.substring(stop).trimLeft();
      final join = RegExp(r'[,;]$').hasMatch(a) || RegExp(r'^[,;]').hasMatch(b)
          ? ', '
          : ' ';
      final left = a.replaceFirst(RegExp(r'[,;]\s*$'), '').trimRight();
      final right = b.replaceFirst(RegExp(r'^[,;.! \n]+'), '').trimLeft();
      final rest = left.isEmpty
          ? right
          : right.isEmpty
          ? left
          : '$left$join$right';
      return KeeperRepeatSpec._(rest, rule, null);
    } on FormatException catch (e) {
      return KeeperRepeatSpec._(source, null, e.message);
    }
  }

  /// Offsets are UTF-16 code units in the exact text given to the model.
  /// A model REPEAT label cannot authorize a value from a literal payload.
  static bool protectedSpan(String source, int start, int end) {
    if (start < 0 ||
        end <= start ||
        end > source.length ||
        source.length > 4096) {
      return true;
    }
    try {
      return _mask(source).substring(start, end).contains('\ufffc');
    } on FormatException {
      return true;
    }
  }

  static String describe(RecurrenceRule r) {
    if (!r.isEnabled || r.type == RecurrenceType.none) return 'Без повтора';
    const weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    final days = r.selectedWeekdays
        .where((d) => d >= 1 && d <= 7)
        .map((d) => weekdays[d - 1]);
    return [
      if (r.type == RecurrenceType.custom &&
          r.interval == 1 &&
          (r.intervalUnit == RecurrenceIntervalUnit.days ||
              r.intervalUnit == RecurrenceIntervalUnit.months) &&
          r.selectedMonthDays.isNotEmpty)
        'Ежемесячно'
      else if (r.type == RecurrenceType.custom &&
          r.interval == 1 &&
          r.intervalUnit == RecurrenceIntervalUnit.weeks &&
          days.isNotEmpty)
        'Еженедельно'
      else if (r.type == RecurrenceType.custom)
        'Интервал: ${r.interval} ${r.intervalUnit.label}'
      else
        r.type.label,
      if (days.isNotEmpty) days.join(', '),
      if (r.selectedMonthDays.isNotEmpty)
        'числа месяца: ${r.selectedMonthDays.join(', ')}',
      if (!r.intervalUnit.isElapsed && r.timesOfDay.isNotEmpty)
        'в ${r.timesOfDay.map(KeeperCalendar.clockKey).join(', ')}',
      if (r.startDate != null) 'с ${KeeperCalendar.dayKey(r.startDate!)}',
      if (r.endDate != null)
        'по ${KeeperCalendar.dayKey(r.endDate!)} включительно',
    ].join(' · ');
  }

  static const _off =
      r'(?:без повтор(?:а|ов|ений)|(?:больше\s+)?не повторя(?:й|ть)|(?:убери|удали|отмени|отключи) повтор(?:ы|ение)?)';
  static const _label =
      r'(?:(?:включи|добавь|установи|измени|поменяй|настрой)\s+)?(?:повтор(?:ение|ы)?\s*[:=—-]\s*|повторять\s+|повторяй\s+|с повтором\s+|повтор\s+(?=(?:кажд|еж|раз\s+в|по\s|через день)))';
  static const _each = r'кажд(?:ый|ую|ые|ое|ого)';
  static const _unit =
      r'(?:минут(?:а|у|ы)?|час(?:а|ов)?|день|дня|дней|недел(?:ь|ю|и|я)|месяц(?:а|ев)?|год|года|лет)';
  static const _num =
      r'(?:[0-9]+|один|одну|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|пятнадцать|двадцать|тридцать)';
  static const _simple =
      r'(?:ежедневно|еженедельно|ежемесячно|ежегодно|через\s+день)';
  static const _dow =
      r'(?:понедельник(?:ам|и)?|вторник(?:ам|и)?|сред(?:ам|у|ы|а)|четверг(?:ам|и)?|пятниц(?:ам|у|ы|а)|суббот(?:ам|у|ы|а)|воскресень(?:ям|е|я)|пн|вт|ср|чт|пт|сб|вс)';
  static const _set = r'(?:будн(?:ям|и)|рабочим\s+дням|выходн(?:ым|ые))';
  static const _md = r'\d{1,2}(?:-?(?:го|е))?';
  static const _sep = r'(?:\s*,\s*(?:и\s+)?|\s+и\s+)';
  static const _months = '$_md(?:$_sep$_md)*';
  static const _monthHead =
      '$_months\\s+(?:числа|числам|число)\\s+(?:каждого\\s+)?месяца';
  static const _weeks = '$_dow(?:$_sep(?:(?:в|во|по)\\s+)?$_dow)*';
  static const _end = r'(?![а-яa-z0-9_])';
  static final _head = RegExp(
    '(?<![а-яa-z0-9_])(?:$_off$_end|$_label|$_simple$_end|'
    '$_each\\s+(?=(?:$_num\\s+$_unit|$_unit|$_dow|$_set|$_md\\s+числ)$_end|$_md\\s+числ)|'
    'раз\\s+в\\s+(?=(?:$_num\\s+)?$_unit$_end)|по\\s+(?=(?:$_set|$_dow|$_monthHead)$_end)|$_monthHead$_end)',
  );
  static final _maybe = RegExp(
    r'повтор|кажд|ежеднев|еженедел|ежемесяч|ежегод|раз\s+в|через\s+день|по\s+',
    caseSensitive: false,
  );
  // Explicit but unsupported cardinalities/intervals must never fall back
  // to a lower-confidence model label such as «daily».
  static final _broken = RegExp(
    r'(?<![а-яa-z0-9])(?:кажд(?:ые|ый|ую|ое)\s+(?:[-–−]\d+|\d+[.,]\d+)|раз\s+в\s+полтора|по\s+(?:нечетным|четным)\s+(?:дням|числам))(?![а-я0-9])',
  );
  // Only definite, unfinished schedule clauses; «каждые две книги» is
  // a quantity in task text, not an incomplete recurrence.
  static final _incomplete = RegExp(
    '(?:^|[,;\\n])\\s*(?:(?:повтор(?:ение)?\\s*[:=]\\s*)?)(?:раз\\s+в|$_each)(?:\\s+$_num)?\\s*(?=[,;.!\\n]|\$)',
  );
  static final _question = RegExp(
    r'\?\s*$|^(?:скажи|расскажи|объясни|а что|что значит|как настроить)(?:\s|[,.;])',
  );
  static final _neg = RegExp(
    r'(?:^|[^а-я])(?:не(?:\s+надо|\s+нужно|\s+ставь|\s+включай|\s+добавляй|\s+хочу)?|либо|или)\s*[,;]?\s*$',
  );
  static final _unsafeTail = RegExp(
    r'^\s*[,;]?\s*(?:[:/–—]|\d+[.]\d+|[-+]\d|\d+(?:-го)?\s+(?:и|числ)|на\s+(?:пол|два|две|три|\d+)\s+(?:дня|недел|месяц)|[/–—]|-\s*[а-я]|если(?![а-я])|но\s+только|только(?![а-я])|либо|кроме|но\s+не|за\s+исключением|а\s+(?:не|в|еж|кажд)|и\s+(?:в\s+)?\d|[-–—]\s*\d|(?:с|до|по)\s+\d|в\s+\d|только\s+по|и\s+по\s|или(?![а-я]))',
  );
  static final _startPrefix = RegExp(
    '(?<![а-яa-z0-9])начиная\\s+с\\s+(${KeeperCalendar.datePattern}|завтрашнего дня|сегодняшнего дня)\\s*,?\\s*\$',
  );
  static final _parentField = RegExp(
    r'^\s*(?:дата|время|срок|дата задачи|время задачи)\s*:',
  );
  static final _transition = RegExp(r'^\s*(?:[,;\n]|[.!](?:\s|$))');
  static final _create = RegExp(
    r'^(?:(?:пожалуйста[, ]+)?(?:поставь|создай|добавь|запиши|запланируй)(?:\s+мне)?(?:\s+задачу\s*[:—-]?)?)$',
  );
  static final _literal = RegExp(
    r'(?<![а-яa-z0-9])(?:(?:название|заголовок|описание(?: задачи)?|примечание|заметка|заметки|комментарий|место|подзадач[аиу]|чек[- ]?лист)\s*[:—-]|(?:первая |вторая |третья )?подзадач[аиу]\s+|(?:^|[;\n])\s*\d+[.)]\s+)',
  );
  static final _next = RegExp(
    r'[,;\n]\s*(?=(?:повтор(?:ение|ы)?|(?:дата\s+)?(?:начало|начала|окончание|окончания|конец|конца)\s+повтора|время\s+повтора|название|заголовок|описание|примечание|заметка|комментарий|дата|время|категория|место|приоритет|энергия|напоминание|подзадач[аиу])\s*:)',
  );
  static String _mask(String source) {
    final codes = source.codeUnits.toList();
    int? closing;
    for (var i = 0; i < codes.length; i++) {
      final c = codes[i];
      if (closing != null) {
        codes[i] = 0xfffc;
        if (c == closing) closing = null;
      } else {
        if (c == 0xbb || c == 0x201d) {
          throw const FormatException('Уточните границы кавычек.');
        }
        closing = switch (c) {
          0xab => 0xbb,
          0x201c => 0x201d,
          0x22 => 0x22,
          _ => null,
        };
        if (closing != null) codes[i] = 0xfffc;
      }
    }
    if (closing != null) {
      throw const FormatException('Уточните границы кавычек.');
    }
    final s = String.fromCharCodes(codes).toLowerCase().replaceAll('ё', 'е');
    if (s.length != codes.length) {
      throw const FormatException('Уточните расписание.');
    }
    final units = s.codeUnits.toList();
    var end = 0;
    for (final m in _literal.allMatches(s)) {
      if (m.start < end) continue;
      end = _next.allMatches(s, m.end).firstOrNull?.start ?? s.length;
      units.fillRange(m.start, end, 0xfffc);
    }
    return String.fromCharCodes(units);
  }
}

final class _RepeatReader {
  _RepeatReader(this.s, this.now);
  final String s;
  final DateTime now;
  int i = 0;
  static RegExp rx(String p) => RegExp('(?:$p)${KeeperRepeatSpec._end}');
  Match? get(RegExp p) {
    final m = p.matchAsPrefix(s, i);
    if (m != null) i = m.end;
    return m;
  }

  static final _pre = RegExp(KeeperRepeatSpec._label);
  static final _explicitOff = rx(r'нет|никогда|отключен|выключен');
  static final _off = rx(KeeperRepeatSpec._off);
  static final _simple = rx(KeeperRepeatSpec._simple);
  static final _month = rx(
    '(?:по\\s+)?(${KeeperRepeatSpec._months})\\s+(?:числа|числам|число)\\s+(?:каждого\\s+)?месяца|каждого\\s+(${KeeperRepeatSpec._months})\\s+числа(?:\\s+(?:каждого\\s+)?месяца)?',
  );
  static final _day = rx(
    '(?:по|${KeeperRepeatSpec._each})\\s+(${KeeperRepeatSpec._set}|${KeeperRepeatSpec._weeks})',
  );
  static final _count = rx(
    '(?:${KeeperRepeatSpec._each}\\s+|раз\\s+в\\s+)(?:(${KeeperRepeatSpec._num})\\s+)?(${KeeperRepeatSpec._unit})',
  );
  static final _n = RegExp(r'\d+');
  static final _dow = rx(KeeperRepeatSpec._dow);
  static final _slot = rx(
    '${KeeperCalendar.timePattern}|${KeeperRussianTemporal.spokenClockPattern}',
  );
  static final _at = RegExp(r'\s*,?\s+(?:в|во)\s+');
  static final _more = RegExp(r'(?:\s*,\s*(?:и\s+)?|\s+и\s+)(?:(?:в|во)\s+)?');
  static final _bounds = RegExp(r'\s*,?\s+(начиная\s+с|с|до|по)\s+');
  static final _date = rx(
    '${KeeperCalendar.datePattern}|конца (?:этой )?недели|конца (?:этого )?месяца|завтрашнего дня|сегодняшнего дня|понедельника|вторника|среды|четверга|пятницы|субботы|воскресенья',
  );
  static final _filter = rx(
    '\\s*,?\\s+(?:в|во|по)\\s+(${KeeperRepeatSpec._set}|${KeeperRepeatSpec._weeks})',
  );
  static final _monthFilter = rx(
    '\\s*,?\\s+(?:по\\s+)?(${KeeperRepeatSpec._months})\\s+(?:числам|числа|число)(?:\\s+(?:каждого\\s+)?месяца)?',
  );
  // Explicit ordinal suffixes are enough to identify calendar days. Never
  // consume bare numbers ('каждые 2 месяца 1' could be a task quantity).
  static final _monthOrdinalFilter = rx(
    r'\s*,?\s+(?:по\s+)?(\d{1,2})-(?:го|е)(?:(?:\s*,\s*(?:и\s+)?|\s+и\s+)\d{1,2}-(?:го|е))+',
  );
  static final _inclusive = RegExp(r'\s+включительно(?![а-я])');
  static final _timeLooking = RegExp(
    r'^(?:\d|пол|четвер|без\s+|утр|вечер|ночь|обед|час|один|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять)',
  );
  Never fail([String msg = 'Уточните интервал, дни и время повтора.']) =>
      throw FormatException(msg);
  static List<int> _weekdays(String text) {
    if (text.startsWith('будн') || text.startsWith('рабоч')) {
      return [1, 2, 3, 4, 5];
    }
    if (text.startsWith('выходн')) return [6, 7];
    return {
      for (final m in _dow.allMatches(text))
        switch (m[0]!.substring(0, 2)) {
          'по' || 'пн' => 1,
          'вт' => 2,
          'ср' => 3,
          'че' || 'чт' => 4,
          'пя' || 'пт' => 5,
          'су' || 'сб' => 6,
          _ => 7,
        },
    }.toList()..sort();
  }

  List<int> _monthDays(String text) {
    final days = {
      for (final m in _n.allMatches(text)) int.parse(m[0]!),
    }.toList()..sort();
    if (days.isEmpty || days.first < 1 || days.last > 31) {
      fail('Числа месяца должны быть от 1 до 31.');
    }
    return days;
  }

  RecurrenceRule read() {
    final labelled = get(_pre) != null;
    if (get(_off) != null || (labelled && get(_explicitOff) != null)) {
      return const RecurrenceRule();
    }
    var type = RecurrenceType.custom, interval = 1;
    var unit = RecurrenceIntervalUnit.days;
    var weekdays = <int>[], monthDays = <int>[];
    final months = get(_month);
    if (months != null) {
      unit = RecurrenceIntervalUnit.months;
      monthDays = _monthDays(months[1] ?? months[2]!);
    } else {
      final weekly = get(_day);
      if (weekly != null) {
        weekdays = _weekdays(weekly[1]!);
        unit = RecurrenceIntervalUnit.weeks;
      } else {
        final simple = get(_simple);
        if (simple != null) {
          switch (simple[0]!) {
            case 'ежедневно':
              type = RecurrenceType.daily;
            case 'еженедельно':
              type = RecurrenceType.weekly;
              unit = RecurrenceIntervalUnit.weeks;
            case 'ежемесячно':
              type = RecurrenceType.monthly;
              unit = RecurrenceIntervalUnit.months;
            case 'ежегодно':
              type = RecurrenceType.yearly;
              unit = RecurrenceIntervalUnit.months;
            default:
              interval = 2;
          }
        } else {
          final count = get(_count);
          if (count == null) fail();
          final n = count[1];
          interval = n == null
              ? 1
              : int.tryParse(n) ?? KeeperRussianTemporal.number(n) ?? 0;
          if (interval < 1 || interval > 999) {
            fail('Интервал повтора должен быть от 1 до 999.');
          }
          final u = count[2]!;
          unit = u.startsWith('минут')
              ? RecurrenceIntervalUnit.minutes
              : u.startsWith('час')
              ? RecurrenceIntervalUnit.hours
              : u.startsWith('недел')
              ? RecurrenceIntervalUnit.weeks
              : u.startsWith('месяц') || u.startsWith('год') || u == 'лет'
              ? RecurrenceIntervalUnit.months
              : RecurrenceIntervalUnit.days;
          if (u.startsWith('год') || u == 'лет') {
            if (interval != 1) fail();
            type = RecurrenceType.yearly;
          } else if (interval == 1) {
            type = switch (unit) {
              RecurrenceIntervalUnit.days => RecurrenceType.daily,
              RecurrenceIntervalUnit.weeks => RecurrenceType.weekly,
              RecurrenceIntervalUnit.months => RecurrenceType.monthly,
              _ => RecurrenceType.custom,
            };
          }
        }
      }
    }
    DateTime? start, end;
    final times = <TimeOfDay>[];
    while (true) {
      final old = i;
      final wd = get(_filter);
      if (wd != null) {
        if (weekdays.isNotEmpty) fail();
        // A weekday-only monthly rule requires an ordinal weekday not
        // expressible by RecurrenceRule; do not silently schedule an anchor.
        if (unit == RecurrenceIntervalUnit.months) {
          fail('Уточните дни недели для месячного повтора.');
        }
        weekdays = _weekdays(wd[1]!);
        continue;
      }
      final md = get(_monthFilter);
      final ordinalList = md == null && unit == RecurrenceIntervalUnit.months
          ? get(_monthOrdinalFilter)
          : null;
      if (md != null || ordinalList != null) {
        if (monthDays.isNotEmpty) fail();
        if (unit == RecurrenceIntervalUnit.months &&
            type != RecurrenceType.yearly) {
          if (interval > 1 && (md?[0]?.contains('каждого месяца') ?? false)) {
            fail('Уточните: каждый месяц или заданный интервал месяцев?');
          }
          // Explicit monthly schedules all use the custom month stride.
          // Imported daily-filter rules remain supported by the scheduler.
          type = RecurrenceType.custom;
        } else if (unit != RecurrenceIntervalUnit.days || interval != 1) {
          fail('Такое сочетание интервала и чисел месяца требует уточнения.');
        }
        monthDays = _monthDays(md == null ? ordinalList![0]! : md[1]!);
        continue;
      }
      if (get(_at) != null) {
        final first = get(_slot);
        if (first == null) {
          if (_timeLooking.hasMatch(s.substring(i))) {
            fail('Укажите время повтора в формате ЧЧ:ММ.');
          }
          i = old;
          break;
        }
        if (unit.isElapsed || times.isNotEmpty) {
          fail('Уточните: интервал или фиксированное время?');
        }
        void add(Match m) {
          final t = KeeperCalendar.time(m[0]!);
          if (t == null) fail('Уточните время повтора, например 09:00.');
          if (s.substring(m.end).startsWith(':') ||
              RegExp(r'^\.\d').hasMatch(s.substring(m.end))) {
            fail('Уточните формат времени повтора.');
          }
          if (!times.contains(t)) times.add(t);
        }

        add(first);
        while (true) {
          final j = i;
          if (get(_more) == null) break;
          final more = get(_slot);
          if (more == null) {
            i = j;
            break;
          }
          add(more);
        }
        continue;
      }
      final bound = get(_bounds);
      if (bound != null) {
        final d = get(_date);
        if (d == null) {
          if (bound[1] != 'с' || _timeLooking.hasMatch(s.substring(i))) {
            fail('Уточните дату границы повтора.');
          }
          i = old;
          break;
        }
        final raw = switch (d[0]!) {
          'завтрашнего дня' => 'завтра',
          'сегодняшнего дня' => 'сегодня',
          'понедельника' => 'понедельник',
          'вторника' => 'вторник',
          'среды' => 'среду',
          'четверга' => 'четверг',
          'пятницы' => 'пятницу',
          'субботы' => 'субботу',
          'воскресенья' => 'воскресенье',
          final x => x,
        };
        final local = now.toLocal();
        final date = raw.startsWith('конца ')
            ? (bound[1] != 'до'
                  ? null
                  : raw.endsWith('недели')
                  ? DateTime(
                      local.year,
                      local.month,
                      local.day + 7 - local.weekday,
                    )
                  : DateTime(local.year, local.month + 1, 0))
            : KeeperCalendar.date(raw, anchor: now);
        if (date == null) fail('Уточните дату начала или окончания повтора.');
        if (bound[1] == 'с' || bound[1]!.startsWith('начиная')) {
          if (start != null) fail();
          start = date;
        } else {
          if (end != null) fail();
          end = DateTime(date.year, date.month, date.day, 23, 59, 59, 999, 999);
          get(_inclusive);
        }
        continue;
      }
      break;
    }
    final local = now.toLocal(),
        today = DateTime(local.year, local.month, local.day);
    if (end != null &&
        (end.isBefore(today) || (start != null && end.isBefore(start)))) {
      fail('Дата окончания повтора раньше начала.');
    }
    if (start != null && start.isBefore(today)) {
      fail('Проверьте прошедшую дату начала повтора.');
    }
    if (start != null) {
      for (final t in times) {
        final wall = DateTime(
          start.year,
          start.month,
          start.day,
          t.hour,
          t.minute,
        );
        if (wall.hour != t.hour || wall.minute != t.minute) {
          fail('Этого местного времени нет в дату начала повтора.');
        }
      }
    }
    return RecurrenceRule(
      type: type,
      interval: interval,
      intervalUnit: unit,
      selectedWeekdays: List.unmodifiable(weekdays),
      selectedMonthDays: List.unmodifiable(monthDays),
      timesOfDay: List.unmodifiable(
        times..sort(
          (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
        ),
      ),
      startDate: start,
      endDate: end,
      isEnabled: true,
    );
  }
}

/// Unambiguously labelled recurrence fields are independent of their order
/// relative to the cadence clause. They never become a task DATE/TIME slot.
final class _RepeatFields {
  _RepeatFields(this.input, this.start, this.end, this.times, this.found);
  final String input;
  final DateTime? start, end;
  final List<TimeOfDay> times;
  final bool found;
  static final _field = RegExp(
    r'(^|[,;\n])\s*((?:дата\s+)?(?:начало|начала|окончание|окончания|конец|конца)\s+повтора|время\s+повтора)\s*[:=]\s*',
  );
  static final _timeList = RegExp(
    r'^\s*\d{1,2}:\d{2}(?:(?:\s*,\s*(?:и\s+)?|\s+и\s+)(?:в\s+)?\d{1,2}:\d{2})*',
  );
  static final _t = RegExp(r'\d{1,2}:\d{2}');
  static final _unfinishedTime = RegExp(
    r'^\s*,\s*(?:и\s+)?(?:в\s+)?\d+(?:\s*[,;.!]|\s*\$|:)',
  );
  static final _endOfField = RegExp(r'^\s*(?:[,;\n]|[.!](?:\s*$)|$)');
  static Never _bad() => throw const FormatException(
    'Уточните начало, окончание или время повтора отдельными полями.',
  );
  static _RepeatFields take(String source, String mask, DateTime now) {
    var rest = source;
    final spans = <({int start, int end})>[];
    DateTime? start, end;
    final times = <TimeOfDay>[];
    for (final m in _field.allMatches(mask)) {
      if (spans.isNotEmpty && m.start < spans.last.end) continue;
      final tail = mask.substring(m.end);
      if (m[2]!.startsWith('время')) {
        final values = _timeList.firstMatch(tail);
        if (values == null ||
            times.isNotEmpty ||
            !_endOfField.hasMatch(tail.substring(values.end)) ||
            _unfinishedTime.hasMatch(tail.substring(values.end))) {
          _bad();
        }
        for (final v in _t.allMatches(values[0]!)) {
          final t = KeeperCalendar.time(v[0]!);
          if (t == null || times.contains(t)) _bad();
          times.add(t);
        }
        spans.add((start: m.start, end: m.end + values.end));
      } else {
        final value = RegExp(
          '^(?:${KeeperCalendar.datePattern})(?:\\s+включительно)?',
        ).firstMatch(tail);
        if (value == null || !_endOfField.hasMatch(tail.substring(value.end))) {
          _bad();
        }
        final date = KeeperCalendar.date(
          value[0]!.replaceFirst(RegExp(r'\s+включительно$'), ''),
          anchor: now,
        );
        if (date == null) _bad();
        if (m[2]!.contains('начал')) {
          if (start != null) _bad();
          start = date;
        } else {
          if (end != null) _bad();
          end = DateTime(date.year, date.month, date.day, 23, 59, 59, 999, 999);
        }
        spans.add((start: m.start, end: m.end + value.end));
      }
    }
    // Remove only explicitly labelled full spans. Preserve delimiters of the
    // other fields, including literal text and quoted descriptions.
    for (final span in spans.reversed) {
      rest = rest.replaceRange(span.start, span.end, '');
    }
    if (spans.isNotEmpty) {
      rest = rest.replaceFirst(RegExp(r'^\s*[,;]\s*'), '').trim();
    }
    return _RepeatFields(rest, start, end, times, spans.isNotEmpty);
  }

  RecurrenceRule apply(RecurrenceRule r, DateTime? prefix, DateTime now) {
    if (!found && prefix == null) return r;
    if (!r.isEnabled ||
        (r.startDate != null && (start != null || prefix != null)) ||
        (start != null && prefix != null) ||
        (r.endDate != null && end != null) ||
        (times.isNotEmpty &&
            (r.timesOfDay.isNotEmpty || r.intervalUnit.isElapsed))) {
      _bad();
    }
    final a = r.startDate ?? start ?? prefix;
    final b = r.endDate ?? end;
    final ts = times.isEmpty ? r.timesOfDay : times;
    final local = now.toLocal(),
        today = DateTime(local.year, local.month, local.day);
    if ((a != null && a.isBefore(today)) ||
        (b != null && (b.isBefore(today) || (a != null && b.isBefore(a))))) {
      _bad();
    }
    if (a != null) {
      for (final t in ts) {
        final wall = DateTime(a.year, a.month, a.day, t.hour, t.minute);
        if (wall.hour != t.hour || wall.minute != t.minute) _bad();
      }
    }
    return r.copyWith(
      startDate: a,
      endDate: b,
      timesOfDay: [...ts]
        ..sort(
          (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
        ),
    );
  }
}

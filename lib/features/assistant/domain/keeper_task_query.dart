import 'package:qdone/features/assistant/domain/keeper_calendar.dart';
import 'package:qdone/features/assistant/domain/keeper_russian_temporal.dart';

/// QDone-owned read request, not a model prediction or a task command.
/// Both date bounds are inclusive local civil days. No durations are inferred.
enum KeeperTaskQueryKind { schedule, overdue }

final class KeeperTaskQuery {
  const KeeperTaskQuery._({
    required this.kind,
    required this.countOnly,
    this.from,
    this.to,
  });

  final KeeperTaskQueryKind kind;
  final bool countOnly;
  final DateTime? from;
  final DateTime? to;

  /// A bounded date interval prevents minute-level recurring tasks from
  /// creating arbitrarily large chat results.
  static const maxCalendarDays = 31;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _plus(DateTime d, int n) =>
      DateTime(d.year, d.month, d.day + n);

  static final _overdue = RegExp(
    r'^(?:(?:покажи(?:те)?|перечисли(?:те)?|выведи(?:те)?|какие|сколько|список) )?(?:(?:все|моих|мои|у меня) )?просроченн(?:ые|ых) (?:задачи|задач|дела|дел)(?: у меня)?$'
    r'|^(?:что (?:у меня )?просрочено|(?:какие )?задачи(?: у меня)? просрочены|есть ли(?: у меня)? просроченные задачи)$',
  );
  static final _countPrefix = RegExp(
    r'^сколько(?: у меня)? (?:задач|дел)(?: у меня)?(?: (?:запланировано|назначено))?(?: |$)',
  );
  static final _subjectPrefix = RegExp(
    r'^(?:(?:покажи(?:те)?|перечисли(?:те)?|выведи(?:те)?|какие|список|есть ли) )?(?:(?:мои|мой|все|у меня) )?(?:задачи|дела|план(?: дня)?|список задач)(?: у меня)?(?: (?:запланированы|назначены))?(?: |$)',
  );
  static final _whatPrefix = RegExp(
    r'^что (?:у меня(?: запланировано| назначено)?|запланировано(?: у меня)?|назначено(?: у меня)?|мне (?:нужно|надо|предстоит) сделать)(?: |$)',
  );
  static final _planDefault = RegExp(
    r'^(?:(?:покажи(?:те)?|выведи(?:те)?|какой) )?(?:(?:мой|у меня) )?план(?: дня| на день)(?: у меня)?$',
  );
  static final _dateSyntax = RegExp(
    '^(?:вчера|${KeeperCalendar.datePattern})\$',
  );
  static final _month = RegExp(
    '^(${KeeperRussianTemporal.dayWordsPattern}) (${KeeperRussianTemporal.months.keys.join('|')})'
    r'(?: (\d{4})(?: года)?)?$',
  );
  static final _range = RegExp(r'^(?:с|со) (.+?) по (.+)$');
  static final _shortRange = RegExp(
    '^(?:(?:с|со) )?(${KeeperRussianTemporal.dayWordsPattern})'
    r'(?: по |\s*[–—-]\s*)'
    '(${KeeperRussianTemporal.dayWordsPattern}) (${KeeperRussianTemporal.months.keys.join('|')})'
    r'(?: (\d{4})(?: года)?)?$',
  );
  static final _dashRange = RegExp(r'^(.+?)\s+[–—-]\s+(.+)$');
  static final _nextDays = RegExp(
    '^(?:ближайшие|следующие) (${KeeperRussianTemporal.numberPattern}) (?:день|дня|дней)\$',
  );

  /// A nonmatching utterance is *not* a tool invocation. The original task
  /// proposal/correction flow remains responsible for creating drafts. A
  /// syntactically recognized but impossible date produces a read-only
  /// clarification rather than silently selecting some other date.
  static KeeperTaskQueryMatch? parse(
    String input, {
    required DateTime localNow,
  }) {
    if (input.length > 200) return null;
    final today = _day(localNow.toLocal());
    var s = input
        .toLowerCase()
        .replaceAll('ё', 'е')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'[?!\.]+$'), '')
        .trim();
    s = s.replaceFirst(RegExp(r'^пожалуйста,? '), '');
    s = s
        .replaceFirstMapped(
          RegExp(
            r'^(покажи(?:те)?|перечисли(?:те)?|выведи(?:те)?),? пожалуйста,? ',
          ),
          (m) => '${m[1]} ',
        )
        .trim();
    s = s.replaceFirst(RegExp(r',? пожалуйста$'), '').trim();
    if (_overdue.hasMatch(s)) {
      return KeeperTaskQueryMatch(
        query: KeeperTaskQuery._(
          kind: KeeperTaskQueryKind.overdue,
          countOnly: s.startsWith('сколько '),
        ),
      );
    }
    if (_planDefault.hasMatch(s)) {
      return _schedule(today, today, false);
    }
    final count = _countPrefix.firstMatch(s);
    final head =
        count ?? _subjectPrefix.firstMatch(s) ?? _whatPrefix.firstMatch(s);
    if (head == null) return null;
    // Do not accept just a bare subject or show-all: broad, unbounded requests
    // must not produce an unexpected database read.
    var tail = s.substring(head.end).trim();
    if (tail.isEmpty) return null;
    tail = tail.replaceFirst(RegExp(r'^на '), '');
    final only = count != null;
    if (tail == 'этой неделе' || tail == 'эту неделю' || tail == 'неделю') {
      final monday = _plus(today, DateTime.monday - today.weekday);
      return _schedule(monday, _plus(monday, 6), only);
    }
    if (tail == 'следующей неделе' ||
        tail == 'следующую неделю' ||
        tail == 'прошлой неделе' ||
        tail == 'прошлую неделю') {
      final offset = tail.startsWith('следующ') ? 7 : -7;
      final monday = _plus(today, DateTime.monday - today.weekday + offset);
      return _schedule(monday, _plus(monday, 6), only);
    }
    if (tail == 'выходные' ||
        tail == 'в выходные' ||
        tail == 'ближайшие выходные') {
      // Upcoming weekend, including today's Sunday when already in progress.
      final saturday = _plus(today, DateTime.saturday - today.weekday);
      return _schedule(saturday, _plus(saturday, 1), only);
    }
    final nextDays = _nextDays.firstMatch(tail);
    if (nextDays != null) {
      final n = KeeperRussianTemporal.number(nextDays[1]!);
      if (n == null || n < 1 || n > maxCalendarDays) return _tooBroad;
      return _schedule(today, _plus(today, n - 1), only);
    }
    final short = _shortRange.firstMatch(tail);
    if (short != null) {
      final year = int.tryParse(short[4] ?? '') ?? today.year;
      final month = KeeperRussianTemporal.months[short[3]]!;
      return _schedule(
        _validDay(year, month, KeeperRussianTemporal.ordinal(short[1]!) ?? 0),
        _validDay(year, month, KeeperRussianTemporal.ordinal(short[2]!) ?? 0),
        only,
      );
    }
    final range = _range.firstMatch(tail) ?? _dashRange.firstMatch(tail);
    if (range != null) {
      final a = range[1]!.trim();
      final b = range[2]!.trim();
      if (!_dateSyntax.hasMatch(a) || !_dateSyntax.hasMatch(b)) return null;
      return _schedule(_date(a, today), _date(b, today), only);
    }
    if (!_dateSyntax.hasMatch(tail)) return null;
    final when = _date(tail, today);
    return _schedule(when, when, only);
  }

  static KeeperTaskQueryMatch _schedule(
    DateTime? from,
    DateTime? to,
    bool countOnly,
  ) {
    if (from == null || to == null || from.isAfter(to)) {
      return const KeeperTaskQueryMatch(
        clarification:
            'Уточните даты: укажите существующий день и, если нужен период, дату начала не позже даты окончания. Для перехода через год укажите оба года.',
      );
    }
    // Civil days, not elapsed local durations: DST must not alter this bound.
    final days =
        DateTime.utc(
          to.year,
          to.month,
          to.day,
        ).difference(DateTime.utc(from.year, from.month, from.day)).inDays +
        1;
    if (days > maxCalendarDays) return _tooBroad;
    return KeeperTaskQueryMatch(
      query: KeeperTaskQuery._(
        kind: KeeperTaskQueryKind.schedule,
        countOnly: countOnly,
        from: from,
        to: to,
      ),
    );
  }

  static const _tooBroad = KeeperTaskQueryMatch(
    clarification:
        'Укажите период от 1 до 31 календарного дня, чтобы показать задачи без перегрузки.',
  );

  static DateTime? _date(String text, DateTime today) {
    // Unlike the create-task calendar, read-only queries may use past dates.
    // A yearless numeric/named date means this local calendar year only.
    if (text == 'вчера') return _plus(today, -1);
    final dm = RegExp(r'^(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?$').firstMatch(text);
    if (dm != null) {
      return _validDay(
        int.tryParse(dm[3] ?? '') ?? today.year,
        int.parse(dm[2]!),
        int.parse(dm[1]!),
      );
    }
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (iso != null) {
      return _validDay(
        int.parse(iso[1]!),
        int.parse(iso[2]!),
        int.parse(iso[3]!),
      );
    }
    final named = _month.firstMatch(text);
    if (named != null) {
      return _validDay(
        int.tryParse(named[3] ?? '') ?? today.year,
        KeeperRussianTemporal.months[named[2]]!,
        KeeperRussianTemporal.ordinal(named[1]!) ?? 0,
      );
    }
    final key = KeeperCalendar.dateKey(text, today);
    return key == null ? null : DateTime.tryParse(key);
  }

  static DateTime? _validDay(int y, int m, int d) {
    if (y < 1 || y > 9998 || m < 1 || m > 12 || d < 1 || d > 31) return null;
    final day = DateTime(y, m, d);
    return day.year == y && day.month == m && day.day == d ? day : null;
  }
}

/// Exactly one of [query] or [clarification]; both are read-only responses.
final class KeeperTaskQueryMatch {
  const KeeperTaskQueryMatch({this.query, this.clarification})
    : assert((query == null) != (clarification == null));
  final KeeperTaskQuery? query;
  final String? clarification;
}

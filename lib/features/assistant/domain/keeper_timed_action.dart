import 'keeper_calendar.dart';

/// Two unambiguous forms: complete infinitive action then date + clock, or the
/// reverse. Never supplies an intent, a missing time, or a permission.
final class KeeperTimedAction {
  const KeeperTimedAction._(this.source, this.title, this.day, this.clock);
  final String source, title, day, clock;

  static final _opener = RegExp(
    r'^\s*(?:(?:пожалуйста|давай)[ ,]+)?(?:поставь|создай|установи)(?:те)?\s+(?:мне\s+)?напоминание(?![а-яёa-z0-9_])\s*[:,—–-]?\s*(?=[а-яё0-9])',
    caseSensitive: false,
  );
  static final _clock = RegExp(KeeperCalendar.timePattern);
  static final _dateInsideTitle = RegExp(
    '(?<![а-яёa-z0-9])${KeeperCalendar.datePattern}(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _action = RegExp(
    r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?)\s+[а-яёa-z0-9]',
    caseSensitive: false,
  );
  static final _bad = RegExp(
    r'[?!;:"«»“”\r\n]|(?<![а-яё])(?:не|нет|если|может|возможно|наверное|например|или|либо|кроме|затем|предыдущую|эту|вместо|раньше|позже|сегодня|завтра|послезавтра|утром|вечером|потом|ежедневно|каждый|через|напоминани[а-яё]*|уведомлени[а-яё]*|подзадач[а-яё]*|приоритет|категория|энергия)(?![а-яё])',
    caseSensitive: false,
  );
  static final _schedule =
      '(?:на\\s+)?(${KeeperCalendar.datePattern})\\s*,?\\s+(?:в\\s+|к\\s+)?(${KeeperCalendar.timePattern})';
  static final _first = RegExp(
    '^$_schedule'
    r'(?:\s*[,—–-]\s*|\s+)(.+)$',
    caseSensitive: false,
  );
  static final _last = RegExp(
    r'^(.+?)(?:\s*[,—–-]\s*|\s+)'
    '$_schedule\$',
    caseSensitive: false,
  );

  /// Mask only the command head for *lead-time* parsing. Never give the
  /// masked string to the model. Invalid/ambiguous interval edits retain the
  /// standard parser's behavior if the remaining sentence is not absolute.
  static String? maskNominalHead(String source) {
    if (source.length > 360) return null;
    final m = _opener.firstMatch(source);
    if (m == null) return null;
    return ' ' * m.end + source.substring(m.end);
  }

  static KeeperTimedAction? parse(String source, DateTime now) {
    if (source.length > 360) return null;
    final h = _opener.firstMatch(source);
    if (h == null) return null;
    final body = source
        .substring(h.end)
        .trim()
        .replaceFirst(RegExp(r'[.]$'), '')
        .trimRight();
    // A concrete clock, not a duration, spoken guess, or alternative.
    if (_clock.allMatches(body).length != 1) return null;
    final a = _first.firstMatch(body), b = _last.firstMatch(body);
    if ((a == null) == (b == null)) return null;
    final title = (a?[3] ?? b![1]!).trim();
    final day = a?[1] ?? b![2]!, clock = a?[2] ?? b![3]!;
    if (title.length > 160 ||
        !_action.hasMatch(title) ||
        _bad.hasMatch(title) ||
        RegExp(r'[,./]').hasMatch(title) ||
        _dateInsideTitle.hasMatch(title)) {
      return null;
    }
    final dk = KeeperCalendar.dateKey(day, now),
        tk = KeeperCalendar.timeKey(clock);
    if (dk == null || tk == null) return null;
    final due = DateTime.tryParse('${dk}T$tk');
    if (due == null || !due.isAfter(now)) return null;
    return KeeperTimedAction._(source, title, day, clock);
  }

  static bool _isExact(String source, Object? item, String expected) {
    if (item is! Map) return false;
    final a = item['start'], b = item['end'];
    return a is int &&
        b is int &&
        a >= 0 &&
        b > a &&
        b <= source.length &&
        item['text'] == expected &&
        source.substring(a, b) == expected &&
        source.indexOf(expected) == a &&
        source.lastIndexOf(expected) == a;
  }

  /// Match every native span to this bounded request. Never repair missing
  /// evidence, relabel intent, or turn a correction into a new reminder.
  bool ground(Map<Object?, Object?> prediction) {
    if (prediction['intent'] != 'CREATE' ||
        prediction['decision'] != 'CREATE' ||
        prediction['authorization'] != 'NONE') {
      return false;
    }
    final spans = prediction['spans'];
    if (spans is! List || spans.length != 3 || spans.any((e) => e is! Map)) {
      return false;
    }
    final slots = {for (final s in spans.cast<Map>()) s['label']: s};
    return _isExact(source, slots['DATE'], day) &&
        _isExact(source, slots['TIME'], clock) &&
        _isExact(source, slots['TITLE'], title);
  }
}

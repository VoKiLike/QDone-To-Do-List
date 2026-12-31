import 'keeper_calendar.dart';

/// Source evidence is a bound on a proposal, not authority to save anything.
final class KeeperDraftRoute {
  static final _new = RegExp(
    r'^\s*(?:(?:пожалуйста|давай)[ ,]+)?(?:(?:добавь|запиши|создай|поставь)\s+(?:мне\s+)?(?:(?:новую|отдельную|ещ[её]\s+одну)\s+)?задачу|(?:новая|отдельная|ещ[её]\s+одна)\s+задача)(?:\s*[:—–-]\s*|\s+)',
    caseSensitive: false,
  );
  static String? newBody(String source) {
    final marker = _new.firstMatch(source);
    if (marker == null) return null;
    return source.substring(marker.end).trim();
  }

  // The *whole* utterance labels a quotation as an example. A quoted task
  // title, a quote inside a real reminder or «не забыть» is not this form.
  static final _exampleIntro = RegExp(
    r'^\s*(?:(?:вот |это )?пример(?: (?:голосовой |моей )?(?:команды|запроса|фразы|диктовки|сообщения))?|цитата|цитирую|например,? (?:если (?:я |кто-то )?(?:скажу|скажет|напишет)|фраза))\s*[:—–-]?\s*',
    caseSensitive: false,
  );
  static bool explicitExample(String source) {
    if (source.length > 2000) return false;
    final intro = _exampleIntro.firstMatch(source);
    if (intro == null) return false;
    final rest = source
        .substring(intro.end)
        .trim()
        .replaceFirst(RegExp(r'[.!?]$'), '')
        .trimRight();
    if (rest.length < 3) return false;
    final close = const {'«': '»', '“': '”', '"': '"'}[rest[0]];
    return close != null &&
        rest.indexOf(close, 1) == rest.length - 1 &&
        !RegExp(r'[«»“”"]').hasMatch(rest.substring(1, rest.length - 1));
  }

  static final _unsafe = RegExp(
    r'[«»"“”?!;\r\n]|(?<![а-яё])(?:не|нет|ни|если|либо|или|пожалуй|например|пример|цитата|вместо|вернее|ещ[её]|затем|сохрани|сохранить|подтверди|удали|отмени|замени|исправь|перенеси|эту|ту|предыдущую|подзадач[а-яё]*|задач[а-яё]*)(?![а-яё])',
    caseSensitive: false,
  );

  static bool ordinaryHeads(Map<Object?, Object?> result) =>
      const {'CREATE', 'UPDATE'}.contains(result['intent']) &&
      const {'CREATE', 'CORRECT'}.contains(result['decision']) &&
      result['authorization'] == 'NONE';

  static final _temporalInTitle = RegExp(
    '(?<![а-яёa-z0-9])(?:${KeeperCalendar.datePattern}|${KeeperCalendar.timePattern})(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  // Compact recognized action plus at most one date and one time. Don't lose
  // literal text, a second operation, an inherited value, or an extra field.
  static bool freshEvidence(
    String body,
    Map<Object?, Object?> result,
    DateTime now, {
    bool Function(String)? imperative,
  }) {
    if (body.length > 200 ||
        _unsafe.hasMatch(body) ||
        result['intent'] != 'CREATE' ||
        result['decision'] != 'CREATE' ||
        result['authorization'] != 'NONE') {
      return false;
    }
    final spans = result['spans'];
    if (spans is! List || spans.isEmpty || spans.length > 3) return false;
    final labels = <String>{};
    var residual = body;
    for (final s in spans) {
      if (s is! Map ||
          s['label'] is! String ||
          !const {'TITLE', 'DATE', 'TIME'}.contains(s['label']) ||
          !labels.add(s['label'] as String)) {
        return false;
      }
      final a = s['start'], b = s['end'], t = s['text'];
      if (a is! int ||
          b is! int ||
          t is! String ||
          a < 0 ||
          a >= b ||
          b > body.length ||
          residual.substring(a, b) != t) {
        return false;
      }
      if (s['label'] == 'TITLE' &&
          (_temporalInTitle.hasMatch(t) ||
              !(RegExp(
                    r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?)(?=\s|$)',
                    caseSensitive: false,
                  ).hasMatch(t) ||
                  _verifiedImperativeTitle(t, imperative)) ||
              RegExp(
                r'[,.:]|\sи\s+[^\s]+(?:ть|ти|чь)(?=\s|$)',
                caseSensitive: false,
              ).hasMatch(t))) {
        return false;
      }
      if (s['label'] == 'DATE' && KeeperCalendar.dateKey(t, now) == null ||
          s['label'] == 'TIME' && KeeperCalendar.timeKey(t) == null) {
        return false;
      }
      residual = residual.replaceRange(a, b, ' ' * (b - a));
    }
    return labels.contains('TITLE') &&
        RegExp(
          r'^(?:\s|[,.]|(?:в|во|к|на)(?![а-яё]))*$',
          caseSensitive: false,
        ).hasMatch(residual);
  }

  // Alternate evidence only for explicit fresh slang cues. Require one
  // literal imperative plus object, no clause/alternative/multiple actions.
  static bool _verifiedImperativeTitle(
    String title,
    bool Function(String)? attested,
  ) {
    if (attested == null ||
        title.length > 110 ||
        RegExp(
          r'[^а-яёa-z0-9 -]|(?<![а-яё])(?:и|а|но|потом|что|как|чтобы|почему|ли|сделай|попроси|представь|скажи|покажи|выполни|открой|закрой|измени|вернись|сбрось|откати|очисти|удалить|удали|редактируй|уже|старую|задачу|черновик)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(title)) {
      return false;
    }
    final m = RegExp(
      r'^([а-яё]{2,40})\s+[а-яёa-z0-9]',
      caseSensitive: false,
    ).firstMatch(title);
    return m != null && attested(m[1]!.toLowerCase());
  }

  static final _oneField = RegExp(
    r'^\s*(?:(?:пожалуйста)[ ,]+)?(?:поменяй|измени|переставь|сдвинь|перенеси)(?:те)?\s+(дату|время)(?:\s+(?:этой задачи|этого черновика))?\s+на\s+([^,;:?!«»"\r\n]+|[0-9]{1,2}:[0-9]{2})[.!]?\s*$',
    caseSensitive: false,
  );
  static ({String? day, String? clock, String? rawDay, String? rawClock})?
  namedSchedule(String source, DateTime now, DateTime? previous) {
    if (source.length > 150) return null;
    final m = _oneField.firstMatch(source);
    if (m == null) return null;
    final operand = m[2]!.trimRight().replaceFirst(RegExp(r'[.!]$'), '');
    if (m[1]!.toLowerCase() == 'дату') {
      final day = KeeperCalendar.dateKey(operand, now, previous: previous);
      return day == null
          ? null
          : (day: day, clock: null, rawDay: operand, rawClock: null);
    }
    final clock = KeeperCalendar.timeKey(operand);
    return clock == null
        ? null
        : (day: null, clock: clock, rawDay: null, rawClock: operand);
  }

  static bool mentionsScheduleEdit(String source) => _oneField.hasMatch(source);

  // The slot must exactly identify the *one* operand in the actual text.
  // Never discard other network predictions to make an edit fit.
  static bool matchesOperand(
    String source,
    Object? spans,
    String label,
    String operand, {
    int? start,
  }) {
    if (spans is! List || spans.length != 1) return false;
    final s = spans.single;
    if (s is! Map || s['label'] != label || s['text'] != operand) return false;
    final a = s['start'], b = s['end'];
    if (a is! int ||
        b is! int ||
        a < 0 ||
        b <= a ||
        b > source.length ||
        (start != null && a != start)) {
      return false;
    }
    return source.substring(a, b) == operand &&
        (start != null || source.lastIndexOf(operand) == a);
  }
}

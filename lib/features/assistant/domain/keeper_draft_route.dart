/// Source evidence is a bound on a proposal, not authority to save anything.
final class KeeperDraftRoute {
  static final _new = RegExp(
    r'^\s*(?:(?:пожалуйста|давай)[ ,]+)?(?:(?:добавь|запиши|создай|поставь)\s+(?:мне\s+)?(?:новую|отдельную|ещ[её]\s+одну)\s+задачу|(?:новая|отдельная|ещ[её]\s+одна)\s+задача)(?:\s*[:—–-]\s*|\s+)',
    caseSensitive: false,
  );
  static String? newBody(String source) {
    final marker = _new.firstMatch(source);
    if (marker == null) return null;
    return source.substring(marker.end).trim();
  }

  static final _unsafe = RegExp(
    r'[«»"“”?!;\r\n]|(?<![а-яё])(?:не|нет|ни|если|либо|или|пожалуй|например|пример|цитата|вместо|вернее|ещ[её]|затем|сохрани|сохранить|подтверди|удали|отмени|замени|исправь|перенеси|эту|ту|предыдущую|подзадач[а-яё]*|задач[а-яё]*)(?![а-яё])',
    caseSensitive: false,
  );

  static bool ordinaryHeads(Map<Object?, Object?> result) =>
      const {'CREATE', 'UPDATE'}.contains(result['intent']) &&
      const {'CREATE', 'CORRECT'}.contains(result['decision']) &&
      result['authorization'] == 'NONE';

  // Compact recognized action plus at most one date and one time. Don't lose
  // literal text, a second operation, an inherited value, or an extra field.
  static bool freshEvidence(String body, Map<Object?, Object?> result) {
    if (body.length > 200 ||
        _unsafe.hasMatch(body) ||
        result['intent'] != 'CREATE' ||
        result['decision'] != 'CREATE' ||
        result['authorization'] != 'NONE')
      return false;
    final spans = result['spans'];
    if (spans is! List || spans.isEmpty || spans.length > 3) return false;
    final labels = <String>{};
    var residual = body;
    for (final s in spans) {
      if (s is! Map ||
          s['label'] is! String ||
          !const {'TITLE', 'DATE', 'TIME'}.contains(s['label']) ||
          !labels.add(s['label'] as String))
        return false;
      final a = s['start'], b = s['end'], t = s['text'];
      if (a is! int ||
          b is! int ||
          t is! String ||
          a < 0 ||
          a >= b ||
          b > body.length ||
          residual.substring(a, b) != t)
        return false;
      if (s['label'] == 'TITLE' &&
          (!RegExp(
                r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?)(?=\s|$)',
                caseSensitive: false,
              ).hasMatch(t) ||
              RegExp(
                r'[,.:]|\sи\s+[^\s]+(?:ть|ти|чь)(?=\s|$)',
                caseSensitive: false,
              ).hasMatch(t)))
        return false;
      residual = residual.replaceRange(a, b, ' ' * (b - a));
    }
    return labels.contains('TITLE') &&
        RegExp(
          r'^(?:\s|[,.]|(?:в|во|к|на)(?![а-яё]))*$',
          caseSensitive: false,
        ).hasMatch(residual);
  }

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
        (start != null && a != start))
      return false;
    return source.substring(a, b) == operand &&
        (start != null || source.lastIndexOf(operand) == a);
  }
}

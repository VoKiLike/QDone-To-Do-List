/// Single, explicit checklist edit on a current, unsaved draft.
/// This grammar has no task identifier, database access or authorization role.
/// The caller must enforce UPDATE + CORRECT and current draft eligibility.
enum KeeperStepEditKind { add, remove, replace }

final class KeeperExplicitStepEdit {
  const KeeperExplicitStepEdit._(
    this.kind,
    this.before,
    this.after,
    this.ranges,
  );

  final KeeperStepEditKind kind;
  final String? before, after;
  final List<({int start, int end})> ranges;

  static final _head = RegExp(
    r'^(?:(?:пожалуйста)[, ]+)?(добавь|допиши|включи|убери|удали|вычеркни|исключи|замени)(?:\s+ещ[её])?\s+(?:подзадачу|подпункт|пункт|шаг)(?![а-яёa-z0-9])(?:\s+ещ[её](?![а-яёa-z0-9]))?\s*:?\s*',
    caseSensitive: false,
  );
  static final _instead = RegExp(
    r'^(?:вместо)\s+(?:(?:подзадачи|подпункта|пункта|шага)\s+)?',
    caseSensitive: false,
  );
  static final _wordBoundary = RegExp(
    r'(?<![а-яёa-z0-9])(?:не|нет|или|либо|сохрани(?:ть)?|подтверди(?:ть)?|отмени(?:ть)?|перенеси|исправь|добавь|допиши|включи|убери|удали|вычеркни|исключи|замени|подзадач[аиу]|подпункт|(?:дата|время|категория|приоритет|повтор|напоминание|название|заголовок|описание|примечание|заметка|комментарий)\s*:|и\s+(?:ещ[её]|вторую|третью|другую|удали|добавь)|а\s+потом|также|затем)(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _reference = RegExp(
    r'^(?:их|его|ее|её|это|эту|этот|эти|ту|тот|их все|вс[её]|все пункты|все подзадачи|остальные|последнюю|последний|первую|первый|вторую|второй|третью|третий|четв[её]ртую|четв[её]ртый|[0-9]{1,2})$',
    caseSensitive: false,
  );

  /// Conservative recognition of an explicit edit request even when its
  /// operand is absent or invalid; never fall through to a different edit.
  static bool looksLike(String input) {
    final s = input.trimLeft();
    return _head.hasMatch(s) ||
        _instead.hasMatch(s) ||
        RegExp(
          r'^(?:добавь|допиши|включи|убери|удали|вычеркни|исключи|замени)\s+(?:ещ[её]\s*)?(?:подзадач[аиу]|подпункт|пункт|шаг)',
          caseSensitive: false,
        ).hasMatch(s);
  }

  static Never _ambiguous() => throw const FormatException(
    'Уточните один точный пункт текущего черновика и одно действие.',
  );

  static String _key(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'\s+'), ' ');

  static KeeperExplicitStepEdit? _single(String input) {
    if (!looksLike(input)) return null;
    // Source bounds are retained in UTF-16 for validating model spans.
    final start = input.length - input.trimLeft().length;
    final s = input.trim();
    if (s.length > 500 || RegExp(r'[\r\n?]').hasMatch(s)) _ambiguous();
    final h = _head.firstMatch(s), instead = _instead.firstMatch(s);
    if (h == null && instead == null) _ambiguous();
    final verb = h?[1]?.toLowerCase() ?? 'замени';
    final kind = switch (verb) {
      'добавь' || 'допиши' || 'включи' => KeeperStepEditKind.add,
      'убери' ||
      'удали' ||
      'вычеркни' ||
      'исключи' => KeeperStepEditKind.remove,
      _ => KeeperStepEditKind.replace,
    };
    final offset = (h ?? instead!).end;
    final body = s.substring(offset);
    if (kind == KeeperStepEditKind.replace) _ambiguous();
    final first = _operand(body, offset + start, allowEndPunctuation: true);
    return KeeperExplicitStepEdit._(
      kind,
      kind == KeeperStepEditKind.remove ? first.value : null,
      kind == KeeperStepEditKind.add ? first.value : null,
      [(start: first.start, end: first.end)],
    );
  }

  static ({String value, int start, int end}) _operand(
    String raw,
    int sourceOffset, {
    required bool allowEndPunctuation,
  }) {
    var text = raw.trim();
    final delta = raw.length - raw.trimLeft().length;
    var start = sourceOffset + delta;
    if (allowEndPunctuation && (text.endsWith('.') || text.endsWith('!'))) {
      text = text.substring(0, text.length - 1).trimRight();
    }
    if (text.isEmpty || text.length > 202) _ambiguous();
    final quoted =
        (text.startsWith('«') && text.endsWith('»')) ||
        (text.startsWith('"') && text.endsWith('"'));
    if (quoted) {
      final inner = text.substring(1, text.length - 1);
      start += 1 + inner.length - inner.trimLeft().length;
      text = inner.trim();
    }
    if (text.isEmpty ||
        text.length > 200 ||
        RegExp(r'[«»"\r\n?]').hasMatch(text) ||
        (!quoted && RegExp(r'[,;:]').hasMatch(text)) ||
        RegExp(
          r'^ещ[её](?=[а-яёa-z0-9])',
          caseSensitive: false,
        ).hasMatch(text) ||
        _wordBoundary.hasMatch(text) ||
        _reference.hasMatch(text) ||
        !RegExp(r'[а-яёa-z0-9]', caseSensitive: false).hasMatch(text)) {
      _ambiguous();
    }
    return (value: text, start: start, end: start + text.length);
  }

  /// Parse a single replacement delimiter outside literal quotes.
  static ({int at, int end}) _delimiter(String body, {required bool instead}) {
    final hits = <({int at, int end})>[];
    String? close;
    for (var i = 0; i < body.length; i++) {
      final c = body[i];
      if (close != null) {
        if (c == close) close = null;
        continue;
      }
      if (c == '«' || c == '"') {
        close = c == '«' ? '»' : '"';
        continue;
      }
      for (final separator in instead ? const [' — ', ' – '] : const [' на ']) {
        if (body.toLowerCase().startsWith(separator, i)) {
          hits.add((at: i, end: i + separator.length));
          i += separator.length - 1;
          break;
        }
      }
    }
    if (close != null || hits.length != 1) _ambiguous();
    return hits.single;
  }

  static KeeperExplicitStepEdit? parse(String input) {
    final s = input.trim();
    final h = _head.firstMatch(s), instead = _instead.firstMatch(s);
    if (h?[1]?.toLowerCase() != 'замени' && instead == null) {
      return _single(input);
    }
    if (s.length > 500 || RegExp(r'[\r\n?]').hasMatch(s)) _ambiguous();
    final start = input.length - input.trimLeft().length;
    final off = (h ?? instead!).end;
    final body = s.substring(off);
    final separator = _delimiter(body, instead: instead != null);
    final left = _operand(
      body.substring(0, separator.at),
      start + off,
      allowEndPunctuation: false,
    );
    final right = _operand(
      body.substring(separator.end),
      start + off + separator.end,
      allowEndPunctuation: true,
    );
    return KeeperExplicitStepEdit._(
      KeeperStepEditKind.replace,
      left.value,
      right.value,
      [
        (start: left.start, end: left.end),
        (start: right.start, end: right.end),
      ],
    );
  }

  /// Match the exact whole existing text, case/whitespace/ё-insensitively.
  /// No fuzzy text, plural/ordinal refs, competing matches, or duplicate adds.
  List<String> apply(List<String> previous) {
    final result = [...previous];
    final oldKey = before == null ? null : _key(before!);
    final newKey = after == null ? null : _key(after!);
    final matches = [
      for (var i = 0; i < result.length; i++)
        if (_key(result[i]) == oldKey) i,
    ];
    if (kind == KeeperStepEditKind.add) {
      if (result.length >= 24 || result.any((v) => _key(v) == newKey)) {
        _ambiguous();
      }
      result.add(after!);
    } else {
      if (matches.length != 1) _ambiguous();
      final i = matches.single;
      if (kind == KeeperStepEditKind.remove) {
        result.removeAt(i);
      } else {
        if (result.any((v) => _key(v) == newKey)) _ambiguous();
        result[i] = after!;
      }
    }
    return List.unmodifiable(result);
  }
}

import 'keeper_colloquial_cue.dart';

/// Masks text only for locating structural markers. Every offset is a UTF-16
/// offset into the original dictation; literal output is always sliced there.
String? keeperQuotedStructure(String source) {
  final units = source.codeUnits.toList();
  int? close;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (close != null) {
      units[i] = 0xfffc;
      if (c == close) close = null;
    } else {
      close = switch (c) {
        0xab => 0xbb,
        0x201c => 0x201d,
        0x22 => 0x22,
        _ => null,
      };
      if (close != null) {
        units[i] = 0xfffc;
      } else if (c == 0xbb || c == 0x201d) {
        return null;
      }
    }
  }
  return close == null ? String.fromCharCodes(units) : null;
}

final class KeeperSourceLocation {
  const KeeperSourceLocation._(this.start, this.end, this.text);
  final int start, end;
  final String text;

  static final _head = RegExp(
    r'(?:^|[,;\n]|[.!](?=\s))\s*место(?:\s*[:—–-]\s*|\s+)',
    caseSensitive: false,
  );
  static final _next = RegExp(
    r'[,;\n.]\s*(?=(?:(?:первая|вторая|третья|четв[её]ртая|пятая)\s+)?(?:подзадач[аи]|чек[- ]?лист|заголовок|название|описание|заметка|примечание|комментарий|дата|время|напоминание|повтор|приоритет|уровень энергии|расход энергии|энергия|категория|место)(?:\s*[:—–-]|\s+))',
    caseSensitive: false,
  );
  static KeeperSourceLocation? parse(String input) {
    final mask = keeperQuotedStructure(input);
    if (mask == null) return null;
    final heads = _head.allMatches(mask).toList();
    if (heads.isEmpty) return null;
    if (heads.length != 1) {
      throw const FormatException('Уточните одно место задачи.');
    }
    final h = heads.single;
    final tail = mask.substring(h.end);
    final next = _next.firstMatch(tail);
    final fieldLimit = h.end + (next?.start ?? tail.length);
    // Previous extraction may have masked all following checklist/note text.
    // Never claim that space as literal-place provenance or remove its slots.
    // A neighbouring literal field may already be blanked in this view.
    // Its unquoted separator is structural and is not part of the address.
    // Use the quote mask, not the original text, to fence literal punctuation.
    final bounded = mask
        .substring(h.end, fieldLimit)
        .replaceFirst(RegExp(r'[,;\s]+$'), '');
    final rawValue = input.substring(h.end, h.end + bounded.length);
    final end = h.end + rawValue.length;
    final value = rawValue.trimLeft();
    if (value.isEmpty ||
        value.length > 200 ||
        RegExp(
          r'(?<![а-яё])(?:или|либо|подзадача|напоминание|подзадачи|название|заголовок|дата|время|создай|поставь)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(mask.substring(h.end, end))) {
      throw const FormatException('Уточните место отдельно от других полей.');
    }
    return KeeperSourceLocation._(h.start, end, value);
  }

  String mask(String source) =>
      source.replaceRange(start, end, ' ' * (end - start));
}

/// Recover the wording of ONE source-bounded title, not a generic summary.
/// Called for validated CREATE only, after the schedule is independently read.
/// Returns null when no stronger candidate exists; leaves native behavior alone.
final class KeeperSourceTitle {
  /// Whole labeled, quoted title (including the label in the protected range).
  /// Unlike a comma-separated model span its literal payload can itself contain
  /// commas, timestamps and field labels. Never promote quotes in free prose.
  static ({String text, int start, int end})? quotedLabel(String input) {
    final marker = RegExp(
      r'(?:^|[,;\n]|[.](?=\s))\s*(?:название|заголовок)\s*:\s*',
      caseSensitive: false,
    );
    if (!marker.hasMatch(input)) return null;
    final shape = keeperQuotedStructure(input);
    if (shape == null) {
      throw const FormatException('Уточните границы названия в кавычках.');
    }
    final markers = marker.allMatches(shape).toList();
    if (markers.isEmpty) return null;
    final quoted = markers
        .where(
          (x) =>
              x.end < input.length &&
              const ['«', '“', '"'].contains(input[x.end]),
        )
        .toList();
    if (quoted.isEmpty) return null;
    if (markers.length != 1) {
      throw const FormatException('Уточните одно название задачи.');
    }
    final h = quoted.single;
    final close = switch (input[h.end]) {
      '«' => '»',
      '“' => '”',
      _ => '"',
    };
    final end = input.indexOf(close, h.end + 1);
    if (end < 0 ||
        (end + 1 < input.length &&
            !RegExp(r'^[\s.,;!?]').hasMatch(input.substring(end + 1)))) {
      throw const FormatException('Уточните границы названия в кавычках.');
    }
    final rest = input.substring(end + 1);
    if (rest.trim().isNotEmpty && !RegExp(r'^\s*[,.;!?\n]').hasMatch(rest)) {
      throw const FormatException('Отделите поля после названия.');
    }
    final value = input.substring(h.end + 1, end).trim();
    if (value.isEmpty || value.length > 200) {
      throw const FormatException('Укажите короткое название задачи.');
    }
    return (text: value, start: h.start, end: end + 1);
  }

  static final _command = RegExp(
    r'^(?:(?:пожалуйста|давай)[, ]+)?(?:поставь|создай|запиши|запланируй|добавь)(?:те)?\s+(?:мне\s+)?задачу\s*[:—–-]?\s+',
    caseSensitive: false,
  );
  static final _field = RegExp(
    r'(?:^|[,;\n]|[.!](?=\s))\s*(?:(?:первая|вторая|третья)\s+)?(?:дата|время|место|категория|повтор|приоритет|энергия|расход энергии|напоминание|описание|примечание|заметка|комментарий|подзадач[аи]|чек[- ]?лист)(?:\s*[:—–-]|\s+)',
    caseSensitive: false,
  );
  static final _meta = RegExp(
    r'(?<![а-яё])(?:сегодня|завтра|послезавтра|дата|время|место\s*:|заголовок|название|категория|описание|подзадач[аиу]|приоритет|энергия|напомни|повтор|задачу|через|примерно|поправка|либо|или|если|может|вернее|потом|хотя|отмени|не\s+(?:надо|нужно|знаю|создавай|сохраняй|добавляй))(?![а-яё])|\d+:\d\d|[?!;\n]',
    caseSensitive: false,
  );
  // A standalone creation verb is ambiguous in ordinary prose. It is
  // a wrapper only when the exact native title occupies the entire residual
  // source and begins with an action infinitive, or is explicitly separated.
  static final _bareCommand = RegExp(
    r'^(?:(?:пожалуйста|давай)[, ]+)?(?:поставь|создай|запиши|запланируй|добавь)(?:те)?(?:\s+мне)?(?:(\s*[:—–-]\s*)|\s+)',
    caseSensitive: false,
  );
  // Spoken task introductions are wrappers only when a separate native
  // TITLE exactly covers the meaningful action after the wrapper and
  // verified schedule. Do not strip such words from a literal/native title.
  static final _spokenCommand = RegExp(
    r'^(?:(?:пожалуйста|давай)[, ]+)?(?:у меня задача|мне нужно|мне надо|надо будет|нужно|надо|на повестке|задача|занеси|запланировать|запиши в задачи)(?:\s*[:—–-]\s*|\s+)',
    caseSensitive: false,
  );
  static final _action = RegExp(
    r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?)(?:\s|$)',
    caseSensitive: false,
  );

  /// Reassemble only adjacent, unambiguous native fragments of one title.
  /// Offsets refer to the unchanged UTF-16 view; masked source payloads,
  /// unrelated labels, punctuation, or a second action are not bridged.
  static String? joinNativeFragments(
    String source,
    List<Map> spans,
    List<String> titles,
  ) {
    final pieces = spans.where((span) => span['label'] == 'TITLE').toList()
      ..sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
    if (pieces.length != titles.length || pieces.length < 2) return null;
    final start = pieces.first['start'] as int;
    final end = pieces.last['end'] as int;
    if (start < 0 || end > source.length || end - start > 200) return null;
    for (var i = 0; i < pieces.length; i++) {
      final part = pieces[i];
      final a = part['start'] as int, b = part['end'] as int;
      if (a < 0 ||
          b <= a ||
          b > source.length ||
          source.substring(a, b) != part['text']) {
        return null;
      }
      if (i > 0) {
        final previous = pieces[i - 1]['end'] as int;
        if (a <= previous ||
            !RegExp(r'^[ \t]+$').hasMatch(source.substring(previous, a)) ||
            _action.hasMatch(source.substring(a, b))) {
          return null;
        }
      }
    }
    for (final span in spans) {
      if (span['label'] == 'TITLE') continue;
      if ((span['start'] as int) < end && (span['end'] as int) > start) {
        return null;
      }
    }
    final joined = source.substring(start, end);
    if (_meta.hasMatch(joined) || RegExp(r'[,.:;«»"“”\r\n]').hasMatch(joined)) {
      return null;
    }
    return joined;
  }

  /// Keep two explicitly coordinated actions as one literal title only when
  /// both are native TITLE fragments and share one source-proven date and
  /// clock. A comma/conjunction alone cannot establish one task; the rest of
  /// the utterance must be fully consumed by the two schedule spans and an
  /// optional task introduction. Never consume a second task or correction,
  /// infer a checklist, alter a date, or bridge an unrelated model label.
  static String? joinScheduledActions(String source, List<Map> spans) {
    final parts = spans.where((s) => s['label'] == 'TITLE').toList()
      ..sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
    final dates = spans.where((s) => s['label'] == 'DATE').toList();
    final times = spans.where((s) => s['label'] == 'TIME').toList();
    if (parts.length != 2 ||
        dates.length != 1 ||
        times.length != 1 ||
        spans.length != 4) {
      return null;
    }
    final a = parts.first['start'] as int, b = parts.first['end'] as int;
    final c = parts.last['start'] as int, d = parts.last['end'] as int;
    if (a < 0 ||
        a >= b ||
        b >= c ||
        c >= d ||
        d > source.length ||
        d - a > 160) {
      return null;
    }
    for (final span in spans) {
      final lo = span['start'] as int, hi = span['end'] as int;
      if (lo < 0 ||
          lo >= hi ||
          hi > source.length ||
          source.substring(lo, hi) != span['text']) {
        return null;
      }
    }

    final left = source.substring(a, b), right = source.substring(c, d);
    final gap = source.substring(b, c);
    final title = source.substring(a, d);
    final headAction = RegExp(
      r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?|йте|ите|ьте)(?=\s|$)',
      caseSensitive: false,
    );
    final connector = RegExp(
      r'^\s*(?:,\s*(?:и\s+)?|и\s+)\s*$',
      caseSensitive: false,
    );
    final attachedConnector = RegExp(r'(?:\s+и|,)\s*$', caseSensitive: false);
    if (!headAction.hasMatch(left) ||
        !_action.hasMatch(right) ||
        !(connector.hasMatch(gap) ||
            RegExp(r'^\s+$').hasMatch(gap) &&
                attachedConnector.hasMatch(left))) {
      return null;
    }
    if (_meta.hasMatch(title) ||
        RegExp(
          r'[.:;«»"“”\r\n\d]|(?<![а-яё])(?:не|нет|отдельно|ещё|еще|затем|задача|задачи|задач|перенеси|исправь|замени|удали|отмени)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(title)) {
      return null;
    }
    if (','.allMatches(title).length > 1) return null;

    // Mask precisely these four validated ranges. A second unparsed clock,
    // condition, title, explicit task count or negation necessarily remains.
    var residual = source;
    final ordered = [...spans]
      ..sort((x, y) => (y['start'] as int).compareTo(x['start'] as int));
    var previous = source.length;
    for (final span in ordered) {
      final lo = span['start'] as int, hi = span['end'] as int;
      if (hi > previous) return null;
      previous = lo;
      residual = residual.replaceRange(lo, hi, ' ' * (hi - lo));
    }
    // This gap was already proven to be only a coordinating delimiter.
    residual = residual.replaceRange(b, c, ' ' * (c - b));
    residual = residual.trimLeft();
    final command = _command.firstMatch(residual);
    if (command != null) residual = residual.substring(command.end);
    // Only structural schedule prepositions and ordinary delimiters remain.
    // No implicit second task or incomplete semantic source is discarded.
    if (!RegExp(
      r'^(?:\s|[,.]|(?:в|во|на|к)(?![а-яё]))*$',
      caseSensitive: false,
    ).hasMatch(residual)) {
      return null;
    }
    return title;
  }

  static String? recover(
    String parentInput, {
    required String? modelTitle,
    required String? date,
    required String? time,
  }) {
    var s = parentInput.trim();
    var mask = keeperQuotedStructure(s);
    if (mask == null || s.isEmpty || s.length > 4000) return null;
    final c = _command.firstMatch(mask);
    final commandEnd = c?.end ?? KeeperColloquialCue.bodyOffset(s);
    if (commandEnd != null) {
      s = s.substring(commandEnd);
      mask = mask.substring(commandEnd);
    }
    final tail = _field.firstMatch(mask);
    // Leading labeled fields may have a following title, but are never
    // guessed over: an explicit "Название:" belongs to its labeled grammar.
    if (tail != null && tail.start > 0) {
      s = s.substring(0, tail.start);
    }
    s = s.trim();
    // Recognized schedule at either edge only. Never remove digits or a
    // preposition on its own, approximate a clock, or strip from the middle.
    final values = [
      if (date?.trim().isNotEmpty == true) date!,
      if (time?.trim().isNotEmpty == true) time!,
    ];
    final edge = RegExp(r'^[\s,;.]+|[\s,;.]+$');
    ({String text, bool removed}) stripSchedule(String text) {
      var s = text;
      bool removed = false;
      for (var p = 0; p < 2; p++) {
        for (final v in values) {
          final pattern = RegExp.escape(v.trim()).replaceAll(' ', r'\s+');
          final lead = RegExp(
            '^(?:(?:на|во?|к|дата|время)\\s*:?\\s+)?(?:$pattern)(?![а-яёa-z0-9])[,;:.\\s]*',
            caseSensitive: false,
          );
          final end = RegExp(
            '(?:[,;]\\s*|\\s+)(?:(?:на|во?|к|дата|время)\\s*:?\\s+)?(?:$pattern)[.,;\\s]*\$',
            caseSensitive: false,
          );
          final shape = keeperQuotedStructure(s)!;
          final l = lead.firstMatch(shape), r = end.firstMatch(shape);
          if (l != null) {
            s = s.substring(l.end).trim();
            removed = true;
          } else if (r != null) {
            s = s.substring(0, r.start).trim();
            removed = true;
          }
        }
      }
      return (text: s, removed: removed);
    }

    final original = s;
    final result = stripSchedule(s);
    s = result.text;
    final removed = result.removed;
    // Confirm a bare wrapper before or after a recognized schedule, without
    // accepting fragments, ambiguous noun-only imperative titles, or
    // promoting quoted text. Return null deliberately: preserve native TITLE.
    if (c == null && modelTitle != null) {
      final native = modelTitle.trim();
      // The initial strip handles a date/time at either edge. A fully
      // source-proven introduction can follow the schedule as well.
      // A grounded action must not gain the speaker's address to Keeper.
      // Consume a *whole* spoken wrapper, never text inside the model span.
      final spoken = RegExp(
        r'^(?:(?:кипер|кип|слушай|кстати|так)[, ]+){0,2}(?:(?:пожалуйста|давай)[, ]+)?(?:мне (?:надо|нужно)|надо бы|нужно бы|надо|нужно|запиши(?: мне)?(?: задачу)?|добавь(?: мне)? задачу|поставь(?: мне)? задачу)\s*[:,—–-]?\s+',
        caseSensitive: false,
      );
      for (final residual in [original, s]) {
        final head = spoken.firstMatch(residual);
        if (head == null) continue;
        final body = stripSchedule(residual.substring(head.end).trim()).text
            .replaceFirst(
              RegExp(r'[, ]+пожалуйста[.!]?$', caseSensitive: false),
              '',
            )
            .replaceAll(edge, '');
        if (body == native &&
            _action.hasMatch(native) &&
            !_meta.hasMatch(native)) {
          return null; // Existing exact native TITLE wins over broader residual.
        }
      }
      for (final residual in [original, s]) {
        final commandMask = keeperQuotedStructure(residual);
        if (commandMask == null) continue;
        final introduction =
            _command.firstMatch(commandMask) ??
            _spokenCommand.firstMatch(commandMask);
        if (introduction == null) continue;
        final candidate = stripSchedule(
          residual.substring(introduction.end).trim(),
        ).text.replaceAll(edge, '');
        final shape = keeperQuotedStructure(candidate);
        if (shape != null &&
            !_meta.hasMatch(shape) &&
            (_action.hasMatch(candidate) || _command.hasMatch(commandMask)) &&
            candidate.toLowerCase() == native.toLowerCase()) {
          return null; // Preserve the model's exact, grounded title.
        }
      }
      for (final residual in [original, s]) {
        final commandMask = keeperQuotedStructure(residual);
        if (commandMask == null) continue;
        final command = _bareCommand.firstMatch(commandMask);
        if (command == null) continue;
        final body = residual.substring(command.end).trim();
        final candidate = stripSchedule(body).text.replaceAll(edge, '');
        final shape = keeperQuotedStructure(candidate);
        if (shape != null &&
            !_meta.hasMatch(shape) &&
            (command[1] != null || _action.hasMatch(candidate)) &&
            candidate.toLowerCase() == native.toLowerCase()) {
          return null;
        }
      }
    }
    if (!removed && c == null) return null;
    s = s.replaceAll(edge, '');
    if (s.isEmpty || s.length > 160) return null;
    final shape = keeperQuotedStructure(s);
    if (shape == null ||
        _meta.hasMatch(shape) ||
        RegExp(r'[.,:]').hasMatch(shape)) {
      return null;
    }
    final lower = s.toLowerCase(),
        native = modelTitle?.trim().toLowerCase() ?? '';
    // A native fragment is useful evidence only inside this same candidate.
    // Alternatively accept an explicit task command, or a time-first action
    // phrase headed by an infinitive, not unbounded prose/another request.
    final boundedNative =
        native.isNotEmpty &&
        RegExp(
          '(?<![а-яёa-z0-9])${RegExp.escape(native)}(?![а-яёa-z0-9])',
          caseSensitive: false,
        ).hasMatch(s);
    final action = _action.hasMatch(s);
    // If the native label spans the whole noun title *and* a validated
    // adjacent clock/day, the remaining exact source phrase is evidence too.
    // Do not turn arbitrary substrings or noun locations into a title.
    final coveredNative =
        removed &&
        native.isNotEmpty &&
        parentInput.toLowerCase().contains(native) &&
        RegExp(
          '(?<![а-яёa-z0-9])${RegExp.escape(lower)}(?![а-яёa-z0-9])',
          caseSensitive: false,
        ).hasMatch(native);
    if (!boundedNative && !coveredNative && !action && c == null) return null;
    if (lower == native) return null;
    return s;
  }
}

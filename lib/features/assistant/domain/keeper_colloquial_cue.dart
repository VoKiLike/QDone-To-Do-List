import 'keeper_draft_route.dart';

/// Small, authored RU cue lexicon. Never translate task content or derive
/// priority, time or recurrence from slang. Only a leading explicit task cue
/// can request one independent model opinion in a fresh conversation.
final class KeeperColloquialCue {
  const KeeperColloquialCue._(this.source, this.bodyStart);
  final String source;
  final int bodyStart;
  static const _prefix = 'Создай задачу ';
  String get body => source.substring(bodyStart);
  String get projected => '$_prefix$body';

  static final _head = RegExp(
    r'^\s*(?:(?:пожалуйста|давай)[ ,]+)?(?:'
    r'(?:закинь|кинь|забрось|добавь|запиши)\s+(?:мне\s+)?(?:таску|таск|задачку)|'
    r'(?:закинь|кинь|забрось|впиши)\s+(?:мне\s+)?в\s+(?:список\s+дел|план(?:ы)?|тудушку)|'
    r'(?:таска|задачка)\s*(?=[:—–])'
    r')(?:\s*[:—–]\s*|\s+)',
    caseSensitive: false,
  );
  // In addition to freshEvidence's controls, reject speech about an action
  // (rather than an instruction), and references to other records.
  static final _meta = RegExp(
    r'[«»“”"\x27;?!\r\n]|(?<![а-яё])(?:не|нет|ни|'
    r'если|либо|или|пример|цитата|вместо|вернее|может|возможно|'
    r'хотел|хотела|хочу|сказал|сказала|описание|название|место|'
    r'подзадач[а-яё]*|повтор[а-яё]*|напоминани[а-яё]*|напомни|'
    r'сохрани|сохранить|подтверди|удали|отмени|замени|исправь|перенеси|'
    r'архивируй|обнови|эту|ту|предыдущую)(?![а-яё])',
    caseSensitive: false,
  );

  static int? bodyOffset(String source) {
    if (source.length > 200) return null;
    final head = _head.firstMatch(source);
    if (head == null ||
        head.end == source.length ||
        _meta.hasMatch(source.substring(head.end))) {
      return null;
    }
    return head.end;
  }

  static KeeperColloquialCue? prepare(
    String source,
    Map<Object?, Object?> first,
  ) {
    if (source.length > 200 ||
        first['authorization'] != 'NONE' ||
        !const {
          'OTHER',
          'HELP',
          'CREATE',
          'UPDATE',
        }.contains(first['intent']) ||
        !const {'OTHER', 'CREATE', 'CORRECT'}.contains(first['decision'])) {
      return null;
    }
    final start = bodyOffset(source);
    if (start == null) return null;
    // Don't erase unexpected labels or retry over a malformed native result.
    final slots = first['spans'];
    if (slots is! List || slots.length > 12) return null;
    var nativeBodyTitle = false;
    for (final s in slots) {
      if (s is! Map || !const {'TITLE', 'DATE', 'TIME'}.contains(s['label'])) {
        return null;
      }
      final a = s['start'], b = s['end'], t = s['text'];
      if (a is! int ||
          b is! int ||
          t is! String ||
          a < 0 ||
          b <= a ||
          b > source.length ||
          source.substring(a, b) != t) {
        return null;
      }
      if (s['label'] == 'TITLE' && a >= start) nativeBodyTitle = true;
    }
    if (nativeBodyTitle &&
        first['intent'] == 'CREATE' &&
        first['decision'] == 'CREATE') {
      return null;
    }
    return KeeperColloquialCue._(source, start);
  }

  Future<Map<Object?, Object?>?> acceptWithMorphology(
    Map<Object?, Object?> second,
    DateTime now,
    Future<bool> Function(String) contains,
  ) async {
    final strict = accept(second, now);
    if (strict != null) return strict;
    String? word;
    final tentative = accept(
      second,
      now,
      imperative: (head) {
        word = head;
        return true;
      },
    );
    if (tentative == null || word == null) return null;
    return await contains(word!) ? tentative : null;
  }

  Map<Object?, Object?>? accept(
    Map<Object?, Object?> second,
    DateTime now, {
    bool Function(String)? imperative,
  }) {
    final slots = second['spans'];
    if (slots is! List || slots.isEmpty || slots.length > 3) return null;
    final bodySpans = <Map<Object?, Object?>>[];
    final original = <Map<Object?, Object?>>[];
    for (final s in slots) {
      if (s is! Map) return null;
      final a = s['start'], b = s['end'], t = s['text'];
      if (a is! int ||
          b is! int ||
          t is! String ||
          a < _prefix.length ||
          b <= a ||
          b > projected.length) {
        return null;
      }
      final ba = a - _prefix.length, bb = b - _prefix.length;
      final sa = bodyStart + ba, sb = bodyStart + bb;
      if (source.substring(sa, sb) != t) return null;
      bodySpans.add({...s, 'start': ba, 'end': bb});
      original.add({...s, 'start': sa, 'end': sb});
    }
    // Require a coherent CREATE/CREATE/NONE, one grounded complete action
    // and no omitted free words, conflicting dates, additional operations etc.
    if (!KeeperDraftRoute.freshEvidence(
      body,
      {...second, 'spans': bodySpans},
      now,
      imperative: imperative,
    )) {
      return null;
    }
    return {...second, 'spans': original};
  }
}

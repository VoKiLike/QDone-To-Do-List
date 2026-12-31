import 'package:qdone/features/tasks/domain/services/reminder_time_factory.dart';

import 'keeper_explicit_note.dart';
import 'keeper_russian_temporal.dart';

/// Explicit local state in spoken order (primary, then secondary).
/// Null at the call site means "not specified"; [] means explicitly off.
final class KeeperReminderSpec {
  KeeperReminderSpec(Iterable<int> values)
    : offsets = List.unmodifiable(values) {
    if (offsets.length > 2 ||
        offsets.any((x) => x < 0 || x > 525600) ||
        offsets.toSet().length != offsets.length) {
      throw const FormatException(
        'Укажите до двух разных напоминаний: от 0 до 525600 минут.',
      );
    }
  }

  final List<int> offsets;
  List<int> toJson() => offsets;
  factory KeeperReminderSpec.fromJson(Object? value) {
    if (value is! List || value.length > 2 || value.any((e) => e is! int)) {
      throw const FormatException('Некорректные интервалы напоминаний.');
    }
    return KeeperReminderSpec(value.cast<int>());
  }

  /// Decoder for legacy REMINDER model spans already persisted by QDone.
  static int? legacyMinutes(String? raw) {
    final s = (raw ?? '').toLowerCase().replaceAll('ё', 'е').trim();
    if (s == 'не напоминать' || s == 'без напоминания') return -1;
    if (s == 'в срок' || s == 'в момент задачи') return 0;
    final m = RegExp(
      r'^(?:за\s+)?(\d{1,6})\s*(мин(?:ут(?:у|ы)?)?|ч(?:ас(?:а|ов)?)?|д(?:ень|ня|ней))\.?$',
    ).firstMatch(s);
    if (m == null) return null;
    final n = int.parse(m[1]!);
    final u = m[2]!;
    final result =
        n *
        (u.startsWith('ч')
            ? 60
            : u.startsWith('д')
            ? 1440
            : 1);
    return result <= 525600 ? result : null;
  }

  /// Matches the regular task form. For a one-shot task, past lead times
  /// fall back to a still-future deadline and can coalesce. A repeat stores
  /// templates for the next occurrences, even if its seed is in the past.
  /// Pure calculation: never checks permission, posts alarms or writes tasks.
  List<DateTime> times({
    required DateTime due,
    required DateTime now,
    required bool recurring,
  }) {
    if (recurring) {
      return [for (final n in offsets) due.subtract(Duration(minutes: n))];
    }
    return {
      for (final n in offsets)
        ...buildDefaultReminderTimes(
          dueDateTime: due,
          enabled: true,
          defaultReminderMinutes: n,
          now: now,
        ),
    }.toList();
  }
}

enum _Kind { first, second, append, appendSecond, removeSecond, all }

typedef _Op = ({_Kind kind, List<int> offsets, int? previous});
typedef KeeperReminderSourceRange = ({int start, int end});

/// A source-backed patch. An explicit but undecidable request is rejected
/// atomically (FormatException); irrelevant text returns null. Do not recover
/// an offset from model logits after this parser has requested clarification.
final class KeeperReminderEdit {
  const KeeperReminderEdit._(this._ops, this.ranges);

  /// Only for a grounded, explicitly requested absolute reminder on a new card.
  factory KeeperReminderEdit.atDue() => const KeeperReminderEdit._([
    (kind: _Kind.all, offsets: [0], previous: null),
  ], []);
  final List<_Op> _ops;
  final List<KeeperReminderSourceRange> ranges;
  String mask(String source) {
    final s = source.codeUnits.toList();
    for (final r in ranges) {
      s.fillRange(r.start, r.end, 32);
    }
    return String.fromCharCodes(s);
  }

  KeeperReminderSpec apply(KeeperReminderSpec? prior) {
    var values = [...?prior?.offsets];
    // The spoken order of two explicitly named signals need not be ordinal.
    final ops = [..._ops]..sort((a, b) => a.kind.index.compareTo(b.kind.index));
    for (final op in ops) {
      final index = op.kind == _Kind.second ? 1 : 0;
      if (op.previous != null &&
          values.length > index &&
          values[index] != op.previous) {
        throw const FormatException(
          'Прежний интервал отличается. Уточните, какое напоминание изменить.',
        );
      }
      switch (op.kind) {
        case _Kind.all:
          values = [...op.offsets];
        case _Kind.first:
          values = [op.offsets.single, ...values.skip(1)];
        case _Kind.second:
          if (values.isEmpty) {
            throw const FormatException(
              'За сколько поставить первое напоминание?',
            );
          }
          values = [values.first, op.offsets.single];
        case _Kind.append:
        case _Kind.appendSecond:
          if (values.length == 2) {
            throw const FormatException(
              'Уже есть два напоминания. Уточните, какое заменить.',
            );
          }
          if (op.kind == _Kind.appendSecond && values.isEmpty) {
            throw const FormatException('Сначала укажите первое напоминание.');
          }
          values = [...values, op.offsets.single];
        case _Kind.removeSecond:
          if (prior == null && values.isEmpty) {
            throw const FormatException(
              'Уточните, какое первое напоминание оставить.',
            );
          }
          values = values.take(1).toList();
      }
    }
    return KeeperReminderSpec(values);
  }

  static Never _unclear() => throw const FormatException(
    'Уточните напоминания, например: «напомни за час и за 15 минут» или «без напоминаний».',
  );
  static const _noun =
      r'(?:напоминани(?:е|я|й|ю|ем|ями)|уведомлени(?:е|я|й|ю|ем|ями)|сигнал(?:а|ы|ов)?)';
  static const _ordinal =
      r'(?:первое|первый|первого|второе|второй|второго|дополнительное|дополнительный|ещ[её] одно|ещ[её] один)';
  static const _act =
      r'(?:поставь|поставить|добавь|установи|включи|выставь|сделай|измени|изменить|поменяй|перенеси|замени|оставь|убери|удали|отмени|отключи|выключи|сними)';
  static final _head = RegExp(
    '(?<![а-яёa-z0-9])(?:(?:не\\s+)?(?:надо\\s+|нужно\\s+)?(?:напомни(?:ть)?|напоминай|напоминать|предупреди|уведоми)(?![а-яё])|(?:(?:не\\s+)?(?:$_act|без|с)\\s+)?(?:только\\s+)?(?:(?:$_ordinal|два|двумя|оба|одно|один|еще)\\s+)?$_noun(?![а-яё]))',
    caseSensitive: false,
  );
  static final _literal = RegExp(
    r'(?<![а-яa-z0-9])(?:(?:название|заголовок|описание(?: задачи)?|примечание|заметка|заметки|комментарий|место|подзадач[аиу]|чек[- ]?лист)\s*[:—-]|(?:первая |вторая |третья )?подзадача\s+|(?:^|[;\n])\s*\d+[.)]\s+)',
    caseSensitive: false,
  );
  static final _continuation = RegExp(
    r'^\s*(?:(?:а|и|или|либо|но)\s+)?(?:за\s|в срок|в момент|не за\s|либо\s|или\s|ещ[её]\s+за\s|,?\d+\s*(?:мин|час|д[нень]))',
    caseSensitive: false,
  );
  static final _separators = RegExp(r'[;\n,]|[.!](?=\s+[^\d])');
  static String _normal(String t) => t
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  static bool _bare(String s) => RegExp(
    r'^(?:за |в срок(?:$| и |,)|в момент задачи(?:$| и |,))',
  ).hasMatch(s);
  static int? _offset(String source) {
    var t = source.trim().replaceFirst(
      RegExp(r'\s+до (?:срока|начала|события|задачи|дедлайна)$'),
      '',
    );
    if (const {
      'в срок',
      'в момент задачи',
      'в момент начала',
      'в момент события',
      'в момент наступления',
      'в назначенное время',
      'точно в срок',
    }.contains(t)) {
      return 0;
    }
    if (!t.startsWith('за ')) return null;
    t = t.substring(3);
    const simple = {
      'час': 60,
      'полчаса': 30,
      'полтора часа': 90,
      'четверть часа': 15,
      'минуту': 1,
      'день': 1440,
      'сутки': 1440,
      'неделю': 10080,
    };
    if (simple.containsKey(t)) return simple[t];
    final m = RegExp(
      r'^([0-9]{1,6}|[а-я]+(?: [а-я]+)?)\s*(мин(?:ут(?:у|ы|а)?)?|ч(?:ас(?:а|ов)?)?|д(?:ень|ня|ней)?|сут(?:ки|ок)|недел(?:ю|и|ь))\.?$',
    ).firstMatch(t);
    if (m == null) return null;
    final number = m[1]!;
    if (number == 'час' ||
        number.startsWith('ноль ') ||
        number.startsWith('нуль ')) {
      return null;
    }
    final n = int.tryParse(number) ?? KeeperRussianTemporal.number(number);
    if (n == null || n < 0) return null;
    final u = m[2]!,
        k = u.startsWith('ч')
            ? 60
            : u.startsWith('н')
            ? 10080
            : (u.startsWith('д') || u.startsWith('сут'))
            ? 1440
            : 1;
    return n * k <= 525600 ? n * k : null;
  }

  static List<int> _values(
    String raw, {
    bool explicitlyTwo = false,
    bool labelled = false,
  }) {
    // Without a second «за», «за час и 15 минут» could be one combined offset.
    // «за 30 и 10 минут»: a shared unit applies to two enumerated numbers.
    raw = raw.replaceFirst(
      RegExp(r'\s+до (?:срока|начала|события|задачи|дедлайна)$'),
      '',
    );
    final shared = RegExp(
      r'^за (\d{1,6}|[а-я]+(?: [а-я]+)?) и (?:за )?(\d{1,6}|[а-я]+(?: [а-я]+)?) (минут[ыуа]?|час(?:а|ов)?|дней|дня|недель|недели)$',
    ).firstMatch(raw);
    if (shared != null &&
        shared[1] != 'час' &&
        shared[2] != 'час' &&
        (int.tryParse(shared[1]!) != null ||
            KeeperRussianTemporal.number(shared[1]!) != null) &&
        (int.tryParse(shared[2]!) != null ||
            KeeperRussianTemporal.number(shared[2]!) != null)) {
      raw = 'за ${shared[1]} ${shared[3]} и за ${shared[2]} ${shared[3]}';
    }
    final parts = raw.split(
      RegExp(r'\s*,\s*(?:(?:и|а также)\s+)?|\s+(?:и|а также)\s+'),
    );
    if (parts.length > 2) _unclear();
    final list = <int>[];
    for (var i = 0; i < parts.length; i++) {
      final piece = parts[i]
          .replaceFirst(RegExp(r'^еще (?:раз )?'), '')
          .replaceFirst(
            i == 0
                ? RegExp(r'^первое\s*[:—–-]?\s+')
                : RegExp(r'^второе\s*[:—–-]?\s+'),
            '',
          );
      final n =
          _offset(piece) ??
          (i == 0 && labelled ? _offset('за $piece') : null) ??
          (i == 1 &&
                  (explicitlyTwo || parts[i].startsWith('еще ')) &&
                  !piece.startsWith('за ')
              ? _offset('за $piece')
              : null);
      if (n == null) _unclear();
      list.add(n);
    }
    KeeperReminderSpec(list);
    return list;
  }

  static _Op? _read(String raw, {required bool bare}) {
    final s = _normal(raw).replaceFirst(RegExp(r'[.!]+$'), '').trim();
    if (bare) {
      final v = _values(s);
      return (
        kind: v.length == 1 ? _Kind.first : _Kind.all,
        offsets: v,
        previous: null,
      );
    }
    final h = _head.matchAsPrefix(s);
    if (h == null) return null;
    final name = h[0]!;
    var body = s
        .substring(h.end)
        .trim()
        .replaceFirst(RegExp(r'^[:=—–-]\s*'), '')
        .replaceFirst(RegExp(r'^(?:мне|пожалуйста)\s+'), '')
        .trim();
    final twice = RegExp(r'^(?:дважды|два раза)\s*[:—–-]?\s*').firstMatch(body);
    if (twice != null) body = body.substring(twice.end);
    final second = RegExp(r'втор|дополнительн|еще (?:од|одн)').hasMatch(name);
    final first = RegExp(r'перв').hasMatch(name);
    if (RegExp(
      r'^(?:не\s+(?:надо\s+|нужно\s+)?(?:напоминай|напоминать|напомни)|без |убери |удали |отмени |отключи |выключи |сними )',
    ).hasMatch(name)) {
      if (body.isNotEmpty || first) _unclear();
      return (
        kind: second ? _Kind.removeSecond : _Kind.all,
        offsets: <int>[],
        previous: null,
      );
    }
    if (name.startsWith('не ')) _unclear();
    if (body.isEmpty && name == 'напомни') return null;
    if (const {
      'нет',
      'отключены',
      'отключи',
      'убери',
      'выключи',
      'выключены',
      'не нужны',
      'не нужно',
      'не надо',
      'отключено',
      'выключено',
      'не требуется',
      'не нужно напоминать',
      'без напоминаний',
    }.contains(body)) {
      if (first) _unclear();
      return (
        kind: second ? _Kind.removeSecond : _Kind.all,
        offsets: <int>[],
        previous: null,
      );
    }
    // «Напомни завтра купить хлеб» is a task, not a configurable lead time.
    if (RegExp(r'^(?:напомни|предупреди|уведоми)(?:ть)?$').hasMatch(name) &&
        !RegExp(
          r'^(?:за(?:\s|$)|в срок|точно в срок|в момент|в назначенное время|заранее|не за |только )',
        ).hasMatch(body)) {
      return null;
    }
    final expectsTwo =
        twice != null || RegExp(r'(?:^| )(?:два|двумя|оба) ').hasMatch(name);
    final fixed = RegExp(r'^не (за .+?),? а (за .+)$').firstMatch(body);
    if (fixed != null && _offset(fixed[1]!) == null) _unclear();
    final v = _values(
      (fixed?[2] ?? body).replaceFirst(RegExp(r'^только '), ''),
      explicitlyTwo: expectsTwo,
      labelled: RegExp(_noun).hasMatch(name),
    );
    if ((first || second) && v.length != 1) _unclear();
    if (expectsTwo && v.length != 2) _unclear();
    return (
      kind:
          (name.startsWith('добавь ') || name.startsWith('еще ')) &&
              v.length == 1 &&
              !first
          ? (second || name.contains('еще') ? _Kind.appendSecond : _Kind.append)
          : second
          ? _Kind.second
          : v.length == 2 ||
                name.contains('только') ||
                body.startsWith('только ')
          ? _Kind.all
          : _Kind.first,
      offsets: v,
      previous: fixed == null ? null : _offset(fixed[1]!),
    );
  }

  static bool _couldStart(String source) =>
      _head.hasMatch(source) || _bare(_normal(source));

  /// Use the same literal boundaries before accepting legacy model REMINDER
  /// evidence. A valid time span in a task title is not a request for an alarm.
  static bool protectedSpan(String source, int start, int end) {
    if (start < 0 ||
        end <= start ||
        end > source.length ||
        source.length > 4096) {
      return true;
    }
    try {
      final mask = _mask(source);
      if (mask == null || mask.substring(start, end).contains('\ufffc')) {
        return true;
      }
      // The signed NLU can label a duration («дописать отчёт за 15 минут»)
      // as a reminder. A native span is evidence, not authority to schedule.
      // Keep old, standalone «…, за 15 минут» and adjacent named signals.
      final span = _normal(mask.substring(start, end));
      if (_offset(span) != null ||
          KeeperReminderSpec.legacyMinutes(span) != null) {
        final before = mask.substring(0, start);
        final clauseStart = before.lastIndexOf(RegExp(r'[,;\n]')) + 1;
        final local = before.substring(clauseStart).trim();
        if (local.isEmpty ||
            RegExp(r'^за$', caseSensitive: false).hasMatch(local)) {
          return false;
        }
        final cue = _head.allMatches(local).lastOrNull;
        final after = cue == null ? null : _normal(local.substring(cue.end));
        return cue == null ||
            !RegExp(r'^[:—–-]?\s*(?:мне\s*)?(?:за\s*)?$').hasMatch(after!);
      }
      return false;
    } on FormatException {
      return true;
    }
  }

  static String? _mask(String source) {
    final units = source.codeUnits.toList();
    int? close;
    for (var i = 0; i < units.length; i++) {
      final c = units[i];
      if (close != null) {
        units[i] = 0xfffc;
        if (c == close) close = null;
        continue;
      }
      if (c == 0xbb || c == 0x201d) return null;
      close = switch (c) {
        0xab => 0xbb,
        0x201c => 0x201d,
        0x201e => 0x201c,
        0x22 => 0x22,
        _ => null,
      };
      if (close != null) units[i] = 0xfffc;
    }
    if (close != null) return null;
    if (source.contains(':')) {
      final note = KeeperExplicitNote.parse(source);
      if (note != null) units.fillRange(note.start, note.end, 0xfffc);
    }
    // A comma inside a named title/checklist is not a trusted instruction
    // boundary. A semicolon, newline, or the next explicit field marker is.
    final beforeLiterals = String.fromCharCodes(units);
    for (final lit in _literal.allMatches(beforeLiterals)) {
      final boundary = RegExp(
        r'[;\n]|,\s*(?=(?:время|дата|повтор|приоритет|энергия|напоминани[ея]|уведомлени[ея]|подзадач[аиу]|название|описание|место|категория)\s*:)',
        caseSensitive: false,
      ).firstMatch(beforeLiterals.substring(lit.end));
      final end = boundary == null ? units.length : lit.end + boundary.start;
      units.fillRange(lit.end, end, 0xfffc);
    }
    return String.fromCharCodes(units);
  }

  static KeeperReminderEdit? parse(String source) {
    // The full-chat pipeline already bounds input. Fast reject the common
    // case; avoid scanning other task fields and interpreting their literals.
    if (!_couldStart(source)) return null;
    final mask = _mask(source);
    if (mask == null) return null;
    final ops = <_Op>[], ranges = <KeeperReminderSourceRange>[];
    var start = 0;
    final ends = <int>[];
    var lastBoundary = 0;
    for (final sep in _separators.allMatches(mask)) {
      final left = mask.substring(lastBoundary, sep.start);
      if (sep[0] == ',' &&
          _continuation.hasMatch(mask.substring(sep.end)) &&
          (_head.hasMatch(left) || _bare(_normal(left)))) {
        continue;
      }
      ends.add(sep.start);
      lastBoundary = sep.end;
    }
    for (final end in [...ends, mask.length]) {
      final clause = mask.substring(start, end);
      // A general task opener («напомни завтра купить…») may precede the
      // actual settings command; do not let the former shadow the latter.
      final matches = _head.allMatches(clause).toList();
      // «Первое напоминание за час, второе — за 5 минут». Ellipsis
      // is grounded by a reminder in this same utterance, not a random
      // «второе» that might refer to a subtask or another calendar day.
      if (matches.isEmpty && ops.isNotEmpty && !_literal.hasMatch(clause)) {
        final short = RegExp(
          r'^\s*(?:(?:а|и)\s+)?(первое|второе)\s*[:—–-]?\s+(.+)$',
          caseSensitive: false,
        ).firstMatch(clause);
        if (short != null) {
          final op = _read('${short[1]} напоминание ${short[2]}', bare: false);
          if (op == null) _unclear();
          ops.add(op);
          ranges.add((start: start, end: end));
          start = end + 1;
          continue;
        }
      }
      for (final match in <RegExpMatch?>[
        ...matches,
        if (matches.isEmpty) null,
      ]) {
        final trimmed = clause.trim();
        final isBare =
            match == null &&
            _bare(_normal(trimmed)) &&
            (start == 0 &&
                end == mask.length &&
                (_offset(_normal(trimmed)) != null ||
                    trimmed.contains(RegExp(r'\sи\s|,'))));
        if ((match != null || isBare) && !_literal.hasMatch(clause)) {
          final marker = match?.start ?? clause.indexOf(trimmed);
          final prefix = clause.substring(0, marker).trim();
          final named =
              match != null &&
              !RegExp(
                r'^(?:напомни|предупреди|уведоми|не напоминай|без |поставь |добавь |установи |включи |измени |поменяй |перенеси |замени |оставь |убери |удали |отмени |отключи |выключи |сними |с )',
                caseSensitive: false,
              ).hasMatch(match[0]!);
          // «прочитать уведомление», «изучить второе напоминание»: title.
          // A named setting without a colon must begin a delimited clause.
          final setting =
              prefix.isEmpty ||
              RegExp(
                r'^(?:и|а|пожалуйста|а еще|а ещё|и еще|и ещё)$',
                caseSensitive: false,
              ).hasMatch(prefix) ||
              !named ||
              clause.substring(match.end).trimLeft().startsWith(':');
          if (setting) {
            if (RegExp(
                  r'(?:^|\s)(?:не (?:меняй|трогай|изменяй|добавляй|ставь|снимай|убирай|хочу|просил|просила|отключай|выключай)|если|хотя бы если|можно ли|стоит ли|как (?:добавить|убрать|изменить|указать|поставить|снять|настроить))(?:\s|$)',
                  caseSensitive: false,
                ).hasMatch(prefix) ||
                RegExp(
                  r'(?:^|\s)(?:не|не нужно|не надо|нельзя|как|как бы|или|либо|если|чтобы|почему|зачем|когда|можно ли|не забудь|слово|фраза|фразу|скажи|написать|напиши)$',
                  caseSensitive: false,
                ).hasMatch(prefix) ||
                trimmed.contains('?')) {
              _unclear();
            }
            final op = _read(clause.substring(marker), bare: isBare);
            if (op != null) {
              ops.add(op);
              ranges.add((start: start + marker, end: end));
              break;
            }
          }
        }
      }
      start = end + 1;
    }
    if (ops.isEmpty) return null;
    final kinds = ops.map((op) => op.kind).toSet();
    if (kinds.length != ops.length ||
        (ops.length > 1 && kinds.contains(_Kind.all)) ||
        (ops.length > 1 &&
            (kinds.contains(_Kind.append) ||
                kinds.contains(_Kind.appendSecond))) ||
        (kinds.contains(_Kind.second) && kinds.contains(_Kind.removeSecond))) {
      _unclear();
    }
    return KeeperReminderEdit._(
      List.unmodifiable(ops),
      List.unmodifiable(ranges),
    );
  }
}

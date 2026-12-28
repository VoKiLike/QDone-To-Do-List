import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

import 'keeper_explicit_note.dart';

/// App-owned, optional metadata, not new labels in the signed model ABI.
/// Recognise complete field clauses only. Free adjectives in a task title,
/// quoted text, descriptions and incomplete/negative changes are not settings.
final class KeeperTaskAttributes {
  const KeeperTaskAttributes._(this.input, this.priority, this.energy);
  final String input;
  final TaskPriority? priority;
  final EnergyLevel? energy;
  bool get found => priority != null || energy != null;

  static const _level =
      r'(?:низк(?:ий|ая|ое|ую|им|ой|ого)|средн(?:ий|яя|ее|юю|им|ей|его)|высок(?:ий|ая|ое|ую|им|ой|ого))';
  static const _energyField =
      r'(?:(?:уровень|уровнем|расход|расходом|затраты) энергии|по энергии|энерг(?:ия|ию|ией|ии)|энергозатраты)';
  static const _field = '(?:приоритет(?:ом|а)?|$_energyField)';
  static const _prefix =
      r'(?:(?:а также|а|и)\s+)?(?:(?:пожалуйста|мне нужно|мне надо|я хочу|давай)\s+)?(?:(?:поставь|поставить|установи|установить|измени|изменить|поменяй|поменять|сделай|сделать|задай|задать|выставь|выставить|укажи|указать)\s+)?(?:(?:пожалуйста)\s+)?(?:с\s+)?';
  static const _sep = r'(?:\s*[:=—–-]\s*|\s+)';
  static final _forward = RegExp(
    '^$_prefix($_field)$_sep(?:на\\s+)?(?:не\\s+($_level)\\s*,?\\s+а\\s+)?($_level)\$',
    caseSensitive: false,
  );
  static final _reverse = RegExp(
    '^$_prefix(?:не\\s+($_level)\\s*,?\\s+а\\s+)?($_level)\\s+($_field)\$',
    caseSensitive: false,
  );
  static final _proseEnergy = RegExp(
    r'^(?:(?:расход энергии|энергии (?:нужно|потребуется))\s*[:—–-]?\s*(мало|немного|много)|(?:нужно|потребуется)\s+(мало|немного|много)\s+(?:сил|энергии))$',
    caseSensitive: false,
  );
  static final _segment = RegExp(
    r'(?:(?<!\d),|,(?!\d)|[;\n])(?!\s*а\s+(?:низк|средн|высок))|[.!](?=\s)',
    caseSensitive: false,
  );
  static final _join = RegExp(
    r'(?:,\s*|\s+)(?:(?:и|а(?: также)?)\s+)?',
    caseSensitive: false,
  );
  static List<({bool priority, int level})>? _parts(String clause) {
    final one = _read(clause);
    if (one != null) return [one];
    // Exactly two fields may be dictated consecutively, even without commas.
    for (final m in _join.allMatches(clause)) {
      final left = _read(clause.substring(0, m.start));
      if (left == null) continue;
      final right = _read(clause.substring(m.end));
      if (right != null) return [left, right];
    }
    return null;
  }

  static final _suffix = RegExp(
    r'\s+(?=(?:с\s+(?:низк|средн|высок)[а-яё]*\s+приоритетом|приоритет\s+(?:низк|средн|высок)|расход энергии\s+(?:низк|средн|высок)|энергия\s+(?:низк|средн|высок)))',
    caseSensitive: false,
  );
  static final _literalStart = RegExp(
    r'^\s*(?:(?:название|заголовок|описание|примечание|место|подзадач[аиу]|чек[- ]?лист)\s*[:—-]|(?:первая |вторая |третья )?подзадача\s+|\d+[.)]\s+)',
    caseSensitive: false,
  );
  static final _fieldLike = RegExp(
    '^$_prefix(?:не\\s+)?(?:$_field(?=\\s|[:=—–-]|\$)|$_level\\s+$_field(?=\\s|[:=—–-]|\$))',
    caseSensitive: false,
  );
  static final _ambiguous = RegExp(
    r'(?:^|[^а-яё])(?:не надо|не нужно|не ставь|не меняй|не сохраняй|не добавляй|оставь как есть|или|либо)(?![а-яё])',
    caseSensitive: false,
  );

  // Sentence punctuation is only a field separator when one of the
  // adjacent clauses is clearly metadata. Periods in dates, decimals,
  // abbreviations and quoted/literal content remain part of the task.
  static Iterable<RegExpMatch> _boundaries(String mask) sync* {
    var start = 0;
    for (final m in _segment.allMatches(mask)) {
      if (m[0] == '.' || m[0] == '!') {
        final before = mask.substring(start, m.start).trim();
        final after = mask.substring(m.end).trimLeft();
        if (_literalStart.hasMatch(before) ||
            (m[0] == '.' &&
                RegExp(
                  r'(?:^|\s)(?:[а-яa-z]|ул|им|просп|проф|стр|мин|час|руб|коп)$',
                  caseSensitive: false,
                ).hasMatch(before))) {
          continue;
        }
        if (_parts(before) == null && !_fieldLike.hasMatch(after)) continue;
      }
      yield m;
      start = m.end;
    }
  }

  static final _namedField = RegExp(
    '(?<![а-яё])$_field(?![а-яё])',
    caseSensitive: false,
  );
  static final _politeOnly = RegExp(r'^пожалуйста[.!]?$', caseSensitive: false);

  static int _index(String s) => s.startsWith('низк')
      ? 0
      : s.startsWith('средн')
      ? 1
      : 2;
  static ({bool priority, int level})? _read(String s) {
    final t = s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final f = _forward.firstMatch(t), r = _reverse.firstMatch(t);
    if (f != null || r != null) {
      final name = f != null ? f[1]! : r![3]!;
      final level = f != null ? f[3]! : r![2]!;
      return (priority: name.startsWith('приоритет'), level: _index(level));
    }
    final e = _proseEnergy.firstMatch(t);
    if (e == null) return null;
    return (priority: false, level: (e[1] ?? e[2]) == 'много' ? 2 : 0);
  }

  /// Replace protected code units with non-whitespace sentinels. Both the
  /// original cursor positions and the literal/command boundary are retained.
  static String? _mask(String source) {
    final units = source.codeUnits.toList();
    int? close;
    for (var i = 0; i < units.length; i++) {
      final c = units[i];
      if (close != null) {
        units[i] = 0xfffc;
        if (c == close) close = null;
      } else {
        close = switch (c) {
          0x00ab => 0x00bb,
          0x201c => 0x201d,
          0x22 => 0x22,
          _ => null,
        };
        if (close != null) units[i] = 0xfffc;
        if (c == 0x00bb || c == 0x201d) return null;
      }
    }
    if (close != null) return null;
    try {
      final note = KeeperExplicitNote.parse(source);
      if (note != null) units.fillRange(note.start, note.end, 0xfffc);
    } on FormatException {
      return null;
    }
    return String.fromCharCodes(units);
  }

  static final _possible = RegExp(
    r'приоритет|энерг|(?:мало|немного|много)\s+сил',
    caseSensitive: false,
  );
  static bool protectedSpan(String source, int start, int end) {
    final mask = _mask(source);
    if (mask == null || mask.substring(start, end).contains('\uFFFC')) {
      return true;
    }
    final boundaries = _boundaries(mask).toList();
    final prior = boundaries.where((m) => m.end <= start).lastOrNull;
    final following = boundaries.where((m) => m.start >= end).firstOrNull;
    final clauseStart = prior?.end ?? 0;
    final clauseEnd = following?.start ?? mask.length;
    final clause = mask.substring(clauseStart, clauseEnd);
    if (_literalStart.hasMatch(clause)) return true;
    // PRIORITY has no way to represent ENERGY in the signed ABI. Do not
    // accept a high/low label from an energy clause, even if the spoken
    // energy value was not understood by the explicit metadata parser.
    final names = _namedField.allMatches(clause).toList();
    final relativeStart = start - clauseStart;
    final relativeEnd = end - clauseStart;
    final before = names.where((m) => m.start < relativeEnd).lastOrNull;
    final after = names.where((m) => m.start >= relativeEnd).firstOrNull;
    bool isEnergy(RegExpMatch m) =>
        !m[0]!.toLowerCase().startsWith('приоритет');
    if (after != null &&
        !isEnergy(after) &&
        RegExp(r'^\s+$').hasMatch(clause.substring(relativeEnd, after.start))) {
      return false;
    }
    if (before != null && isEnergy(before)) return true;
    // Reverse word order: «очень высокий расход энергии».
    if (after != null &&
        isEnergy(after) &&
        (before == null || before.end <= relativeStart) &&
        RegExp(r'^\s*$').hasMatch(clause.substring(relativeEnd, after.start))) {
      return true;
    }
    return false;
  }

  static KeeperTaskAttributes parse(String source) {
    final unchanged = KeeperTaskAttributes._(source, null, null);
    if (!_possible.hasMatch(source)) return unchanged;
    final mask = _mask(source);
    if (mask == null) return unchanged;
    final result = <bool, int>{}, remaining = StringBuffer();
    String? leadingPoliteness;
    var start = 0;
    for (final end in [..._boundaries(mask).map((m) => m.start), mask.length]) {
      final raw = mask.substring(start, end);
      final clause = raw.trim().replaceFirst(RegExp(r'[.!]+$'), '').trimRight();
      var prefixLength = 0;
      var parts = _parts(clause);
      if (parts == null &&
          _fieldLike.hasMatch(clause) &&
          !_literalStart.hasMatch(clause)) {
        // Do not let a single model span turn «не высокий» or an
        // alternative into a positive choice.
        if (RegExp(
          r'(?:^|\s)(?:не|или|либо)(?:\s|$)',
          caseSensitive: false,
        ).hasMatch(clause)) {
          throw const FormatException(
            'Уточните один итоговый приоритет или расход энергии.',
          );
        }
      }
      if (parts == null &&
          !_literalStart.hasMatch(clause) &&
          !raw.contains('\uFFFC')) {
        // Spoken trailing settings: only a complete named suffix, never a
        // quantity in the middle of prose such as «измерить расход энергии».
        for (final boundary in _suffix.allMatches(raw)) {
          final prefix = raw.substring(0, boundary.start).trimRight();
          if (prefix.isEmpty ||
              RegExp(r'(?:^|\s)не$', caseSensitive: false).hasMatch(prefix)) {
            continue;
          }
          final tail = raw
              .substring(boundary.end)
              .trim()
              .replaceFirst(RegExp(r'[.!]+$'), '')
              .trimRight();
          final trial = _parts(tail);
          if (trial != null) {
            prefixLength = boundary.start;
            parts = trial;
            break;
          }
        }
      }
      if (parts == null && start == 0 && _politeOnly.hasMatch(clause)) {
        // A dictation fragment «Пожалуйста, ...» does not become an
        // independent task when the rest is solely a settings command.
        leadingPoliteness = source.substring(start, end + 1);
      } else if (parts == null) {
        remaining.write(source.substring(start == 0 ? 0 : start - 1, end));
      } else {
        if (prefixLength > 0) {
          remaining.write(
            source.substring(start == 0 ? 0 : start - 1, start + prefixLength),
          );
        }
        for (final part in parts) {
          if (result.containsKey(part.priority)) {
            throw const FormatException(
              'Укажите одно значение для каждого параметра задачи.',
            );
          }
          result[part.priority] = part.level;
        }
      }
      start = end + 1;
    }
    if (result.isEmpty) return unchanged;
    if (_ambiguous.hasMatch(mask) || mask.contains('?')) {
      // Preserve the established explicit refusal handling. Never let the
      // positive attribute parser reinterpret a question or negative command.
      if (RegExp(
        r'не (?:сохраняй|трогай|меняй)|пока не|оставь как есть',
        caseSensitive: false,
      ).hasMatch(mask)) {
        return unchanged;
      }
      throw const FormatException('Уточните, какие параметры нужно изменить.');
    }
    var task = remaining.toString().trim().replaceFirst(
      RegExp(r'^[,;.!]\s*'),
      '',
    );
    if (task.isNotEmpty && leadingPoliteness != null) {
      task = '$leadingPoliteness $task';
    }
    return KeeperTaskAttributes._(
      task,
      result[true] == null ? null : TaskPriority.values[result[true]!],
      result[false] == null ? null : EnergyLevel.values[result[false]!],
    );
  }
}

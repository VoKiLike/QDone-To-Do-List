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
  static const _field =
      r'(?:приоритет(?:ом|а)?|(?:уровень|уровнем|расход|расходом|затраты) энергии|энерг(?:ия|ию|ией|ии)|энергозатраты)';
  static const _prefix =
      r'(?:(?:поставь|установи|измени|поменяй|сделай|задай|выставь|укажи)\s+)?(?:с\s+)?';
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
    r'[,;\n](?!\s*а\s+(?:низк|средн|высок))',
    caseSensitive: false,
  );
  static final _join = RegExp(
    r'\s+(?:(?:и|а также)\s+)?',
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
    final prior = _segment.allMatches(mask.substring(0, start)).lastOrNull;
    final clause = mask.substring(prior?.end ?? 0, end);
    return _literalStart.hasMatch(clause);
  }

  static KeeperTaskAttributes parse(String source) {
    final unchanged = KeeperTaskAttributes._(source, null, null);
    if (!_possible.hasMatch(source)) return unchanged;
    final mask = _mask(source);
    if (mask == null) return unchanged;
    final result = <bool, int>{}, remaining = StringBuffer();
    var start = 0;
    for (final end in [
      ..._segment.allMatches(mask).map((m) => m.start),
      mask.length,
    ]) {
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
      if (parts == null) {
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
    return KeeperTaskAttributes._(
      remaining.toString().trim().replaceFirst(RegExp(r'^[,;]\s*'), ''),
      result[true] == null ? null : TaskPriority.values[result[true]!],
      result[false] == null ? null : EnergyLevel.values[result[false]!],
    );
  }
}

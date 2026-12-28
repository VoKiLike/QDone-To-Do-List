import 'keeper_explicit_note.dart';
import 'keeper_explicit_steps.dart';
import 'keeper_source_title.dart';

/// App-owned extraction of one explicitly named task category, independent
/// of the model's CATEGORY slot. The result always refers to original UTF-16
/// offsets; callers should supply parent text with other payloads masked.
final class KeeperSourceCategory {
  static const _field =
      r'(?:название|заголовок|описание(?: задачи)?|подзадач[аиу]|чек[- ]?лист|заметка|примечание|комментарий|место|дата|время|напоминани[ея]|повтор(?:ение)?|приоритет|уровень энергии|расход энергии|энергия|категория|раздел)';
  static final _head = RegExp(
    r'(?:^|[,;\r\n]|[.!](?=\s))\s*(?:(категория|раздел)\s*[:=—–-]\s*|(категория)(?:[ \t]+|(?=$)))',
    caseSensitive: false,
  );
  static final _next = RegExp(
    '(?:[,;\\r\\n]|[.!](?=\\s))\\s*(?=(?:(?:первая|вторая|третья)\\s+)?$_field(?:\\s*[:=—–-]|\\s+))'
    '|\\s+(?=$_field\\s*[:=])',
    caseSensitive: false,
  );
  static final _competing = RegExp(
    r'(?<![а-яёa-z0-9])(?:или|либо|не|вместо|вернее|потом|создай|поставь|сохрани|отмени|измени|категория|раздел)(?![а-яёa-z0-9])|[,;!?\r\n]',
    caseSensitive: false,
  );
  static final _bareKnown = RegExp(
    r'^(?:работа|рабочая|рабочее|рабочий|уч[её]ба|учебная|учебное|личное|личная|личный)$',
    caseSensitive: false,
  );

  /// Keep an exact native custom-category span only after a separately
  /// delimited positive spoken category directive. The native span must cover
  /// the complete value: a partial name, residual prose, negation, competing
  /// fields, or an ordinary noun mention never licenses a category.
  static bool licensesCustomNative(String source, int start, int end) {
    final shape = keeperQuotedStructure(source);
    if (shape == null ||
        start < 0 ||
        end <= start ||
        end > source.length ||
        shape.substring(start, end) != source.substring(start, end)) {
      return false;
    }
    final value = source.substring(start, end);
    if (value.length > 40 ||
        value.trim() != value ||
        !RegExp(
          r'^[а-яёa-z0-9][а-яёa-z0-9 -]*$',
          caseSensitive: false,
        ).hasMatch(value) ||
        _competing.hasMatch(value) ||
        RegExp(
          '(?<![а-яё])$_field(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(value) ||
        RegExp(
          r'(?<![а-яё])(?:сегодня|завтра|послезавтра|вчера|вместо|потом|если|может|не|нет)(?![а-яё])',
          caseSensitive: false,
        ).hasMatch(value)) {
      return false;
    }
    final before = shape.substring(0, start);
    if (!RegExp(
      r'(?:^|[,;])\s*(?:в категорию|в категории)\s*[:=—–-]?\s*$',
      caseSensitive: false,
    ).hasMatch(before)) {
      return false;
    }
    final after = shape.substring(end);
    return RegExp(r'^\s*(?:[.]\s*)?$').hasMatch(after) ||
        RegExp(
          '^\\s*[,;]\\s*(?=$_field(?:\\s*[:=—–-]|\\s+))',
          caseSensitive: false,
        ).hasMatch(after);
  }

  static Never _uncertain() => throw const FormatException(
    'Уточните одну категорию задачи, например: «Категория: Работа».',
  );

  /// Returns a verbatim name (only enclosing quote delimiters are removed)
  /// instead of inventing a slug or choosing a preset; resolution belongs to
  /// the review layer. A bare spoken marker is accepted for known names only.
  static ({String text, int start, int end})? parse(String parentInput) {
    if (!_head.hasMatch(parentInput)) return null;
    final originalShape = keeperQuotedStructure(parentInput);
    if (originalShape == null) _uncertain();
    if (!_head.hasMatch(originalShape)) return null;

    // Usually already done by KeeperLiteModel. Keep the helper safe when
    // called directly: quoted literals, explicit notes and lists are not
    // category directives and masking retains original offsets.
    var maskedInput = parentInput;
    final note = KeeperExplicitNote.parse(maskedInput);
    if (note != null) maskedInput = note.mask(maskedInput);
    final steps = KeeperExplicitSteps.parse(maskedInput);
    if (steps != null) {
      maskedInput = maskedInput.replaceRange(
        steps.start,
        steps.end,
        ' ' * (steps.end - steps.start),
      );
    }
    final shape = keeperQuotedStructure(maskedInput);
    if (shape == null) _uncertain();
    final heads = _head.allMatches(shape).toList();
    if (heads.isEmpty) return null;
    if (heads.length != 1) _uncertain();

    final head = heads.single;
    final boundary = _next.firstMatch(shape.substring(head.end));
    final limit = head.end + (boundary?.start ?? shape.length - head.end);
    final rawShape = shape.substring(head.end, limit);
    // Trim only surrounding whitespace and one sentence-ending full stop,
    // preserving quoted punctuation and Unicode category spelling.
    final endInValue = rawShape.replaceFirst(RegExp(r'[.\s]+$'), '').length;
    final end = head.end + endInValue;
    if (end <= head.end) _uncertain();
    final valueShape = shape.substring(head.end, end).trim();
    var value = parentInput.substring(head.end, end).trim();
    if (value.isEmpty ||
        value.length > 200 ||
        _competing.hasMatch(valueShape) ||
        RegExp(
          '(?:^|\\s)$_field\\s*[:=—–-]',
          caseSensitive: false,
        ).hasMatch(valueShape)) {
      _uncertain();
    }

    // A quoted payload must close as the complete value. An unquoted label
    // may contain literal quote-delimited words, but no competing field.
    final enclosing = switch (value[0]) {
      '«' => '»',
      '“' => '”',
      '"' => '"',
      _ => null,
    };
    if (enclosing != null &&
        (value.length < 3 ||
            value.indexOf(enclosing, 1) != value.length - 1 ||
            value.substring(1, value.length - 1).trim().isEmpty)) {
      _uncertain();
    }
    if (enclosing != null) {
      value = value.substring(1, value.length - 1).trim();
    }
    if (head[2] != null && !_bareKnown.hasMatch(value)) _uncertain();
    return (text: value, start: head.start, end: end);
  }
}

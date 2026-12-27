/// Conservative grammar for an explicitly marked, consecutive numbered list.
/// No free-form guessing. Only called after native CREATE intent/decision.
final class KeeperExplicitSteps {
  const KeeperExplicitSteps._(this.start, this.end, this.items);
  final int start, end;
  final List<String> items;

  static final _head = RegExp(
    r'(?:^|[\s;.,])(?:подзадач[аи]|чек[- ]?лист)\s*:\s*(?=\d)',
    caseSensitive: false,
  );
  static final _number = RegExp(
    r'(?:^|\s)(\d{1,2})([.)])\s+(?=[а-яёa-z«"])',
    caseSensitive: false,
  );
  static final _suffix = RegExp(
    r'(?:[,;]\s*|\n\s*)(?=(?:дата|время|категория|место|приоритет|повтор|напоминание|название|заголовок)\s*:)',
    caseSensitive: false,
  );
  static final _nestedField = RegExp(
    r'(?:^|\s)(?:дата|время|категория|место|приоритет|повтор|напоминание|название|заголовок|подзадач[аи])\s*:',
    caseSensitive: false,
  );
  static final _edit = RegExp(
    r'(?:^|\s)(?:не\s+(?:добавляй|включай|сохраняй)|удали|убери|исключи|замени)(?:\s|$)',
    caseSensitive: false,
  );

  static KeeperExplicitSteps? parse(String input) {
    final head = _head.firstMatch(input);
    if (head == null) return null;
    final tail = input.substring(head.end);
    final suffix = _suffix.firstMatch(tail);
    final body = suffix == null ? tail : tail.substring(0, suffix.start);
    final numbers = _number.allMatches(body).toList();
    // A malformed explicit list is ambiguous, not a license to silently
    // save a subset or infer which digits were meant as markers.
    if (numbers.isEmpty ||
        numbers.length > 24 ||
        body.substring(0, numbers.first.start).trim().isNotEmpty) {
      throw const FormatException('Уточните нумерацию подзадач.');
    }
    final items = <String>[];
    final punctuation = numbers.first[2];
    for (var i = 0; i < numbers.length; i++) {
      if (int.parse(numbers[i][1]!) != i + 1 || punctuation != numbers[i][2]) {
        throw const FormatException('Уточните нумерацию подзадач.');
      }
      final stop = i + 1 < numbers.length ? numbers[i + 1].start : body.length;
      final item = body
          .substring(numbers[i].end, stop)
          .trim()
          .replaceFirst(RegExp(r'[.;,]\s*$'), '')
          .trim();
      if (item.isEmpty ||
          item.length > 200 ||
          _nestedField.hasMatch(item) ||
          _edit.hasMatch(item)) {
        throw const FormatException(
          'Уточните список подзадач и отдельные поля.',
        );
      }
      items.add(item);
    }
    return KeeperExplicitSteps._(
      head.start,
      head.end + body.length,
      List.unmodifiable(items),
    );
  }

  /// Keep parent fields in the original prefix and explicit suffix only.
  String parentText(String input) =>
      '${input.substring(0, start)} ${input.substring(end)}';
}

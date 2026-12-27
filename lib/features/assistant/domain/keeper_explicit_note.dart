/// A source-proven literal description, not a model slot.
final class KeeperExplicitNote {
  const KeeperExplicitNote._(this.start, this.end, this.text);
  final int start, end;
  final String text;
  static final _marker = RegExp(
    r'(?<![а-яёa-z0-9])(?:описание(?: задачи)?|примечание|заметка|заметки|комментарий)\s*:',
    caseSensitive: false,
  );
  static final _boundary = RegExp(
    r'(?:[,;\r\n]|[.!](?=\s))[ \t]*(?=(?:название|заголовок|дата|время|категория|место|приоритет|энергия|расход энергии|уровень энергии|повтор|напоминание|подзадач[аиу]|чек[- ]?лист)\s*:|(?:(?:первая|вторая|третья)\s+)?подзадач[аиу]\s+)',
    caseSensitive: false,
  );
  static Never _ambiguous() => throw const FormatException(
    'Укажите одно описание после «Описание:» и отделите остальные поля.',
  );

  // Preserve UTF-16 offsets while ignoring quote-delimited literal markers.
  static ({String mask, bool closed}) _quotedMask(String source) {
    final units = source.codeUnits.toList();
    int? closing;
    for (var i = 0; i < units.length; i++) {
      final c = units[i];
      if (closing != null) {
        units[i] = 32;
        if (c == closing) closing = null;
        continue;
      }
      if (c == 0x00bb || c == 0x201d) {
        return (mask: String.fromCharCodes(units), closed: false);
      }
      final close = switch (c) {
        0x00ab => 0x00bb,
        0x201c => 0x201d,
        0x22 => 0x22,
        _ => null,
      };
      if (close != null) {
        closing = close;
        units[i] = 32;
      }
    }
    return (mask: String.fromCharCodes(units), closed: closing == null);
  }

  static KeeperExplicitNote? parse(String input) {
    if (!_marker.hasMatch(input)) return null;
    final quoted = _quotedMask(input);
    if (!quoted.closed) _ambiguous();
    final markers = _marker.allMatches(quoted.mask).toList();
    if (markers.isEmpty) return null;
    if (markers.length != 1) _ambiguous();
    final marker = markers.single;
    final prefix = quoted.mask.substring(0, marker.start);
    // Initial marker requires the *original* prefix to be blank, not a title
    // removed by quote masking.
    final first = input.substring(0, marker.start).trim().isEmpty;
    final startCommand = RegExp(
      r'^\s*(?:добавь|запиши|измени|уточни|замени)\s+$',
      caseSensitive: false,
    ).hasMatch(prefix);
    final delimiter = RegExp(
      r'(?:[,;\r\n]|[.!](?=\s))[ \t]*$',
    ).firstMatch(prefix);
    if (!first && !startCommand && delimiter == null) _ambiguous();
    final noteStart = first || startCommand ? 0 : delimiter!.start;
    final endField = _boundary.firstMatch(quoted.mask.substring(marker.end));
    final end = endField == null ? input.length : marker.end + endField.start;
    final raw = input.substring(marker.end, end).trim();
    if (raw.isEmpty) _ambiguous();
    var text = raw;
    final close = switch (raw[0]) {
      '«' => '»',
      '“' => '”',
      '"' => '"',
      _ => null,
    };
    if (close != null) {
      final closing = raw.indexOf(close, 1);
      if (closing < 1 ||
          !RegExp(r'^[.!]?$').hasMatch(raw.substring(closing + 1).trim())) {
        _ambiguous();
      }
      text = raw.substring(1, closing).trim();
    } else {
      // Unquoted note must not swallow a field-like marker lacking the
      // delimiter separating it from the literal payload.
      final unquoted = _quotedMask(text).mask;
      if (RegExp(
            r'(?<![а-яё])(?:название|заголовок|дата|время|категория|место|приоритет|энергия|расход энергии|уровень энергии|повтор|напоминание|подзадач[аиу]|чек[- ]?лист)\s*:',
            caseSensitive: false,
          ).hasMatch(unquoted) ||
          RegExp(
            r'[,;\r\n][ \t]*(?:дата|время|место|категория|приоритет|энергия|расход энергии|уровень энергии|повтор|напоминание)\s+[^:]',
            caseSensitive: false,
          ).hasMatch(unquoted)) {
        _ambiguous();
      }
      if (RegExp(
        r'(?<![а-яё])(?:не сохраняй|не надо сохранять|не подтверждаю|не добавляй|не удаляй|отмени задачу|сохрани задачу)(?![а-яё])',
        caseSensitive: false,
      ).hasMatch(text)) {
        _ambiguous();
      }
    }
    if (text.isEmpty || text.length > 2000) _ambiguous();
    return KeeperExplicitNote._(noteStart, end, text);
  }

  String mask(String input) =>
      '${input.substring(0, start)}${List.filled(end - start, ' ').join()}${input.substring(end)}';
  bool includes(int a, int b) => a >= start && b <= end;
  bool overlaps(int a, int b) => a < end && b > start;
}

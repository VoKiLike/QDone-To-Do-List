import 'keeper_source_title.dart';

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
    r'(?:^|\s)(\d{1,2})([.)])\s+(?=[а-яёa-z«"\uFFFC])',
    caseSensitive: false,
  );
  // A full stop after a digit may close a numbered marker, not a list.
  // Leave this ambiguous form to the strict numbered-item validation.
  static final _suffix = RegExp(
    r'(?:[,;]\s*|\n\s*|(?<!\d)\.\s+)(?=(?:дата|время|категория|место|приоритет|повтор|напоминание|название|заголовок)\s*:)',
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

  static const _spokenOrdinals = [
    'первая',
    'вторая',
    'третья',
    'четвертая',
    'пятая',
    'шестая',
    'седьмая',
    'восьмая',
    'девятая',
    'десятая',
  ];
  static const _ords =
      r'первая|вторая|третья|четв[её]ртая|пятая|шестая|седьмая|восьмая|девятая|десятая';
  static final _spokenHead = RegExp(
    '(?:^|[,;\\n]|[.](?=\\s)|\\s+(?=(?:$_ords)\\s+подзадача))\\s*(?:($_ords)\\s+)?'
    r'подзадача(?:\s*[:—–-]\s*|\s+)',
    caseSensitive: false,
  );
  static final _spokenField = RegExp(
    r'[,;\n.]\s*(?=(?:дата|время|категория|место|приоритет|энергия|расход энергии|повтор|напоминание|описание|название|заголовок)(?:\s*[:—-]|\s+))',
    caseSensitive: false,
  );

  static final _listIntro = RegExp(
    r'(?:^|[,;.\s])(?:подзадачи|чек[- ]?лист|список подзадач)\s*[:—–-]?\s*(?=перв(?:ое|ый(?:\s+пункт)?)(?:\s*[,.:—–-]|\s+))',
    caseSensitive: false,
  );
  static const _ordNames = [
    'перв',
    'втор',
    'трет',
    'четверт',
    'пят',
    'шест',
    'седьм',
    'восьм',
    'девят',
    'десят',
  ];
  static final _itemOrd = RegExp(
    r'(?:^|[,;.\n]\s*)(((?:перв|втор|четв[её]рт|пят|шест|седьм|восьм|девят|десят)ое|третье)|(?:(?:перв|втор|четв[её]рт|пят|шест|седьм|восьм|девят|десят)(?:ый|ой)|третий)\s+пункт)\s*[,.:—–-]?\s+',
    caseSensitive: false,
  );
  static KeeperExplicitSteps? _ordinalList(String input, String mask) {
    final head = _listIntro.firstMatch(mask);
    if (head == null) return null;
    final tail = mask.substring(head.end);
    final stop = _spokenField.firstMatch(tail)?.start ?? tail.length;
    final body = tail.substring(0, stop);
    final ords = _itemOrd.allMatches(body).toList();
    if (ords.length < 2 || ords.length > _ordNames.length) {
      throw const FormatException('Уточните порядок перечисленных подзадач.');
    }
    final items = <String>[];
    for (var i = 0; i < ords.length; i++) {
      final m = ords[i],
          stop = i + 1 < ords.length ? ords[i + 1].start : body.length;
      final ord = m[1]!.toLowerCase().replaceAll('ё', 'е');
      if (!ord.startsWith(_ordNames[i])) {
        throw const FormatException('Уточните порядок перечисленных подзадач.');
      }
      final shape = body.substring(m.end, stop);
      if (_edit.hasMatch(shape) ||
          _nestedField.hasMatch(shape) ||
          RegExp(
            r'(?<![а-яё])(?:или|либо|подзадача|создай|поставь|сохрани)(?![а-яё])',
            caseSensitive: false,
          ).hasMatch(shape)) {
        throw const FormatException(
          'Уточните список подзадач и отдельные поля.',
        );
      }
      final item = input
          .substring(head.end + m.end, head.end + stop)
          .trim()
          .replaceFirst(RegExp(r'[.,;]\s*$'), '')
          .trim();
      if (item.isEmpty || item.length > 200) {
        throw const FormatException('Уточните текст подзадачи.');
      }
      items.add(item);
    }
    return KeeperExplicitSteps._(
      head.start,
      head.end + stop,
      List.unmodifiable(items),
    );
  }

  static KeeperExplicitSteps? _dictated(String input, String mask) {
    final heads = _spokenHead.allMatches(mask).toList();
    // Require repeated explicit markers: a single item is left to the native
    // slot (it may be followed by unlabelled parent text).
    if (heads.length < 2) return _ordinalList(input, mask);
    if (heads.length > 24) {
      throw const FormatException('Уточните длину списка подзадач.');
    }
    final items = <String>[];
    var end = input.length;
    for (var i = 0; i < heads.length; i++) {
      final h = heads[i];
      final ordinal = h[1]?.toLowerCase().replaceAll('ё', 'е');
      if (ordinal != null && _spokenOrdinals.indexOf(ordinal) != i) {
        throw const FormatException('Уточните порядок подзадач.');
      }
      var stop = i + 1 < heads.length ? heads[i + 1].start : input.length;
      final boundary = _spokenField.firstMatch(mask.substring(h.end, stop));
      if (boundary != null) {
        if (i + 1 < heads.length) {
          throw const FormatException(
            'Отделите список подзадач от остальных полей.',
          );
        }
        stop = h.end + boundary.start;
        end = stop;
      }
      final shape = mask.substring(h.end, stop);
      if (_edit.hasMatch(shape) ||
          _nestedField.hasMatch(shape) ||
          RegExp(
            r'(?<![а-яё])(?:или|либо|подзадача|создай|поставь|сохрани)(?![а-яё])',
            caseSensitive: false,
          ).hasMatch(shape)) {
        throw const FormatException(
          'Уточните список подзадач и отдельные поля.',
        );
      }
      final item = input
          .substring(h.end, stop)
          .trim()
          .replaceFirst(RegExp(r'[.;,]\s*$'), '')
          .trim();
      if (item.isEmpty || item.length > 200) {
        throw const FormatException('Уточните текст подзадачи.');
      }
      items.add(item);
    }
    return KeeperExplicitSteps._(
      heads.first.start,
      end,
      List.unmodifiable(items),
    );
  }

  static KeeperExplicitSteps? parse(String input) {
    final mask = keeperQuotedStructure(input);
    if (mask == null) return null;
    final head = _head.firstMatch(mask);
    if (head == null) return _dictated(input, mask);
    final tail = mask.substring(head.end);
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
      final item = input
          .substring(head.end + numbers[i].end, head.end + stop)
          .trim()
          .replaceFirst(RegExp(r'[.;,]\s*$'), '')
          .trim();
      if (item.isEmpty ||
          item.length > 200 ||
          _nestedField.hasMatch(body.substring(numbers[i].end, stop)) ||
          _edit.hasMatch(body.substring(numbers[i].end, stop))) {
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

  /// Exceptional second pass, only after the native input-size gate and after
  /// compacting prior context. Never shorten the user's actual proposal.
  /// Only a whole, independently proven checklist of literal action phrases
  /// is omitted from this native *projection*. Original text is used for
  /// proposal, post-processing and review. No fresh native CREATE => no draft.
  static String? inferenceInput(String input) {
    if (input.length > 2000 ||
        input.contains('[') ||
        input.contains(']') ||
        !RegExp(
          r'^\s*(?:поставь|создай|добавь|запиши|запланируй)(?:те)?\s+(?:мне\s+)?задачу(?=[\s:—–-])',
          caseSensitive: false,
        ).hasMatch(input) ||
        RegExp(
              r'(?<![а-яё])задачу(?![а-яё])',
              caseSensitive: false,
            ).allMatches(input).length !=
            1) {
      return null;
    }
    final shape = keeperQuotedStructure(input);
    if (shape == null ||
        RegExp(
          r'(?<![а-яё])(?:не|нет|только|кроме|пока|отмен[аи]|отмени|отложи|сбрось|сохрани|сохранить|подтверждаю|без подтверждения|перенеси|исправь|поменяй|измени|удали|удалить|сотри|убери|убрать|замени|заменить|исключи|вместо|вернее|либо|или|если|хотя|может|неизвестно)(?![а-яё])|[?!]',
          caseSensitive: false,
        ).hasMatch(shape)) {
      return null;
    }
    final KeeperExplicitSteps? steps;
    try {
      steps = parse(input);
    } on FormatException {
      return null;
    }
    if (steps == null || steps.items.length < 2) return null;
    final action = RegExp(
      r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?)(?:\s|$)',
      caseSensitive: false,
    );
    final words = RegExp(r'^[а-яёa-z0-9 -]+$', caseSensitive: false);
    // Source markers are structural, but imperative/meta text inside a level
    // remains ambiguous. Limit recovery to simple, affirmative operands;
    // unrecognized free prose keeps the native "split recording" behavior.
    for (final item in steps.items) {
      if (!action.hasMatch(item) ||
          !words.hasMatch(item) ||
          item.split(RegExp(r'\s+')).length > 16 ||
          RegExp(
            r'(?<![а-яё])(?:а|но|давай|сделай|постановка|команда|помощник|создай|поставь|добавь|напомни|новая|следующая)(?![а-яё])',
            caseSensitive: false,
          ).hasMatch(item)) {
        return null;
      }
    }
    final projected = input.replaceRange(
      steps.start,
      steps.end,
      ' ' * (steps.end - steps.start),
    );
    // A substantive, independent parent clause must remain. The native
    // entry point checks intent/authorization again on this unaltered prefix.
    final remainder = projected
        .replaceFirst(
          RegExp(
            r'^\s*(?:поставь|создай|добавь|запиши|запланируй)(?:те)?\s+(?:мне\s+)?задачу\s*[:—–-]?\s*',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    if (remainder.length < 3 ||
        !RegExp(r'[а-яёa-z]{2}', caseSensitive: false).hasMatch(remainder)) {
      return null;
    }
    return projected;
  }

  /// Keep parent fields in the original prefix and explicit suffix only.
  String parentText(String input) =>
      '${input.substring(0, start)} ${input.substring(end)}';
}

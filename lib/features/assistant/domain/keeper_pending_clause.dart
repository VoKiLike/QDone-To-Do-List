import 'keeper_explicit_note.dart';
import 'keeper_explicit_steps.dart';
import 'keeper_source_title.dart';

/// A narrowly-scoped clarification grammar for a single incomplete schedule
/// field on a *new* task. It neither decides intent nor writes a card.
/// Callers still must validate intent/context and run the synthesized clause
/// through the existing typed schedule parser before updating a draft.
final class KeeperPendingClause {
  static final _create = RegExp(
    r'^\s*(?:(?:пожалуйста|давай)[, ]+)?(?:поставь|создай|добавь|запиши|запланируй)(?:те)?\s+(?:мне\s+)?задачу(?:\s*[:—–-])?(?=\s|[,;]|$)',
    caseSensitive: false,
  );
  // Natural wording is considered only when the caller explicitly enables
  // it for a conversation without an active draft. This is evidence, not
  // authorization: KEEPER must still validate CREATE and an actual title.
  static final _naturalUnsafe = RegExp(
    r'(?<![а-яёa-z0-9])(?:если|когда|может|возможно|наверное|почему|можно|нельзя|нет|не|пока|например|допустим|представь|потом|затем|сначала|объясни|расскажи|покажи|скажи|удали|убери|измени|поменяй|исправь|перенеси|замени|оставь|откажись|отключи|выключи|при\s+условии)(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _naturalTemporal = RegExp(
    r'(?<![а-яёa-z0-9])(?:сегодня|завтра|послезавтра|понедельник|вторник|среду|четверг|пятницу|субботу|воскресенье|\d{1,2}\.\d{1,2}(?:\.\d{2,4})?|\d{1,2}:\d{2}|в\s+\d{1,2}(?:\s+час(?:а|ов)?)?|\d{1,2}\s+(?:января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря))(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _naturalAction = RegExp(
    r'(?<![а-яёa-z0-9])(?:[а-яё]{3,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?)|купи|забери|сходи|позвони|оплати|проверь|заплати|закажи|отправь|сделай|запишись|проведи)(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _delimiter = RegExp(r'[,;\r\n]|[.!](?=\s|$)');
  static final _unsafe = RegExp(
    r'\?|(?<![а-яёa-z0-9])(?:или|либо|отмена|отмени(?:те)?|отбрось|сбрось|забудь|сохрани(?:те)?|подтверждаю|не\s+(?:создавай|ставь|добавляй|сохраняй|надо|нужно|подтверждаю|меняй|изменяй|трогай)|затем\s+создай|ещ[её]\s+задачу|нов(?:ую|ая)\s+задач[ау])(?=$|[^а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _anotherCommand = RegExp(
    r'(?<![а-яёa-z0-9])(?:создай|поставь|добавь|запиши|запланируй)(?:те)?\s+(?:мне\s+)?задачу(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _next = RegExp(
    r'^\s*(?:(?:первая|вторая|третья)\s+)?(?:название|заголовок|описание|примечание|заметка|место|дата|время|категория|раздел|напоминани[ея]|напомни|повтор(?:ение)?|приоритет|уровень энергии|расход энергии|энергия|подзадач[аиу]|чек[- ]?лист)(?:\s*[:=—–-]|\s+)',
    caseSensitive: false,
  );
  static final _repeatHead = RegExp(
    r'^\s*(?:повтор(?:ение|ы)?(?:\s*[:=—–-]\s*|\s+|$)|повторять\s+|повторяй\s+|кажд(?:ые|ый|ую|ое)(?:\s+|$)|раз\s+в(?:\s+|$))',
    caseSensitive: false,
  );
  static final _repeatAny = RegExp(
    r'^\s*(?:без\s+повтор(?:а|ов|ений)|не\s+повторя(?:й|ть)|ежедневно|еженедельно|ежемесячно|ежегодно|через\s+день|по\s+(?:будням|выходным|рабочим дням|понедельникам|вторникам|средам|четвергам|пятницам|субботам|воскресеньям|\d+))(?![а-яёa-z0-9])',
    caseSensitive: false,
  );
  static final _reminderAny = RegExp(
    r'^\s*(?:(?:без|не)\s+напомин|(?:первое|второе|два|ещ[её] одно)\s+напомин|в\s+срок|за\s+\d)',
    caseSensitive: false,
  );
  static final _repeatLabel = RegExp(
    r'^(?:повтор(?:ение|ы)?(?:\s*[:=—–-]\s*|\s+|$)|повторять\s+|повторяй\s+)',
  );
  static final _reminderHead = RegExp(
    r'^\s*(?:напомни(?:ть)?|напоминай|напоминани[ея]|уведомлени[ея])(?:\s*[:=—–-]\s*|\s+|$)',
    caseSensitive: false,
  );
  static final _repeatCadence = RegExp(
    r'^(?:кажд(?:ые|ый|ую|ое)|раз\s+в)(?:\s+|$)',
  );

  static const _num =
      r'(?:[1-9]\d{0,2}|один|одну|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|пятнадцать|двадцать|тридцать)';
  static const _unit =
      r'(?:минут(?:а|у|ы)?|час(?:а|ов)?|день|дня|дней|недел(?:ь|ю|и|я)|месяц(?:а|ев)?|год|года|лет)';
  static const _leadUnit =
      r'(?:минут(?:а|у|ы)?|час(?:а|ов)?|день|дня|дней|сутки|суток|недел(?:ь|ю|и))';
  static const _leadNum =
      r'(?:0|[1-9]\d{0,5}|один|одну|два|две|три|четыре|пять|шесть|семь|восемь|девять|десять|пятнадцать|двадцать|тридцать)';

  static String _normal(String source) => source
      .trim()
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'\s+'), ' ');

  static bool _validTag(String tag) => tag == 'REPEAT' || tag == 'REMINDER';

  /// A pending value has exactly one known component or neither. Full values,
  /// uncertain alternatives, invalid numbers and free prose are not pending.
  static ({String? number, String? unit})? _partial(
    String tag,
    String fragment,
  ) {
    var value = _normal(fragment);
    if (tag == 'REPEAT') {
      final label = _repeatLabel.firstMatch(value);
      if (label != null) value = value.substring(label.end);
      if (value.isNotEmpty) {
        final cadence = _repeatCadence.firstMatch(value);
        if (cadence == null) return null;
        value = value.substring(cadence.end).trim();
      }
    } else if (tag == 'REMINDER') {
      final head = _reminderHead.firstMatch(value);
      if (head == null) return null;
      value = value
          .substring(head.end)
          .replaceFirst(RegExp(r'^за(?:\s+|$)'), '');
    } else {
      return null;
    }

    if (value.isEmpty) return (number: null, unit: null);
    final number = tag == 'REPEAT' ? _num : _leadNum;
    final unit = tag == 'REPEAT' ? _unit : _leadUnit;
    if (RegExp('^$number\$').hasMatch(value)) {
      return (number: value, unit: null);
    }
    if (RegExp('^$unit\$').hasMatch(value)) return (number: null, unit: value);
    return null;
  }

  /// Split one field at a punctuation boundary. No unmatched remainder is
  /// consumed. The original source itself is not altered; parent is solely
  /// the complete leftover text for the validated new-task path.
  static ({String parent, String fragment})? split(
    String input,
    String tag, {
    bool allowNatural = false,
  }) {
    if (!_validTag(tag) || input.length > 2000) return null;
    final shape = keeperQuotedStructure(input);
    if (shape == null) return null;
    final create = _create.firstMatch(shape);
    final natural = create == null;
    if ((natural && !allowNatural) ||
        _unsafe.hasMatch(shape) ||
        _anotherCommand.hasMatch(shape.substring(create?.end ?? 0)) ||
        (natural && _naturalUnsafe.hasMatch(shape))) {
      return null;
    }
    var scoped = shape;
    try {
      final note = KeeperExplicitNote.parse(input);
      if (note != null) {
        scoped = scoped.replaceRange(
          note.start,
          note.end,
          '\ufffc' * (note.end - note.start),
        );
      }
      final steps = KeeperExplicitSteps.parse(input);
      if (steps != null) {
        scoped = scoped.replaceRange(
          steps.start,
          steps.end,
          '\ufffc' * (steps.end - steps.start),
        );
      }
    } on FormatException {
      return null;
    }
    final separators = _delimiter.allMatches(shape).toList();
    final candidates = <({int start, int end, String fragment})>[];
    final head = tag == 'REPEAT' ? _repeatHead : _reminderHead;
    final anyHead = tag == 'REPEAT' ? _repeatAny : _reminderAny;
    final otherTag = tag == 'REPEAT' ? 'REMINDER' : 'REPEAT';
    final otherHead = tag == 'REPEAT' ? _reminderHead : _repeatHead;
    var named = 0;
    var pendingCount = 0;
    for (var i = natural ? -1 : 0; i < separators.length; i++) {
      final leading = i == -1;
      final start = leading ? 0 : separators[i].start;
      final contentStart = leading ? 0 : separators[i].end;
      if (!natural && start < create.end) continue;
      final end = i + 1 < separators.length
          ? separators[i + 1].start
          : input.length;
      final text = scoped.substring(contentStart, end);
      if (otherHead.hasMatch(text) &&
          !text.contains('\ufffc') &&
          _partial(otherTag, input.substring(contentStart, end).trim()) !=
              null) {
        pendingCount++;
      }
      if (!head.hasMatch(text) && !anyHead.hasMatch(text)) continue;
      named++;
      if (text.contains('\ufffc')) continue;
      final fragment = input.substring(contentStart, end).trim();
      if (_partial(tag, fragment) == null) continue;
      pendingCount++;
      if (end < input.length) {
        final tail = shape.substring(separators[i + 1].end);
        // A leading field may precede the natural parent itself. A field in
        // the middle may still only terminate at another explicit marker.
        if (!leading && tail.trim().isNotEmpty && !_next.hasMatch(tail)) {
          continue;
        }
      }
      final removeEnd = leading && end < input.length
          ? separators[i + 1].end
          : end;
      candidates.add((start: start, end: removeEnd, fragment: fragment));
    }
    if (named != 1 || candidates.length != 1 || pendingCount != 1) return null;
    final item = candidates.single;
    final parent = (input.substring(0, item.start) + input.substring(item.end))
        .trim();
    final parentShape = keeperQuotedStructure(parent);
    if (parentShape == null) return null;
    final prefix = _create.firstMatch(parentShape);
    if (natural) {
      // Only a date/clock and an action outside masked literal content are
      // evidence for handoff. The unchanged parent still goes through native
      // CREATE/CREATE/NONE and title checks in the caller.
      final parentScope =
          (scoped.substring(0, item.start) + scoped.substring(item.end)).trim();
      if (!_naturalTemporal.hasMatch(parentScope) ||
          !_naturalAction.hasMatch(parentScope) ||
          _naturalUnsafe.hasMatch(parentScope)) {
        return null;
      }
    } else if (prefix == null ||
        parentShape.substring(prefix.end).trim().isEmpty) {
      return null;
    }
    return (parent: parent, fragment: item.fragment);
  }

  /// A complete, same-field answer or an exact missing component, synthesized
  /// as a single directive that the real parser must then validate.
  static String? answer(String tag, String fragment, String answer) {
    if (!_validTag(tag) || answer.length > 200 || fragment.length > 200) {
      return null;
    }
    final pending = _partial(tag, fragment);
    if (pending == null) return null;
    final text = _normal(answer).replaceFirst(RegExp(r'\.$'), '');
    if (text.isEmpty ||
        _unsafe.hasMatch(text) ||
        RegExp(r'[;!?\r\n«»"“”]').hasMatch(text)) {
      return null;
    }

    final number = tag == 'REPEAT' ? _num : _leadNum;
    final unit = tag == 'REPEAT' ? _unit : _leadUnit;
    final missingUnit = RegExp('^$unit\$').hasMatch(text);
    final missingNumber = RegExp('^$number\$').hasMatch(text);
    final prefix = tag == 'REPEAT' ? 'каждые' : 'напомни за';
    if (pending.number != null && missingUnit) {
      return '$prefix ${pending.number} $text';
    }
    if (pending.unit != null && missingNumber) {
      return '$prefix $text ${pending.unit}';
    }

    // Complete value without its marker is safe only when it does not
    // contradict an already-known component of the pending field.
    final full = RegExp('^($number) ($unit)\$').firstMatch(text);
    if (full != null &&
        (pending.number == null || pending.number == full[1]) &&
        (pending.unit == null || pending.unit == full[2])) {
      return '$prefix $text';
    }

    if (tag == 'REPEAT') {
      final clean = text.replaceFirst(_repeatLabel, '');
      // Explicit complete repeat answers may replace a previously incomplete
      // value, including explicitly switching off this one field.
      if (const [
        'без повтора',
        'без повторов',
        'ежедневно',
        'еженедельно',
        'ежемесячно',
        'ежегодно',
        'через день',
      ].contains(clean)) {
        return clean;
      }
      if (RegExp(
        '^(?:кажд(?:ые|ый|ую|ое)|раз в) (?:(?:$number) )?$unit\$',
      ).hasMatch(clean)) {
        return clean;
      }
      if (RegExp(
        r'^по (?:будням|выходным|рабочим дням|понедельникам|вторникам|средам|четвергам|пятницам|субботам|воскресеньям)$',
      ).hasMatch(clean)) {
        return clean;
      }
    } else {
      final clean = text.replaceFirst(_reminderHead, '');
      if (const ['без напоминания', 'без напоминаний'].contains(text)) {
        return text;
      }
      if (const ['в срок', 'в момент задачи'].contains(clean)) {
        return 'напомни $clean';
      }
      if (RegExp(
        '^за (?:$number $unit|час|полчаса|четверть часа|полтора часа|минуту|день|сутки|неделю)\$',
      ).hasMatch(clean)) {
        return 'напомни $clean';
      }
      // A clearly marked two-lead answer remains one field.
      if (RegExp('^за $number $unit и за $number $unit\$').hasMatch(clean)) {
        return 'напомни $clean';
      }
    }
    return null;
  }
}

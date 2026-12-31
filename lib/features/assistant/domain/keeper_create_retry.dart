import 'keeper_calendar.dart';

/// One bounded second opinion for a complete new-task utterance. This never
/// changes UPDATE into CREATE by itself: the native model must independently
/// return CREATE/CREATE/NONE on a creation-normalized input, with every field
/// anchored to the unchanged user text. Caller owns the no-active-draft gate.
final class KeeperCreateRetry {
  KeeperCreateRetry._(
    this.source,
    this.bodyStart,
    this.titleStart,
    this.titleEnd,
    this.originalSchedule,
    this.explicit,
  );

  final String source;
  final int bodyStart, titleStart, titleEnd;
  final List<Map<String, Object?>> originalSchedule;
  final bool explicit;
  static const _prefix = 'Создай задачу ';
  String get projected => '$_prefix${source.substring(bodyStart)}';

  static final _label = RegExp(r'^\s*задача\s*:\s*', caseSensitive: false);
  static final _action = RegExp(
    r'^[а-яё]{2,}(?:ть(?:ся)?|ти(?:сь)?|чь(?:ся)?|йте|ите|ьте)(?=\s|$)',
    caseSensitive: false,
  );
  // A correction-looking instruction, deictic target, rejection, request for
  // information, second task, or alternative is NOT a fresh action candidate.
  // This guard is intentionally conservative: legitimate uncertain inputs
  // retain the original neural response instead of acquiring a new card.
  static final _unsafe = RegExp(
    r'(?<![а-яё])(?:не|нет|ни|или|либо|если|может|вместо|вернее|потом|отдельно|ещё|еще|другую|предыдущ[а-яё]*|последн[а-яё]*|старую|эту|эта|этот|эти|ту|тот|те|его|её|ее|ему|ей|им|ней|ним|ними|кто|что|как|зачем|почему|задача|задачи|задачу|задач|подзадач[а-яё]*|заголовок|описание|название|приоритет|категория|напоминание|повтор|энергия)(?![а-яё])|[?!;\n\r«»"“”]',
    caseSensitive: false,
  );
  static final _edit = RegExp(
    r'^(?:перенес|перенос|измен|исправ|передвин|сдвин|отлож|отмен|удал|замен|перезаплан|редакт|поправ|исключ|добав|убер|сохран|заверш|выполн|возобнов|подтверд|откл|вкл|переимен|архив|верн|скажи|расскажи)',
    caseSensitive: false,
  );
  static final _decoration = RegExp(
    r'[\s\u2600-\u27BF\u{1F300}-\u{1FAFF}\uFE0F\u200D]+$',
    unicode: true,
  );

  static bool _safeTitle(String title) =>
      title.length <= 160 &&
      _action.hasMatch(title) &&
      !_edit.hasMatch(title) &&
      !_unsafe.hasMatch(title) &&
      !RegExp(r'[.:,\d]').hasMatch(title);

  static List<Map<String, Object?>>? _spans(String text, Object? raw) {
    if (raw is! List) return null;
    final spans = <Map<String, Object?>>[];
    for (final item in raw) {
      if (item is! Map ||
          item['label'] is! String ||
          item['start'] is! int ||
          item['end'] is! int ||
          item['text'] is! String) {
        return null;
      }
      final a = item['start'] as int, b = item['end'] as int;
      if (a < 0 ||
          a >= b ||
          b > text.length ||
          text.substring(a, b) != item['text']) {
        return null;
      }
      spans.add({
        'label': item['label'],
        'start': a,
        'end': b,
        'text': item['text'],
      });
    }
    spans.sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
    var last = 0;
    for (final s in spans) {
      if ((s['start'] as int) < last) return null;
      last = s['end'] as int;
    }
    return spans;
  }

  static KeeperCreateRetry? prepare(
    String source,
    Map<Object?, Object?> result,
    DateTime now,
  ) {
    if (source.length > 200 || result['authorization'] != 'NONE') return null;
    final spans = _spans(source, result['spans']);
    if (spans == null) return null;
    final label = _label.firstMatch(source);
    // Closed explicit label grammar, with an actual action and no inferred
    // dates or other fields. Preserve trailing emoji in the user's title.
    if (label != null &&
        const {'HELP', 'OTHER'}.contains(result['intent']) &&
        const {'OTHER', 'HOLD'}.contains(result['decision']) &&
        spans.isEmpty) {
      final start = label.end;
      final body = source
          .substring(start)
          .trimRight()
          .replaceFirst(RegExp(r'\.$'), '')
          .trimRight();
      if (!_safeTitle(body) ||
          RegExp(
            KeeperCalendar.datePattern,
            caseSensitive: false,
          ).hasMatch(body)) {
        return null;
      }
      return KeeperCreateRetry._(
        source,
        start,
        start,
        start + body.length,
        const [],
        true,
      );
    }
    // Date-first full action: the first prediction must already have all
    // three exact spans, including a complete native title. Never recover a
    // naked correction or invent a missing title from DATE/TIME alone.
    if (result['intent'] != 'UPDATE' ||
        !const {'CORRECT', 'CREATE'}.contains(result['decision']) ||
        spans.length != 3 ||
        spans.first['label'] != 'DATE' ||
        spans.first['start'] != 0 ||
        spans.where((s) => s['label'] == 'TITLE').length != 1 ||
        spans.where((s) => s['label'] == 'TIME').length != 1) {
      return null;
    }
    final date = spans.first,
        time = spans.firstWhere((s) => s['label'] == 'TIME'),
        title = spans.firstWhere((s) => s['label'] == 'TITLE');
    final titleText = title['text'] as String;
    if (!_safeTitle(titleText) ||
        KeeperCalendar.dateKey(date['text'] as String, now) == null ||
        KeeperCalendar.timeKey(time['text'] as String) == null) {
      return null;
    }
    var residue = source;
    for (final s in spans.reversed) {
      final a = s['start'] as int, b = s['end'] as int;
      residue = residue.replaceRange(a, b, ' ' * (b - a));
    }
    if (!RegExp(
      r'^(?:\s|[,.]|(?:в|во|к|на)(?![а-яё]))*$',
      caseSensitive: false,
    ).hasMatch(residue)) {
      return null;
    }
    return KeeperCreateRetry._(
      source,
      0,
      title['start'] as int,
      title['end'] as int,
      [date, time],
      false,
    );
  }

  Map<Object?, Object?>? accept(Map<Object?, Object?> result) {
    if (result['intent'] != 'CREATE' ||
        result['decision'] != 'CREATE' ||
        result['authorization'] != 'NONE') {
      return null;
    }
    final raw = _spans(projected, result['spans']);
    if (raw == null || raw.length != originalSchedule.length + 1) return null;
    final mapped = <Map<String, Object?>>[];
    final delta = _prefix.length - bodyStart;
    for (final s in raw) {
      final a = (s['start'] as int) - delta, b = (s['end'] as int) - delta;
      if (a < bodyStart ||
          a >= b ||
          b > source.length ||
          source.substring(a, b) != s['text']) {
        return null;
      }
      mapped.add({...s, 'start': a, 'end': b});
    }
    final titles = mapped.where((s) => s['label'] == 'TITLE').toList();
    if (titles.length != 1 || titles.single['start'] != titleStart) return null;
    final candidate = titles.single;
    final title = source.substring(titleStart, titleEnd);
    // Explicit no-schedule label may keep an omitted trailing decoration,
    // but no lexical part of a title can go missing.
    if (candidate['end'] != titleEnd &&
        (!explicit ||
            candidate['end'] !=
                titleStart + title.replaceFirst(_decoration, '').length)) {
      return null;
    }
    for (final expected in originalSchedule) {
      if (!mapped.any(
        (s) =>
            s['label'] == expected['label'] &&
            s['start'] == expected['start'] &&
            s['end'] == expected['end'] &&
            s['text'] == expected['text'],
      )) {
        return null;
      }
    }
    return {
      ...result,
      'spans': [
        for (final s in mapped)
          if (s['label'] == 'TITLE')
            {...s, 'end': titleEnd, 'text': title}
          else
            s,
      ],
    };
  }
}

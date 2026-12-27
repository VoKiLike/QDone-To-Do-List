import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

/// The app, not the model, identifies a bounded set of independent requests.
/// A numbered checklist in an ordinary single task is never a batch.
final class KeeperBatch {
  KeeperBatch._(Iterable<String> items) : items = List.unmodifiable(items);
  static const maxItems = 5;
  final List<String> items;

  static const formatHelp =
      'Перечислите от двух до пяти отдельных задач: «Создай задачи:» и '
      'каждую задачу с новой строки под номером. Подзадачи пишите с «-» '
      'после соответствующей задачи.';

  static final _header = RegExp(
    r'^(?:поставь(?:те)?|создай(?:те)?|добавь(?:те)?|запиши(?:те)?|запланируй(?:те)?|составь(?:те)?)\s+(?:список\s+(?:(?:отдельных|независимых)\s+)?задач|(?:(?:две|два|три|четыре|пять|[2-5]|несколько)\s+)?(?:(?:отдельные|отдельных|независимые|независимых|новые|новых)\s+)?(?:задачи|задач))\s*[:：]',
    caseSensitive: false,
  );
  static final _batchLead = RegExp(
    r'^(?:поставь(?:те)?|создай(?:те)?|добавь(?:те)?|запиши(?:те)?|запланируй(?:те)?|составь(?:те)?)\s+(?:список\s+(?:(?:отдельных|независимых)\s+)?задач|(?:(?:две|два|три|четыре|пять|шесть|семь|восемь|девять|десять|несколько|много|[0-9]+)\s+)?(?:(?:отдельные|отдельных|независимые|независимых|новые|новых)\s+)?(?:задачи|задач))(?=\s|[:：]|$)',
    caseSensitive: false,
  );
  static final _singleLead = RegExp(
    r'^(?:поставь(?:те)?|создай(?:те)?|добавь(?:те)?|запиши(?:те)?|запланируй(?:те)?)\s+(?:(?:еще|ещё)\s+одну\s+|новую\s+)?задачу(?=\s|[:：]|$)',
    caseSensitive: false,
  );
  static final _numbered = RegExp(r'^([1-9][0-9]*)[.)]\s+(.+)$', dotAll: true);
  static final _numberStart = RegExp(r'^[1-9][0-9]*[.)]\s+');
  static final _unclosedChecklist = RegExp(
    r'(?:подзадач[аи]?|пункты)\s*[:：]\s*$',
    caseSensitive: false,
  );
  static final _continuation = RegExp(r'^[-•]\s+\S');
  static final _target = RegExp(
    r'^задача\s*№\s*([1-9][0-9]*)\s*[:：]\s*(.+)$',
    caseSensitive: false,
    dotAll: true,
  );

  /// Explicitly names a member of the most recent batch, not a calendar row.
  static ({int index, String input})? target(String input) {
    final match = _target.firstMatch(input.trim());
    if (match == null) return null;
    final n = int.tryParse(match[1]!);
    if (n == null || match[2]!.trim().isEmpty) return null;
    return (index: n, input: match[2]!.trim());
  }

  static bool looksTarget(String input) =>
      RegExp(r'^задача\s*№', caseSensitive: false).hasMatch(input.trim());

  static bool explicitNewTask(String input) =>
      _singleLead.hasMatch(input.trim());

  static KeeperBatch? parse(String input) {
    final text = input.trim();
    if (text.isEmpty || text.length > TaskSuggestion.maxInputLength) {
      return null;
    }
    final heading = _header.firstMatch(text);
    if (heading != null) {
      final body = text.substring(heading.end).trim();
      final items = <String>[];
      for (final raw in _numberedLines(body)) {
        final line = raw.trim();
        if (line.isEmpty) continue;
        final marker = _numbered.firstMatch(line);
        if (marker != null) {
          if (int.tryParse(marker[1]!) != items.length + 1 ||
              (items.isNotEmpty && _unclosedChecklist.hasMatch(items.last))) {
            throw const FormatException(formatHelp);
          }
          items.add(marker[2]!);
        } else if (items.isNotEmpty && _continuation.hasMatch(line)) {
          items[items.length - 1] = '${items.last}\n$line';
        } else {
          throw const FormatException(formatHelp);
        }
      }
      final words = heading[0]!.toLowerCase();
      final expected = RegExp(r'\b([2-5])\b').firstMatch(words)?.group(1);
      final statedCount =
          int.tryParse(expected ?? '') ??
          (words.contains('две ') || words.contains('два ')
              ? 2
              : words.contains('три ')
              ? 3
              : words.contains('четыре ')
              ? 4
              : words.contains('пять ')
              ? 5
              : null);
      if (statedCount != null && statedCount != items.length) {
        throw const FormatException(formatHelp);
      }
      return _checked(items);
    }
    if (_batchLead.hasMatch(text)) throw const FormatException(formatHelp);
    if (!_singleLead.hasMatch(text)) {
      if (_numberStart.hasMatch(text) &&
          _numberedLines(
                text,
              ).where((l) => _numbered.hasMatch(l.trim())).length >
              1) {
        throw const FormatException(formatHelp);
      }
      return null;
    }
    // Two full independent imperative clauses; never split free text on "и".
    // Separators inside quoted titles/notes must remain literal.
    final segments = _unquotedSegments(text);
    if (segments.length < 2) return null;
    final independent = segments.where((s) => _singleLead.hasMatch(s)).length;
    if (independent < 2) return null;
    if (independent != segments.length) throw const FormatException(formatHelp);
    return _checked(segments);
  }

  static KeeperBatch _checked(List<String> items) {
    if (items.length < 2 ||
        items.length > maxItems ||
        items.any((s) => s.trim().isEmpty || s.length > 1950) ||
        items.map((s) => s.toLowerCase().trim()).toSet().length !=
            items.length) {
      throw const FormatException(formatHelp);
    }
    return KeeperBatch._(items);
  }

  // Inside an explicitly numbered group, allow compact dictation such as
  // "1. ...; 2. ...". Only a semicolon introducing an actual ordinal can
  // delimit a new member; preserved punctuation inside fields or quotes is
  // never treated as another task. A newline may also introduce a bullet.
  static List<String> _numberedLines(String input) {
    final pieces = <String>[];
    String? quote;
    var start = 0;
    for (var i = 0; i < input.length; i++) {
      final c = input[i];
      if (quote != null) {
        if (c == quote) quote = null;
        continue;
      }
      if (c == '«' || c == '"' || c == '“') {
        quote = c == '«'
            ? '»'
            : c == '“'
            ? '”'
            : '"';
      } else if (c == '\n' ||
          (c == ';' &&
              _numberStart.hasMatch(input.substring(i + 1).trimLeft()))) {
        pieces.add(input.substring(start, i).trim());
        start = i + 1;
      }
    }
    if (quote != null) throw const FormatException(formatHelp);
    pieces.add(input.substring(start).trim());
    return pieces;
  }

  static List<String> _unquotedSegments(String input) {
    final pieces = <String>[];
    String? quote;
    var start = 0;
    for (var i = 0; i < input.length; i++) {
      final c = input[i];
      if (quote != null) {
        if (c == quote) quote = null;
        continue;
      }
      if (c == '«' || c == '"' || c == '“') {
        quote = c == '«'
            ? '»'
            : c == '“'
            ? '”'
            : '"';
      } else if (c == ';' ||
          (c == '\n' &&
              _singleLead.hasMatch(input.substring(i + 1).trimLeft()))) {
        pieces.add(input.substring(start, i).trim());
        start = i + 1;
      }
    }
    if (quote != null) return [input];
    pieces.add(input.substring(start).trim());
    return pieces;
  }

  /// A confirmed batch header owns this synthetic command prefix, while
  /// the card's visible input keeps the original unmodified item.
  static String inferenceText(String item) =>
      explicitNewTask(item) ? item : 'Создай задачу $item';

  /// The app sends each item as a standalone creation, never using a previous
  /// card as correction context. A failure is an item-local, inert response.
  Future<List<LocalReply?>> propose({
    required LocalConversationModel model,
    required DateTime localNow,
    required ChatStopToken stop,
  }) async {
    final replies = <LocalReply?>[];
    final ids = <String>{};
    for (final item in items) {
      if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
      LocalReply? reply;
      try {
        reply = await model.reply(
          history: const [],
          input: inferenceText(item),
          localNow: localNow,
          stop: stop,
        );
        final fields = reply.draft?.keeper;
        if (fields == null || !ids.add(fields.id)) reply = null;
      } catch (_) {
        reply = null;
      }
      if (stop.isCancelled) throw const FormatException('Запрос остановлен.');
      replies.add(reply);
    }
    return replies;
  }

  static DateTime? exactDue(TaskSuggestion? draft) {
    final k = draft?.keeper;
    if (k == null || k.paused || k.locked || k.needsTitle) return null;
    final date = k.resolvedDate, clock = k.resolvedTime;
    if (date == null || clock == null) return null;
    return DateTime(date.year, date.month, date.day, clock.hour, clock.minute);
  }

  static bool sameMinute(DateTime a, DateTime b) =>
      a.year == b.year &&
      a.month == b.month &&
      a.day == b.day &&
      a.hour == b.hour &&
      a.minute == b.minute;
}

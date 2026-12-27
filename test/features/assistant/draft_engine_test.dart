import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

void main() {
  const engine = TemplateDraftEngine();
  final evening = DateTime(2026, 12, 31, 23, 55);

  test(
    'explicit local slot crosses year; notes and bullets keep their order',
    () {
      final draft = engine.prepare(
        'Завтра в 08:15 — Позвонить\r\nСпросить про встречу\r\n- Проверить адрес\r\n• Назначить время',
        localNow: evening,
      );
      expect(draft.title, 'Позвонить');
      expect(draft.localDue, DateTime(2027, 1, 1, 8, 15));
      expect(draft.notes, 'Спросить про встречу');
      expect(draft.checklist, ['Проверить адрес', 'Назначить время']);
    },
  );

  test(
    'arbitrary or negated text stays literal, never schedules or deletes',
    () {
      final draft = engine.prepare(
        'Не напоминай завтра в 09:00',
        localNow: evening,
      );
      expect(draft.localDue, isNull);
      expect(draft.title, 'Не напоминай завтра в 09:00');
    },
  );

  test(
    'invalid explicit time or empty bullet is rejected, never normalized',
    () {
      for (final text in [
        'Сегодня 24:00 — Позвонить',
        'Завтра 09:67 — Урок',
        'Задача\n- ',
        '   ',
      ]) {
        expect(
          () => engine.prepare(text, localNow: evening),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'suggestions are finite, immutable, and trimmed at adapter boundary',
    () {
      expect(() => TaskSuggestion(title: 'x' * 201), throwsFormatException);
      expect(
        () => TaskSuggestion(title: 'x', checklist: List.filled(25, 'a')),
        throwsFormatException,
      );
      expect(
        () => engine.prepare('a' * 2001, localNow: evening),
        throwsFormatException,
      );
      final items = [' один '];
      final draft = TaskSuggestion(title: ' дело ', checklist: items);
      items.clear();
      expect(draft.title, 'дело');
      expect(draft.checklist, ['один']);
      expect(() => draft.checklist.clear(), throwsUnsupportedError);
    },
  );
}

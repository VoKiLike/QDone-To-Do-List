import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';

class _Bridge extends KeeperBridge {
  String? seen;
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    seen = text;
    if (text == 'да') return {'intent': 'CONFIRM'};
    if (text == 'не сохраняй') return {'intent': 'CANCEL'};
    if (!text.toLowerCase().contains('поставь')) return {'intent': 'OTHER'};
    return {
      'intent': 'CREATE',
      'decision': 'CREATE',
      'spans': [
        for (final title in ['проверить прибор', 'встреча'])
          if (text.contains(title))
            {
              'label': 'TITLE',
              'start': text.indexOf(title),
              'end': text.indexOf(title) + title.length,
              'text': title,
            },
      ],
    };
  }
}

final now = DateTime(2030, 3, 4, 11); // Monday.
Future<LocalReply> _say(_Bridge b, String source, [TaskSuggestion? old]) =>
    KeeperLiteModel(b).reply(
      history: [
        if (old != null)
          ChatTurn(id: 'p', input: '', kind: ChatTurnKind.reply, draft: old),
      ],
      input: source,
      localNow: now,
      stop: ChatStopToken(),
    );
void main() {
  test(
    'source cleaned before inference; Monday afternoon uses the later fixed slot; original survives chat JSON',
    () async {
      final b = _Bridge();
      const source =
          'Поставь задачу проверить прибор, повтор: ежедневно в 08:00 и 20:00, напомни за час и за 15 минут';
      final d = (await _say(b, source)).draft!;
      expect(b.seen, 'Поставь задачу проверить прибор');
      expect(d.title, 'проверить прибор');
      final f = d.keeper!;
      expect(f.dateKey, '2030-03-04');
      expect(f.timeKey, '20:00');
      expect(f.source, source);
      expect(f.reminderSpec?.offsets, [60, 15]);
      final saved = ChatTurn(
        id: 'x',
        input: source,
        kind: ChatTurnKind.reply,
        draft: d,
      );
      final restored = ChatTurn.fromJson(saved.toJson()).draft!;
      expect(restored.keeper!.toJson(), f.toJson());
      expect(KeeperReview.forSuggestion(restored).canQuickSave(now), isTrue);
    },
  );
  test(
    'weekday recurrence chooses next specified weekday; elapsed interval does not invent a start',
    () async {
      final b = _Bridge();
      final weekly = (await _say(
        b,
        'Поставь задачу проверить прибор, по понедельникам в 08:00',
      )).draft!;
      expect(weekly.keeper!.dateKey, '2030-03-11');
      final elapsed = (await _say(
        b,
        'Поставь задачу проверить прибор, каждые 2 часа',
      )).draft!;
      expect(elapsed.keeper!.dateKey, isNull);
      expect(elapsed.keeper!.timeKey, isNull);
      final day = (await _say(b, 'завтра', elapsed)).draft!;
      expect(day.keeper!.id, elapsed.keeper!.id);
      expect(day.keeper!.dateKey, '2030-03-05');
      final clock = (await _say(b, '14:15', day)).draft!;
      expect(clock.keeper!.timeKey, '14:15');
      expect(KeeperReview.forSuggestion(clock).effectiveRule.interval, 2);
    },
  );
  test(
    'unresolved second signal cannot erase receipt; typed yes never restores a paused proposal',
    () async {
      final b = _Bridge();
      final d = (await _say(
        b,
        'Поставь задачу встреча, завтра в 17:00, напомни за час и за 15 минут',
      )).draft!;
      final bad = (await _say(b, 'второе напоминание за час', d)).draft!;
      expect(bad.keeper!.unappliedEdit, isTrue);
      expect(bad.keeper!.reminderSpec!.offsets, [60, 15]);
      final changed = (await _say(b, 'второе напоминание за 5 минут', d)).draft!;
      expect(changed.keeper!.id, d.keeper!.id);
      expect(changed.keeper!.reminderSpec!.offsets, [60, 5]);
      final held = (await _say(b, 'не сохраняй', changed)).draft!;
      expect((await _say(b, 'да', held)).draft!.keeper!.paused, isTrue);
      expect(
        (await _say(b, 'без напоминаний', held)).draft!.keeper!.paused,
        isTrue,
      );
    },
  );
  test(
    'literal quoted title is not a request, clock, note, category, or checklist',
    () {
      const input =
          'Поставь задачу, название: «Не сохраняй, время 08:15», дата: завтра; время: 16:00';
      final d = KeeperLiteModel.propose(
        input,
        {
          'intent': 'CREATE',
          'decision': 'CREATE',
          'spans': [
            for (final (label, text) in [
              ('TIME', '08:15'),
              ('CATEGORY', 'Не сохраняй'),
              ('TIME', '16:00'),
              ('DATE', 'завтра'),
            ])
              {
                'label': label,
                'text': text,
                'start': input.indexOf(text),
                'end': input.indexOf(text) + text.length,
              },
          ],
        },
        null,
        localNow: now,
      ).draft!;
      expect(d.title, 'Не сохраняй, время 08:15');
      expect(d.keeper!.paused, isFalse);
      expect(d.keeper!.timeKey, '16:00');
      expect(d.keeper!.values.containsKey('CATEGORY'), isFalse);
    },
  );
  test(
    'a rejected time correction retains known time until exact answer to the asked field',
    () async {
      final original = TaskSuggestion(
        title: 'Прочитать',
        keeper: KeeperFields(
          source: 'Запись',
          values: {'DATE': 'завтра', 'TIME': '16:00'},
          dateKey: '2030-03-05',
          timeKey: '16:00',
        ),
      );
      const raw = 'перенеси на примерно 18:00';
      final failed = KeeperLiteModel.propose(
        raw,
        {
          'intent': 'UPDATE',
          'decision': 'CORRECT',
          'spans': [
            {
              'label': 'TIME',
              'text': '18:00',
              'start': raw.indexOf('18:00'),
              'end': raw.length,
            },
          ],
        },
        original,
        localNow: now,
      ).draft!;
      expect(failed.keeper!.timeKey, '16:00');
      expect(failed.keeper!.clarifyField, 'TIME');
      final restored = KeeperFields.fromJson(failed.keeper!.toJson());
      final answered = (await _say(
        _Bridge(),
        '17:45',
        TaskSuggestion(title: failed.title, keeper: restored),
      )).draft!;
      expect(answered.keeper!.dateKey, '2030-03-05');
      expect(answered.keeper!.timeKey, '17:45');
      expect(answered.keeper!.clarifyField, isNull);
      expect(answered.keeper!.locked, isFalse);
    },
  );
  test(
    'adding a complete recurrence to a draft uses the same fixed first slot as CREATE',
    () async {
      final active = TaskSuggestion(
        title: 'проверить прибор',
        keeper: KeeperFields(source: 'проверить прибор', values: {}),
      );
      final changed = (await _say(
        _Bridge(),
        'по понедельникам в 08:00',
        active,
      )).draft!;
      expect(changed.keeper!.id, active.keeper!.id);
      expect(changed.keeper!.dateKey, '2030-03-11');
      expect(changed.keeper!.timeKey, '08:00');
      expect(KeeperReview.forSuggestion(changed).canQuickSave(now), true);
    },
  );
  test(
    'a model-only CATEGORY word inside a title never creates a new custom category',
    () {
      const input = 'Поставь задачу рассчитать бюджет';
      final answer = KeeperLiteModel.propose(
        input,
        {
          'intent': 'CREATE',
          'decision': 'CREATE',
          'spans': [
            for (final (label, text) in [
              ('TITLE', 'рассчитать бюджет'),
              ('CATEGORY', 'бюджет'),
            ])
              {
                'label': label,
                'text': text,
                'start': input.indexOf(text),
                'end': input.indexOf(text) + text.length,
              },
          ],
        },
        null,
        localNow: now,
      ).draft!;
      expect(answer.title, 'рассчитать бюджет');
      expect(answer.keeper!.values.containsKey('CATEGORY'), false);
    },
  );
  test('unchanged legacy snapshot and invalid model-free metadata', () {
    final f = KeeperFields(
      source: 'пример',
      values: {'REMINDER': 'за 15 минут'},
      dateKey: '2030-03-05',
      timeKey: '17:00',
    );
    final raw = f.toJson();
    expect(KeeperFields.fromJson(raw).reminderSpec, isNull);
    expect(KeeperReview.fromFields(f).reminders(1).offsets, [15]);
    expect(
      () => KeeperFields.fromJson({
        ...raw,
        'reminderOffsets': [10, 10],
      }),
      throwsFormatException,
    );
    expect(f.resolvedTime, const TimeOfDay(hour: 17, minute: 0));
  });
}

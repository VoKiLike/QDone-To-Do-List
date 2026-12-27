import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_calendar.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';

class B extends KeeperBridge {
  B({this.intent = 'CREATE', this.auth = 'NONE', this.title = true});
  final String intent;
  final String? auth;
  final bool title;
  @override
  Future<Map<Object?, Object?>> predict(String s, String c) async => {
    'intent': intent,
    'decision': intent == 'CREATE' ? 'CREATE' : 'OTHER',
    if (auth != null) 'authorization': auth,
    'spans': [
      for (final (k, t) in [
        ('DATE', 'завтра'),
        ('TIME', '19:30'),
        if (title) ('TITLE', 'проверить сургуч'),
      ])
        if (s.contains(t))
          {
            'label': k,
            'text': t,
            'start': s.indexOf(t),
            'end': s.indexOf(t) + t.length,
          },
    ],
  };
}

final now = DateTime(2030, 7, 10, 9);
Future<LocalReply> say(B b, String text, [TaskSuggestion? old]) =>
    KeeperLiteModel(b).reply(
      history: [
        if (old != null)
          ChatTurn(id: 'c', input: '', kind: ChatTurnKind.reply, draft: old),
      ],
      input: text,
      localNow: now,
      stop: ChatStopToken(),
    );
void main() {
  test(
    'remove only reminder signals, not the matching task; global hold remains binding',
    () async {
      final old = TaskSuggestion(
        title: 'Другое дело',
        keeper: KeeperFields(
          source: 'Старая карточка',
          values: {'DATE': 'завтра', 'TIME': '15:45', 'PRIORITY': 'высокий'},
          dateKey: '2030-07-11',
          timeKey: '15:45',
        ),
      );
      final d = (await say(
        B(),
        'Убери все напоминания, но оставь саму задачу как есть',
        old,
      )).draft!;
      expect(d.keeper!.id, old.keeper!.id);
      expect(d.keeper!.reminderSpec!.offsets, isEmpty);
      expect(d.keeper!.values, old.keeper!.values);
      expect(d.keeper!.paused, isFalse);
      final stop = (await say(
        B(),
        'Убери все напоминания, но не сохраняй',
        old,
      )).draft!;
      expect(stop.keeper!.paused, isTrue);
      expect(stop.keeper!.reminderSpec, isNull);
    },
  );
  test(
    'only grounded natural creation can preserve the incomplete schedule when there is no active card',
    () async {
      const cmd = 'Завтра в 19:30 проверить сургуч, повтор: каждые 2';
      final a = (await say(B(), cmd)).draft!;
      expect(a.title, 'проверить сургуч');
      expect(a.keeper!.pending.keys, ['REPEAT']);
      expect(KeeperReview.forSuggestion(a).canQuickSave(now), isFalse);
      final b = (await say(B(), 'дня', a)).draft!;
      expect(b.keeper!.id, a.keeper!.id);
      expect(b.keeper!.pending, isEmpty);
      expect(b.keeper!.repeatRule!.interval, 2);
      for (final bad in [
        B(auth: null),
        B(auth: 'COMMIT'),
        B(intent: 'OTHER'),
      ]) {
        expect((await say(bad, cmd)).draft, isNull);
      }
      final old = TaskSuggestion(
        title: 'Другое дело',
        keeper: KeeperFields(source: 'Старая карточка', values: {}),
      );
      final rejected = (await say(B(), cmd, old)).draft!;
      expect(rejected.keeper!.id, old.keeper!.id);
      expect(rejected.title, old.title);
      expect(rejected.keeper!.pending, isEmpty);
    },
  );
  test(
    'exact HH:MM before title colon retains minutes; seconds, invalid minutes and partial hours cannot materialize',
    () {
      final good = KeeperCalendar.phrases(
        'Завтра в 15:43: проверить сургуч',
        dateSpan: 'завтра',
        timeSpan: '15:43',
        titleSpan: 'проверить сургуч',
        anchor: now,
        update: false,
      );
      expect(KeeperCalendar.timeKey(good.time), '15:43');
      for (final clock in [
        '15:43:50',
        '15:43: 50',
        '15:76',
        '15:4',
        '15:437',
      ]) {
        final bad = KeeperCalendar.phrases(
          'Завтра в $clock проверить сургуч',
          dateSpan: 'завтра',
          timeSpan: '15',
          titleSpan: 'проверить сургуч',
          anchor: now,
          update: false,
        );
        expect(bad.time, isNull, reason: clock);
        expect(bad.attemptedTime, isTrue, reason: clock);
        expect(bad.date, 'завтра');
      }
      final q = KeeperCalendar.phrases(
        'Завтра в 16:10, заметка: «в 15:43:55»',
        dateSpan: 'завтра',
        timeSpan: '16:10',
        anchor: now,
        update: false,
      );
      expect(KeeperCalendar.timeKey(q.time), '16:10');
    },
  );
}

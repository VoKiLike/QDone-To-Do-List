import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/keeper_reminder_spec.dart';
import 'package:qdone/features/assistant/domain/keeper_timed_action.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';

class _Bridge extends KeeperBridge {
  _Bridge(this.result);
  final Map<Object?, Object?> Function(String) result;
  final seen = <String>[];
  @override
  Future<Map<Object?, Object?>> predict(String s, String c) async {
    seen.add(s);
    return result(s);
  }
}

final now = DateTime(2026, 12, 31, 13, 54);
const subject = 'пересадить алоэ';
const message = 'Поставь напоминание сегодня в 14:00, пересадить алоэ.';
Map<Object?, Object?> parsed(
  String s, {
  String title = subject,
  String date = 'сегодня',
  String time = '14:00',
  String intent = 'CREATE',
  String decision = 'CREATE',
  String authorization = 'NONE',
}) => {
  'intent': intent,
  'decision': decision,
  'authorization': authorization,
  'spans': [
    for (final pair in [('TITLE', title), ('DATE', date), ('TIME', time)])
      {
        'label': pair.$1,
        'text': pair.$2,
        'start': s.indexOf(pair.$2),
        'end': s.indexOf(pair.$2) + pair.$2.length,
      },
  ],
};
Future<LocalReply> _reply(
  _Bridge bridge,
  String s, {
  List<ChatTurn> history = const [],
}) => KeeperLiteModel(
  bridge,
).reply(history: history, input: s, localNow: now, stop: ChatStopToken());
ChatTurn seed({
  bool saved = false,
  bool paused = false,
  bool discarded = false,
}) => ChatTurn(
  id: 'prior',
  input: 'собрать набор',
  kind: ChatTurnKind.reply,
  saved: saved,
  discarded: discarded,
  draft: TaskSuggestion(
    title: 'собрать набор',
    checklist: [],
    keeper: KeeperFields(
      id: 'old-id',
      source: 'собрать набор',
      locked: paused,
      dateKey: '2027-01-03',
      timeKey: '17:06',
      values: {'DATE': '3 января', 'TIME': '17:06'},
      reminderSpec: KeeperReminderSpec([15]),
    ),
  ),
);
void main() {
  test(
    'nominal command produces editable on-time reminder, including date after the prefix; stores original and sends it unchanged to native',
    () async {
      final b = _Bridge(parsed), r = await _reply(b, message);
      expect(b.seen, [message]);
      final d = r.draft!, k = d.keeper!;
      expect(d.title, subject);
      expect(k.source, message);
      expect(k.locked, isFalse);
      expect(k.dateKey, '2026-12-31');
      expect(k.timeKey, '14:00');
      expect(k.reminderSpec?.offsets, [0]);
      expect(KeeperReview.forSuggestion(d).reminders(15).offsets, [0]);
      expect(r.text, contains('Проверьте'));
    },
  );
  test(
    'title before schedule; weekday/date with calendar year rollover; explicit alternate-at-command',
    () async {
      const variants = [
        (
          'Создай напоминание пересадить алоэ сегодня в 14:00',
          'сегодня',
          '2026-12-31',
        ),
        (
          'Установи мне напоминание на 1 января в 14:00 пересадить алоэ',
          '1 января',
          '2027-01-01',
        ),
      ];
      for (final v in variants) {
        final b = _Bridge((s) => parsed(s, date: v.$2)),
            d = (await _reply(b, v.$1)).draft!;
        expect(b.seen, [v.$1]);
        expect(d.keeper?.dateKey, v.$3);
        expect(d.keeper?.timeKey, '14:00');
        expect(d.title, subject);
        expect(d.keeper?.reminderSpec?.offsets, [0]);
      }
    },
  );
  test(
    'separate explicit relative reminder policy wins: do not add unrequested third or same-time alarm',
    () async {
      const full =
          'Поставь напоминание сегодня в 14:00 пересадить алоэ, напомни за час и за 15 минут';
      final b = _Bridge(parsed), d = (await _reply(b, full)).draft!;
      expect(d.keeper?.source, full);
      expect(d.keeper?.reminderSpec?.offsets, [60, 15]);
      expect(d.keeper?.timeKey, '14:00');
      expect(
        b.seen.single,
        'Поставь напоминание сегодня в 14:00 пересадить алоэ',
      );
    },
  );
  test(
    'a grounded date/time alone cannot invent creation authority or a complete title',
    () async {
      final bad = [
        (String s) => parsed(s, title: 'пересадить'),
        (String s) => parsed(s, intent: 'OTHER', decision: 'OTHER'),
        (String s) => parsed(s, intent: 'UPDATE', decision: 'CORRECT'),
        (String s) => parsed(s, authorization: 'CONFIRM'),
        (String s) => parsed(s, time: '14:05'),
        (String s) => {...parsed(s), 'spans': []},
      ];
      for (final f in bad) {
        final b = _Bridge(f);
        expect((await _reply(b, message)).draft, isNull);
        expect(b.seen, [message]);
      }
    },
  );
  test(
    'inactive saved/discarded proposal is never mutated; open or paused card does not get a fresh absolute substitution',
    () async {
      for (final prior in [seed(saved: true), seed(discarded: true)]) {
        final d = (await _reply(
          _Bridge(parsed),
          message,
          history: [prior],
        )).draft!;
        expect(d.keeper?.id, isNot('old-id'));
        expect(prior.draft?.keeper?.timeKey, '17:06');
      }
      for (final prior in [seed(), seed(paused: true)]) {
        final b = _Bridge(parsed),
            d = (await _reply(b, message, history: [prior])).draft!;
        expect(d.title, 'собрать набор');
        expect(d.keeper?.id, 'old-id');
        expect(d.keeper?.timeKey, '17:06');
        expect(d.keeper?.reminderSpec?.offsets, [15]);
        expect(b.seen, isEmpty);
      }
    },
  );
  test(
    'absolute grammar excludes quotes, past/incomplete/ambiguous alternatives, non-creation, offsets and punctuation ambiguity',
    () {
      for (final s in [
        'Поставь напоминание сегодня в 14:00.',
        'Поставь напоминание сегодня в 08:00 пересадить алоэ.',
        'Поставь напоминание сегодня в 14:72 пересадить алоэ.',
        'Поставь напоминание сегодня в 14:00 или 15:00, пересадить алоэ.',
        'Поставь напоминание сегодня в 14:00 пересадить алоэ завтра.',
        'Поставь напоминание за час и за 15 минут.',
        'Без напоминаний.',
        'Добавь второе напоминание за 5 минут.',
        'Перенеси напоминание сегодня в 14:00 пересадить алоэ.',
        'Не ставь напоминание сегодня в 14:00 пересадить алоэ.',
        'Например, «Поставь напоминание сегодня в 14:00, пересадить алоэ».',
        'Поставь напоминание сегодня в 14:00 пересадить алоэ?',
        'Поставь напоминание сегодня в 14:00 якобы пересадить алоэ.',
        'Поставь напоминание сегодня в 14:00 пересадить алоэ, если дадут горшок',
      ]) {
        expect(KeeperTimedAction.parse(s, now), isNull, reason: s);
      }
    },
  );
  test(
    'genuine offset settings retain actual values; malformed settings stay unclear',
    () {
      for (final pair in [
        ('Поставь напоминание за час и за 15 минут.', [60, 15]),
        ('Добавь второе напоминание за 5 минут.', [15, 5]),
        ('Без напоминаний.', <int>[]),
      ]) {
        expect(
          KeeperReminderEdit.parse(
            pair.$1,
          )?.apply(KeeperReminderSpec([15])).offsets,
          pair.$2,
        );
      }
      expect(
        () =>
            KeeperReminderEdit.parse('Поставь напоминание за сколько-нибудь.'),
        throwsFormatException,
      );
    },
  );
}

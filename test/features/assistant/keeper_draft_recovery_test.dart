import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

final _clock = DateTime(2030, 3, 5);
TaskSuggestion _seed() => TaskSuggestion(
  title: 'Отнести книгу',
  notes: 'В библиотеку',
  checklist: ['Найти билет'],
  keeper: KeeperFields(
    source: 'Отнести книгу завтра в 09:00',
    values: {'DATE': 'завтра', 'TIME': '09:00'},
    dateKey: '2030-03-06',
    timeKey: '09:00',
    descriptionText: 'В библиотеку',
  ),
);

final class _FollowUp extends KeeperBridge {
  String? seen;
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    seen = context;
    return {
      'intent': 'UPDATE',
      'decision': 'CORRECT',
      'authorization': 'NONE',
      'spans': [
        {
          'label': 'TIME',
          'text': '14:00',
          'start': text.indexOf('14:00'),
          'end': text.indexOf('14:00') + 5,
        },
      ],
    };
  }
}

ChatTurn _turn(String id, TaskSuggestion draft) =>
    ChatTurn(id: id, input: 'тест', kind: ChatTurnKind.reply, draft: draft);

void main() {
  test(
    'unrecognized edits preserve the complete prior snapshot, provenance and current revision after restart',
    () {
      final prior = _seed();
      final reply = KeeperLiteModel.propose('Ой, там иначе вообще', {
        'intent': 'OTHER',
      }, prior);
      final d = reply.draft!;
      expect(d.title, prior.title);
      expect(d.notes, prior.notes);
      expect(d.checklist, prior.checklist);
      expect(d.localDue, prior.localDue);
      final k = d.keeper!, original = prior.keeper!;
      expect(k.values, original.values);
      expect(k.descriptionText, original.descriptionText);
      expect(k.source, original.source);
      expect(k.id, original.id);
      expect(k.revision, 2);
      expect(k.dateKey, original.dateKey);
      expect(k.timeKey, original.timeKey);
      final oldTurn = _turn('a', prior), current = _turn('b', d);
      final restored = ChatTurn.fromJson(current.toJson());
      expect(restored.draft!.keeper!.unappliedEdit, true);
      final thread = ChatThread(id: 'c', turns: [oldTurn, restored]);
      expect(thread.isCurrent(oldTurn), isFalse);
      expect(thread.isCurrent(restored), isTrue);
    },
  );

  test(
    'failed correction can be followed by a good edit but explicit CANCEL and old unknown lock remain hard-paused',
    () async {
      final prior = _seed();
      final refused = KeeperLiteModel.propose('Книжку как-нибудь', {
        'intent': 'OTHER',
      }, prior).draft!;
      final confirmed = KeeperLiteModel.propose('Верно', {
        'intent': 'CONFIRM',
      }, refused).draft!;
      expect(confirmed.keeper!.unappliedEdit, isTrue);
      final bridge = _FollowUp();
      final model = KeeperLiteModel(bridge);
      final fixed = (await model.reply(
        history: [_turn('2', confirmed)],
        input: 'Перенеси на 14:00',
        localNow: _clock,
        stop: ChatStopToken(),
      )).draft!;
      expect(fixed.keeper!.timeKey, '14:00');
      expect(fixed.keeper!.locked, isFalse);
      expect(fixed.keeper!.dateKey, prior.keeper!.dateKey);
      expect(fixed.checklist, prior.checklist);
      final cancelled = KeeperLiteModel.propose('Не сохраняй', {
        'intent': 'OTHER',
      }, fixed).draft!;
      final repeated = KeeperLiteModel.propose('Ну да', {
        'intent': 'CONFIRM',
      }, cancelled).draft!;
      expect(repeated.keeper!.paused, isTrue);
      expect(repeated.keeper!.unappliedEdit, isFalse);
      final old = KeeperFields.fromJson({
        ...prior.keeper!.toJson(),
        'locked': true,
      });
      expect(old.paused, isTrue);
    },
  );

  test(
    'failed/stopped turn does not lose context and cannot revive a closed draft',
    () async {
      final open = _turn('a', _seed());
      const failure = ChatTurn(
        id: 'b',
        input: 'ошибка',
        kind: ChatTurnKind.failed,
      );
      const stopped = ChatTurn(
        id: 'c',
        input: 'стоп',
        kind: ChatTurnKind.stopped,
      );
      final bridge = _FollowUp(), model = KeeperLiteModel(bridge);
      for (final turn in [
        open,
        open.update(kind: ChatTurnKind.reply, saved: true),
        open.update(kind: ChatTurnKind.reply, discarded: true),
      ]) {
        final result = await model.reply(
          history: [turn, failure, stopped],
          input: 'Перенеси на 14:00',
          localNow: _clock,
          stop: ChatStopToken(),
        );
        if (turn.saved || turn.discarded) {
          expect(bridge.seen, isEmpty);
          expect(result.draft, isNull);
        } else {
          expect(bridge.seen, contains('Отнести книгу'));
          expect(result.draft!.keeper!.timeKey, '14:00');
        }
      }
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/local_chat_store.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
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

  test(
    'uncertainty is not an explicit pause and cannot become the draft title',
    () {
      for (final s in [
        'Пока не знаю',
        'Я пока не понял, в какой день',
        'Пока не решила',
      ]) {
        final result = KeeperLiteModel.propose(s, {
          'intent': 'UPDATE',
          'decision': 'CORRECT',
          'spans': [
            {'label': 'TITLE', 'start': 0, 'end': s.length, 'text': s},
          ],
        }, _seed()).draft!;
        expect(result.keeper!.unappliedEdit, isTrue);
        expect(result.keeper!.paused, isFalse);
        expect(result.title, 'Отнести книгу');
      }
      for (final s in [
        'Пока не сохраняй',
        'Пока не добавляйте',
        'Пока не нужно менять время',
      ]) {
        final result = KeeperLiteModel.propose(s, {
          'intent': 'OTHER',
        }, _seed()).draft!;
        expect(result.keeper!.paused, isTrue, reason: s);
        expect(result.keeper!.unappliedEdit, isFalse);
      }
      final denied = KeeperLiteModel.propose('Описание: «', {
        'intent': 'OTHER',
        'authorization': 'CANCEL',
      }, _seed()).draft!;
      expect(denied.keeper!.paused, isTrue);
    },
  );

  testWidgets(
    'a persisted 1.0.0 hard hold requires an explicit resume; resume never saves',
    (tester) async {
      final store = LocalChatStore.memory();
      final seed = _seed();
      final held = TaskSuggestion(
        title: seed.title,
        notes: seed.notes,
        checklist: seed.checklist,
        keeper: KeeperFields.fromJson({
          ...seed.keeper!.toJson(),
          'locked': true,
        }),
      );
      final turn = _turn('legacy', held);
      await store.save(ChatThread(id: 'chat', turns: [turn]));
      await store.select('chat');
      var writes = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AssistantWorkspace(
              store: store,
              clock: () => _clock,
              onReview: (_) async => false,
              onSaveKeeper: (d, isCurrent) async {
                expect(isCurrent(), isTrue);
                expect(d.keeper!.revision, 2);
                writes++;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final resume = find.text('Вернуть к редактированию');
      await tester.ensureVisible(resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();
      expect(writes, 0);
      expect(resume, findsNothing);
      final current = store.load('chat')!.turns.single;
      expect(current.draft!.keeper!.paused, isFalse);
      expect(current.draft!.title, seed.title);
      final save = find.byKey(const ValueKey('assistant-review'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(save, findsNothing);
    },
  );
}

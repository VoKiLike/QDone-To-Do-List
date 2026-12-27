import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/keeper_batch.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

final class _Model implements LocalConversationModel {
  @override
  String get displayName => 'Тест';
  final calls = <String>[];
  @override
  Future<LocalReply> reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
  }) async {
    expect(history, isEmpty);
    calls.add(input);
    if (input.contains('отказ')) return LocalReply(text: 'Не понял');
    return LocalReply(
      draft: TaskSuggestion(
        title: input,
        keeper: KeeperFields(
          source: input,
          values: const {},
          dateKey: '2030-01-03',
          timeKey: '14:00',
        ),
      ),
    );
  }
}

void main() {
  test('explicit numbered group and nested checklist stay distinct', () {
    final parsed = KeeperBatch.parse(
      'Создай две задачи:\n1. Купить продукты\n- хлеб\n- молоко\n2) Отправить письмо',
    )!;
    expect(parsed.items, [
      'Купить продукты\n- хлеб\n- молоко',
      'Отправить письмо',
    ]);
    expect(
      KeeperBatch.parse(
        'Поставь задачу продукты, подзадачи:\n1. хлеб\n2. молоко',
      ),
      isNull,
    );
    expect(KeeperBatch.parse('Купить хлеб и молоко'), isNull);
    expect(KeeperBatch.parse('Поставь задачу «Купить; проверить»'), isNull);
    expect(
      KeeperBatch.parse(
        'Поставь задачу «Купить; проверить»; создай задачу позвонить',
      )!.items.length,
      2,
    );
    expect(
      KeeperBatch.parse(
        'Поставь задачу купить\n- хлеб\nСоздай задачу позвонить',
      )!.items,
      ['Поставь задачу купить\n- хлеб', 'Создай задачу позвонить'],
    );
  });
  test(
    'ambiguous count, naked numbered lists, empty and duplicate tasks fail closed',
    () {
      for (final s in [
        'Создай задачи: купить хлеб и молоко',
        'Создай 6 задач: купить хлеб и молоко',
        'Создай шесть задач: купить хлеб и молоко',
        'Создай три задачи:\n1. купить хлеб\n2. купить молоко',
        'Создай задачи:\n1. A\n3. B',
        'Создай задачи:\n1. A\n2. A',
        'Создай задачи:\n1. A\n2. B\n3. C\n4. D\n5. E\n6. F',
        '1. Купить хлеб\n2. Купить молоко',
        'Создай задачи:\n1. A\nB\n2. C',
        'Поставь задачу A; добавь задачу B; ещё что-то',
      ]) {
        expect(() => KeeperBatch.parse(s), throwsFormatException, reason: s);
      }
    },
  );
  test('only explicit target is valid, exact minute not duration', () {
    expect(KeeperBatch.target('Задача №2: перенеси на 15:45')!.index, 2);
    expect(
      KeeperBatch.target('Задача №2: перенеси на 15:45')!.input,
      'перенеси на 15:45',
    );
    expect(KeeperBatch.target('вторая задача'), isNull);
    expect(
      KeeperBatch.sameMinute(
        DateTime(2030, 1, 3, 14),
        DateTime(2030, 1, 3, 14, 0, 30),
      ),
      isTrue,
    );
    expect(
      KeeperBatch.sameMinute(
        DateTime(2030, 1, 3, 14),
        DateTime(2030, 1, 4, 14),
      ),
      isFalse,
    );
    expect(
      KeeperBatch.sameMinute(
        DateTime(2030, 1, 3, 14),
        DateTime(2030, 1, 3, 14, 1),
      ),
      isFalse,
    );
  });
  test(
    'isolated inference and per-item inert failure; stop cancels before any new member',
    () async {
      final batch = KeeperBatch.parse(
        'Создай задачи:\n1. купить\n2. отказ\n3. продать',
      )!;
      final model = _Model();
      final replies = await batch.propose(
        model: model,
        localNow: DateTime(2030),
        stop: ChatStopToken(),
      );
      expect(model.calls, [
        'Создай задачу купить',
        'Создай задачу отказ',
        'Создай задачу продать',
      ]);
      expect(replies[0]!.draft, isNotNull);
      expect(replies[1], isNull);
      expect(replies[2]!.draft, isNotNull);
      final stop = ChatStopToken()..cancel();
      await expectLater(
        batch.propose(model: model, localNow: DateTime(2030), stop: stop),
        throwsFormatException,
      );
      expect(model.calls.length, 3);
    },
  );
  test(
    'batch revision, closed card and read-only routing survive persisted history',
    () {
      final draft = TaskSuggestion(
        title: 'первая',
        keeper: KeeperFields(source: 'первая', values: const {}),
      );
      final old = ChatTurn(
        id: 'a',
        input: 'первая',
        kind: ChatTurnKind.reply,
        draft: draft,
        batchId: 'a4d5fb75-5165-4380-b1a0-925ee46f6f7a',
        batchIndex: 1,
        batchCount: 2,
        batchCreationId: 'b4d5fb75-5165-4380-b1a0-925ee46f6f7a',
      );
      final next = ChatTurn(
        id: 'b',
        input: 'новая',
        kind: ChatTurnKind.reply,
        draft: TaskSuggestion(title: 'первая', keeper: draft.keeper!.next()),
        batchId: 'a4d5fb75-5165-4380-b1a0-925ee46f6f7a',
        batchIndex: 1,
        batchCount: 2,
        batchCreationId: 'b4d5fb75-5165-4380-b1a0-925ee46f6f7a',
      );
      final query = const ChatTurn(
        id: 'q',
        input: 'что сегодня?',
        kind: ChatTurnKind.reply,
        answer: 'Нет записей',
        readOnlyQuery: true,
      );
      final thread = ChatThread(
        id: 'chat',
        turns: [
          old,
          next,
          query,
        ].map((t) => ChatTurn.fromJson(Map<String, dynamic>.from(t.toJson()))),
      );
      expect(thread.requiresBatchTarget, isTrue);
      expect(
        () => ChatTurn.fromJson({
          ...old.toJson(),
          'batchCreationId': 'not-valid',
        }),
        throwsFormatException,
      );
      expect(
        thread
            .replace(next.update(kind: ChatTurnKind.reply, saved: true))
            .requiresBatchTarget,
        isFalse,
      );
      expect(thread.latestBatchId, 'a4d5fb75-5165-4380-b1a0-925ee46f6f7a');
      expect(
        thread.batchMember('a4d5fb75-5165-4380-b1a0-925ee46f6f7a', 1)?.id,
        'b',
      );
      expect(
        thread
            .batchMember('a4d5fb75-5165-4380-b1a0-925ee46f6f7a', 1)
            ?.batchCreationId,
        'b4d5fb75-5165-4380-b1a0-925ee46f6f7a',
      );
      expect(thread.isCurrent(old), isFalse);
      expect(
        thread
            .replace(next.update(kind: ChatTurnKind.reply, saved: true))
            .batchMember('a4d5fb75-5165-4380-b1a0-925ee46f6f7a', 1),
        isNull,
      );
      expect(
        thread
            .replace(next.update(kind: ChatTurnKind.reply, discarded: true))
            .batchMember('a4d5fb75-5165-4380-b1a0-925ee46f6f7a', 1),
        isNull,
      );
    },
  );
}

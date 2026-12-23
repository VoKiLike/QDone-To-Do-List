import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';

Map<String, Object?> prediction(
  String text,
  String intent,
  Map<String, String> labels, {
  String? decision,
}) {
  return {
    'intent': intent,
    'decision': decision ?? (intent == 'UPDATE' ? 'CORRECT' : 'CREATE'),
    'spans': [
      for (final e in labels.entries)
        {
          'label': e.key,
          'start': text.indexOf(e.value),
          'end': text.indexOf(e.value) + e.value.length,
          'text': e.value,
        },
    ],
  };
}

TaskSuggestion seed(String title) => KeeperLiteModel.propose(
  title,
  prediction(title, 'CREATE', {'TITLE': title}),
  null,
).draft!;
ChatTurn turn(String id, TaskSuggestion d) =>
    ChatTurn(id: id, input: d.title, kind: ChatTurnKind.reply, draft: d);

class _DialogBridge extends KeeperBridge {
  final contexts = <String>[];
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    contexts.add(context);
    if (text == 'Купить молоко в 10:00') {
      return prediction(text, 'CREATE', {
        'TITLE': 'Купить молоко',
        'TIME': '10:00',
      });
    }
    if (text == 'Нет, в 14:00') {
      return prediction(text, 'UPDATE', {'TIME': '14:00'});
    }
    return {'intent': 'CONFIRM', 'decision': 'APPROVE', 'spans': []};
  }
}

void main() {
  testWidgets(
    'a typed correction and approval update one current card; only a tap reaches review',
    (tester) async {
      final bridge = _DialogBridge();
      final selected = <TaskSuggestion>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.indigo(),
          home: Scaffold(
            body: AssistantWorkspace(
              model: KeeperLiteModel(bridge),
              availability: KeeperAvailability.ready,
              onReview: (d) async {
                selected.add(d);
                return true;
              },
            ),
          ),
        ),
      );
      final note = find.byKey(const ValueKey('assistant-note')),
          send = find.byKey(const ValueKey('assistant-send'));
      for (final input in [
        'Купить молоко в 10:00',
        'Нет, в 14:00',
        'Да, верно',
      ]) {
        await tester.enterText(note, input);
        await tester.pumpAndSettle();
        await tester.tap(send);
        await tester.pumpAndSettle();
      }
      expect(selected, isEmpty);
      expect(bridge.contexts[0], isEmpty);
      expect(bridge.contexts[1], contains('10:00'));
      expect(bridge.contexts[2], contains('14:00'));
      final review = find.byKey(const ValueKey('assistant-review'));
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(selected.single.title, 'Купить молоко');
      expect(selected.single.keeper!.revision, 3);
      expect(selected.single.keeper!.values['TIME'], '14:00');
      expect(review, findsNothing);
    },
  );

  test(
    'CREATE keeps draft fields incl Unicode and original sentence; typed agreement does not save',
    () {
      const t =
          '🙂 завтра в 09:00 купить молоко, приоритет высокий, категория работа';
      final d = KeeperLiteModel.propose(
        t,
        prediction(t, 'CREATE', {
          'TITLE': 'купить молоко',
          'DATE': 'завтра',
          'TIME': '09:00',
          'PRIORITY': 'высокий',
          'CATEGORY': 'работа',
        }),
        null,
      ).draft!;
      expect(
        d.keeper!.values.keys,
        containsAll(['DATE', 'TIME', 'PRIORITY', 'CATEGORY']),
      );
      expect(d.localDue, isNull);
      final yes = KeeperLiteModel.propose('Да, верно', {
        'intent': 'CONFIRM',
      }, d);
      expect(yes.draft!.keeper!.id, d.keeper!.id);
      expect(yes.draft!.keeper!.revision, 2);
      expect(yes.text, contains('не меняет план'));
    },
  );
  test(
    'specific correction changes only current draft, old revision cannot be consumed or revived by restore',
    () {
      final prior = seed('купить молоко');
      final other = seed('позвонить маме');
      const t = 'Ой, не на 10:00, а на 14:00';
      final d = KeeperLiteModel.propose(
        t,
        prediction(t, 'UPDATE', {'OLD_TIME': '10:00', 'TIME': '14:00'}),
        prior,
      ).draft!;
      expect(d.title, prior.title);
      expect(d.keeper!.values['TIME'], '14:00');
      final t1 = turn('1', prior), t2 = turn('2', d), t3 = turn('3', other);
      final chat = ChatThread(id: 'chat', turns: [t1, t2, t3]);
      expect(chat.isCurrent(t1), false);
      expect(chat.isCurrent(t2), true);
      expect(chat.isCurrent(t3), true);
      final restored = ChatTurn.fromJson(t2.toJson());
      expect(chat.isCurrent(restored), true);
      expect(
        chat
            .replace(t2.update(kind: ChatTurnKind.reply, saved: true))
            .isCurrent(t1),
        false,
      );
      expect(
        chat
            .replace(t2.update(kind: ChatTurnKind.reply, discarded: true))
            .isCurrent(t2),
        false,
      );
    },
  );
  test(
    'typed pause, cancel, missing parameters and uncertain decision hold; raw text cannot discard',
    () {
      final d = seed('проверить план');
      for (final input in ['пока не сохраняй', 'отмени этот черновик']) {
        final reply = KeeperLiteModel.propose(input, {'intent': 'CANCEL'}, d);
        expect(reply.draft!.keeper!.locked, true);
        expect(reply.draft!.title, d.title);
      }
      const t = 'В семь или восемь';
      expect(
        KeeperLiteModel.propose(
          t,
          prediction(t, 'UPDATE', {'TIME': 'семь'}),
          d,
        ).draft!.keeper!.locked,
        true,
      );
      expect(
        KeeperLiteModel.propose(
          'исправь время',
          prediction('исправь время', 'UPDATE', {}, decision: 'HOLD'),
          d,
        ).draft!.keeper!.locked,
        true,
      );
      expect(
        KeeperLiteModel.propose(
          'исправь время',
          prediction('исправь время', 'UPDATE', {}),
          null,
        ).draft,
        isNull,
      );
    },
  );
  test('corrupt offsets cannot point into another UTF-16 substring', () {
    expect(
      () => KeeperLiteModel.propose('🙂 купить хлеб', {
        'intent': 'CREATE',
        'decision': 'CREATE',
        'spans': [
          {'label': 'TITLE', 'start': 1, 'end': 6, 'text': 'хлеб'},
        ],
      }, null),
      throwsFormatException,
    );
  });
  testWidgets(
    'ambiguous clock demands an explicit date AND time; input text alone cannot open the task form',
    (tester) async {
      KeeperReview? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  result = await reviewKeeper(
                    ctx,
                    KeeperFields(
                      source: 'в полвосьмого проверить',
                      values: {'TIME': 'в полвосьмого'},
                    ),
                  );
                },
                child: const Text('Review'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('Выбрать точную дату'), findsOneWidget);
      expect(find.text('Выбрать точное время'), findsOneWidget);
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Открыть форму'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Назад'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    },
  );
}

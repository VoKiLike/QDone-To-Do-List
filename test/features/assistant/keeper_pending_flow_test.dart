import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_attention.dart';

class _Bridge extends KeeperBridge {
  @override
  Future<Map<Object?, Object?>> predict(String s, String context) async {
    if (s.contains('не сохраняй') || s.contains('не понял')) {
      return {'intent': 'CANCEL'};
    }
    if (s == 'да') return {'intent': 'CONFIRM'};
    // Imperfect real models can misclassify an unknown answer as CREATE.
    return {
      'intent': 'CREATE',
      'decision': 'CREATE',
      'authorization': 'NONE',
      'spans': [
        for (final (label, text) in [
          ('TITLE', 'сверить накладную'),
          ('DATE', 'завтра'),
          ('TIME', '19:30'),
        ])
          if (s.contains(text))
            {
              'label': label,
              'text': text,
              'start': s.indexOf(text),
              'end': s.indexOf(text) + text.length,
            },
      ],
    };
  }
}

final now = DateTime(2030, 7, 10, 9);
Future<LocalReply> reply(String input, [TaskSuggestion? active]) =>
    KeeperLiteModel(_Bridge()).reply(
      history: [
        if (active != null)
          ChatTurn(
            id: 'old',
            input: '',
            kind: ChatTurnKind.reply,
            draft: active,
          ),
      ],
      input: input,
      localNow: now,
      stop: ChatStopToken(),
    );
void main() {
  test(
    'ordinary confusion is reversible even on native CANCEL; a genuine refusal remains binding',
    () async {
      final initial = (await reply(
        'Создай задачу сверить накладную, завтра в 19:30',
      )).draft!;
      final confusion = (await reply('Я не понял...', initial)).draft!;
      expect(confusion.keeper!.id, initial.keeper!.id);
      expect(confusion.keeper!.paused, isFalse);
      expect(confusion.keeper!.unappliedEdit, isTrue);
      expect(confusion.keeper!.timeKey, '19:30');
      final hold = (await reply('я не понял, не сохраняй', confusion)).draft!;
      expect(hold.keeper!.paused, isTrue);
      expect((await reply('не понял', hold)).draft!.keeper!.paused, isTrue);
    },
  );
  test(
    'unresolved repeat preserves source, ID, exact date/time; reload and short unit complete only that field',
    () async {
      const raw =
          'Создай задачу сверить накладную, завтра в 19:30, повтор: каждые 2';
      final a = (await reply(raw)).draft!;
      expect(a.title, 'сверить накладную');
      expect(a.keeper!.pending.keys, ['REPEAT']);
      expect(a.keeper!.dateKey, '2030-07-11');
      expect(a.keeper!.timeKey, '19:30');
      final restored = KeeperFields.fromJson(a.keeper!.toJson());
      expect(restored.pending, a.keeper!.pending);
      final view = KeeperReview.forSuggestion(a);
      expect(view.remaining.containsKey(TaskFormField.repeat), isTrue);
      expect(view.canQuickSave(now), isFalse);
      final no = (await reply('какой угодно', a)).draft!;
      expect(no.keeper!.id, a.keeper!.id);
      expect(no.keeper!.pending, restored.pending);
      final yes = (await reply('да', no)).draft!;
      expect(KeeperReview.forSuggestion(yes).canQuickSave(now), isFalse);
      final b = (await reply('дня', yes)).draft!;
      expect(b.keeper!.id, a.keeper!.id);
      expect(b.keeper!.revision, greaterThan(yes.keeper!.revision));
      expect(b.keeper!.pending, isEmpty);
      expect(b.keeper!.dateKey, a.keeper!.dateKey);
      expect(b.keeper!.timeKey, a.keeper!.timeKey);
      expect(b.keeper!.repeatRule!.interval, 2);
      expect(b.keeper!.repeatRule!.intervalUnit, RecurrenceIntervalUnit.days);
      expect(KeeperReview.forSuggestion(b).canQuickSave(now), isTrue);
    },
  );
  test(
    'pending reminder accepts only its own clear answer; calendar answer alone must not release save',
    () async {
      final a = (await reply(
        'Создай задачу сверить накладную, завтра в 19:30, напомни за',
      )).draft!;
      expect(a.keeper!.pending.keys, ['REMINDER']);
      final x = (await reply('не сохраняй', a)).draft!;
      expect(x.keeper!.paused, isTrue);
      expect(
        (await reply('за 20 минут', x)).draft?.keeper?.paused,
        isNot(false),
      );
      final b = (await reply('за 20 минут', a)).draft!;
      expect(b.keeper!.id, a.keeper!.id);
      expect(b.keeper!.pending, isEmpty);
      expect(b.keeper!.reminderSpec!.offsets, [20]);
      expect(b.title, a.title);
    },
  );
  test(
    'local schedule-field guard allows one explicit other edit; global hold wins',
    () async {
      final a = (await reply(
        'Создай задачу сверить накладную, завтра в 19:30',
      )).draft!;
      final b = (await reply('время не меняй, напомни за 30 минут', a)).draft!;
      expect(b.keeper!.id, a.keeper!.id);
      expect(b.keeper!.reminderSpec!.offsets, [30]);
      expect(b.keeper!.timeKey, '19:30');
      expect(b.keeper!.paused, isFalse);
      final c = (await reply('не сохраняй, напомни за 15 минут', b)).draft!;
      expect(c.keeper!.paused, isTrue);
      expect(c.keeper!.reminderSpec!.offsets, [30]);
    },
  );
  test(
    'an exact date plus time and recognized reminder are one atomic change, never a new task',
    () async {
      final a = (await reply(
        'Создай задачу сверить накладную, завтра в 19:30',
      )).draft!;
      final b = (await reply(
        'перенеси на послезавтра в 15:10, напомни за 40 минут',
        a,
      )).draft!;
      expect(b.keeper!.id, a.keeper!.id);
      expect(b.title, a.title);
      expect(b.keeper!.dateKey, '2030-07-12');
      expect(b.keeper!.timeKey, '15:10');
      expect(b.keeper!.reminderSpec!.offsets, [40]);
    },
  );
}

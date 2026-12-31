import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

typedef _Predict = Map<Object?, Object?> Function(String, String);

class _Bridge extends KeeperBridge {
  _Bridge(this.answer);
  final _Predict answer;
  final inputs = <String>[];
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    inputs.add(text);
    return answer(text, context);
  }
}

final now = DateTime(2031, 5, 6, 8);
TaskSuggestion old({bool paused = false}) => TaskSuggestion(
  title: 'Отнести карту в архив',
  notes: 'Дом 7',
  checklist: const ['Упаковать'],
  keeper: KeeperFields(
    source: 'Отнести карту в архив',
    values: const {'PRIORITY': 'высокий', 'DATE': 'завтра', 'TIME': '08:40'},
    dateKey: '2031-05-07',
    timeKey: '08:40',
    locked: paused,
  ),
);
Map<String, Object?> prediction(
  String source,
  String intent,
  String decision,
  List<(String, String)> slots, {
  String auth = 'NONE',
}) => {
  'intent': intent,
  'decision': decision,
  'authorization': auth,
  'spans': [
    for (final (label, text) in slots)
      {
        'label': label,
        'text': text,
        'start': source.indexOf(text),
        'end': source.indexOf(text) + text.length,
      },
  ],
};
Future<LocalReply> _say(
  String text,
  _Bridge b, {
  TaskSuggestion? active,
  bool saved = false,
  bool discarded = false,
}) => KeeperLiteModel(b).reply(
  input: text,
  localNow: now,
  stop: ChatStopToken(),
  history: [
    if (active != null)
      ChatTurn(
        id: 'dialog',
        input: '',
        kind: ChatTurnKind.reply,
        draft: active,
        saved: saved,
        discarded: discarded,
      ),
  ],
);

void main() {
  test(
    'single literal DATE or TIME changes only its own field and same revision chain',
    () async {
      for (final (source, field, literal) in [
        ('Время: 13:47', 'TIME', '13:47'),
        ('Дату: послезавтра', 'DATE', 'послезавтра'),
      ]) {
        final a = old();
        final b = _Bridge(
          (t, c) => prediction(t, 'UPDATE', 'CREATE', [(field, literal)]),
        );
        final d = (await _say(source, b, active: a)).draft!;
        expect(d.keeper!.id, a.keeper!.id);
        expect(d.keeper!.revision, a.keeper!.revision + 1);
        expect(d.keeper!.locked, isFalse);
        expect(d.keeper!.source, source);
        expect(d.title, a.title);
        expect(d.notes, a.notes);
        expect(d.checklist, a.checklist);
        expect(
          d.keeper!.dateKey,
          field == 'DATE' ? '2031-05-08' : a.keeper!.dateKey,
        );
        expect(
          d.keeper!.timeKey,
          field == 'TIME' ? '13:47' : a.keeper!.timeKey,
        );
        expect(d.keeper!.values, {...a.keeper!.values, field: literal});
      }
    },
  );

  test(
    'add one exact operand to visible draft despite contradictory CREATE decision',
    () async {
      final a = old();
      for (final intent in ['UPDATE', 'CREATE']) {
        const t = 'Допиши пункт: «замерить проём»';
        final b = _Bridge(
          (s, c) =>
              prediction(s, intent, 'CREATE', [('SUBTASK', 'замерить проём')]),
        );
        final d = (await _say(t, b, active: a)).draft!;
        expect(d.checklist, [...a.checklist, 'замерить проём']);
        expect(d.keeper!.id, a.keeper!.id);
        expect(d.keeper!.values, a.keeper!.values);
        expect(d.keeper!.dateKey, a.keeper!.dateKey);
        expect(d.keeper!.source, t);
      }
    },
  );

  test(
    'ambiguous, losing extra evidence, destructive, paused, hold and auth do not soften',
    () async {
      for (final (source, decision, auth, slots, paused)
          in <(String, String, String, List<(String, String)>, bool)>[
            (
              'Время: 16:43 или 16:44',
              'CREATE',
              'NONE',
              [('TIME', '16:43')],
              false,
            ),
            (
              'Время: 16:45',
              'CREATE',
              'NONE',
              [('TIME', '16:45'), ('TITLE', 'Время')],
              false,
            ),
            (
              'Убери пункт Упаковать',
              'CREATE',
              'NONE',
              [('REMOVE_SUBTASK', 'Упаковать')],
              false,
            ),
            (
              'Допиши пункт: заметки',
              'HOLD',
              'NONE',
              [('SUBTASK', 'заметки')],
              false,
            ),
            (
              'Допиши пункт: заметки',
              'CREATE',
              'CANCEL',
              [('SUBTASK', 'заметки')],
              false,
            ),
            (
              'Допиши пункт: заметки',
              'CREATE',
              'NONE',
              [('SUBTASK', 'заметки')],
              true,
            ),
          ]) {
        final a = old(paused: paused);
        final d = (await _say(
          source,
          _Bridge(
            (s, c) => prediction(s, 'UPDATE', decision, slots, auth: auth),
          ),
          active: a,
        )).draft!;
        expect(d.keeper!.id, a.keeper!.id);
        expect(d.keeper!.values, a.keeper!.values);
        expect(d.keeper!.timeKey, a.keeper!.timeKey);
        expect(d.title, a.title);
        expect(d.checklist, a.checklist);
      }
    },
  );

  test(
    'missing single operand does not create an unrelated new task',
    () async {
      final a = old();
      final d = (await _say(
        'Перенеси на завтра или субботу',
        _Bridge(
          (s, c) => prediction(s, 'CREATE', 'CREATE', [
            ('TITLE', 'Перенеси'),
            ('DATE', 'завтра'),
          ]),
        ),
        active: a,
      )).draft!;
      expect(d.keeper!.id, a.keeper!.id);
      expect(d.keeper!.unappliedEdit, isTrue);
      expect(d.title, a.title);
      expect(d.keeper!.values, a.keeper!.values);
    },
  );

  test(
    'explicit separate action requires independent CREATE, carries no draft fields',
    () async {
      final a = old();
      const text = 'Отдельная задача: очистить витрину';
      final b = _Bridge(
        (s, c) => c.isNotEmpty
            ? prediction(s, 'UPDATE', 'CORRECT', [
                ('TITLE', 'очистить витрину'),
              ])
            : prediction(s, 'CREATE', 'CREATE', [
                ('TITLE', 'очистить витрину'),
              ]),
      );
      final d = (await _say(text, b, active: a)).draft!;
      expect(b.inputs, [text, 'очистить витрину']);
      expect(d.title, 'очистить витрину');
      expect(d.keeper!.id, isNot(a.keeper!.id));
      expect(d.keeper!.revision, 1);
      expect(d.keeper!.source, text);
      expect(d.keeper!.values, isEmpty);
      expect(d.checklist, isEmpty);
      expect(d.keeper!.timeKey, isNull);
    },
  );
  test(
    'fresh query without a grounded second opinion preserves prior editable draft',
    () async {
      final a = old();
      const text = 'Новая задача: уточнить маршрут';
      final d = (await _say(
        text,
        _Bridge(
          (s, c) => prediction(s, 'UPDATE', 'CORRECT', [('TITLE', 'маршрут')]),
        ),
        active: a,
      )).draft!;
      expect(d.keeper!.id, a.keeper!.id);
      expect(d.title, a.title);
      expect(d.keeper!.unappliedEdit, isTrue);
    },
  );
  test('closed targets cannot be recovered or modified', () async {
    for (final discarded in [false, true]) {
      final d = (await _say(
        'Допиши пункт: сверить окна',
        _Bridge(
          (s, c) =>
              prediction(s, 'UPDATE', 'CREATE', [('SUBTASK', 'сверить окна')]),
        ),
        active: old(),
        saved: !discarded,
        discarded: discarded,
      )).draft;
      expect(d, isNull);
    }
  });
  test(
    'literal action is preserved without vocative or polite wrapper',
    () async {
      const source = 'Кипер, слушай, мне нужно измерить проём завтра';
      final d = (await _say(
        source,
        _Bridge(
          (s, c) => prediction(s, 'CREATE', 'CREATE', [
            ('TITLE', 'измерить проём'),
            ('DATE', 'завтра'),
          ]),
        ),
      )).draft!;
      expect(d.title, 'измерить проём');
      expect(d.keeper!.dateKey, '2031-05-07');
      expect(d.keeper!.source, source);
    },
  );
  test(
    'explicit examples are inert, ordinary quoted titles and negated infinitives are not examples',
    () async {
      for (final input in [
        'Цитата: «Отменяй черновик»',
        'Вот пример запроса: "Запиши помыть стул".',
      ]) {
        final a = old();
        final b = _Bridge(
          (s, c) => throw StateError('A literal example must not execute'),
        );
        final d = (await _say(input, b, active: a)).draft!;
        expect(b.inputs, isEmpty);
        expect(d.keeper!.id, a.keeper!.id);
        expect(d.keeper!.values, a.keeper!.values);
        expect(d.keeper!.paused, isFalse);
        expect((await _say(input, b)).draft, isNull);
      }
      for (final (source, title) in [
        ('Поставь задачу не забыть ключ', 'не забыть ключ'),
        ('Создай задачу, название: «Пример команды»', 'Пример команды'),
      ]) {
        final d = (await _say(
          source,
          _Bridge(
            (s, c) => prediction(s, 'CREATE', 'CREATE', [('TITLE', title)]),
          ),
        )).draft!;
        expect(d.title, title);
      }
    },
  );
  test(
    'unrecognized explicit authorization never grants CREATE or UPDATE',
    () async {
      final a = old();
      final b = _Bridge(
        (s, c) => prediction(
          s,
          c.isEmpty ? 'CREATE' : 'UPDATE',
          c.isEmpty ? 'CREATE' : 'CORRECT',
          [('TITLE', 'помыть стул')],
          auth: 'APPROVE',
        ),
      );
      expect((await _say('помыть стул', b)).draft, isNull);
      final d = (await _say('помыть стул', b, active: a)).draft!;
      expect(d.keeper!.id, a.keeper!.id);
      expect(d.title, a.title);
      expect(d.keeper!.values, a.keeper!.values);
    },
  );
  test(
    'preposition is structural only if exact native operand has the same date',
    () async {
      final a = old();
      final d = (await _say(
        'Перенеси на послезавтра',
        _Bridge(
          (s, c) =>
              prediction(s, 'UPDATE', 'CREATE', [('DATE', 'послезавтра')]),
        ),
        active: a,
      )).draft!;
      expect(d.keeper!.id, a.keeper!.id);
      expect(d.keeper!.dateKey, '2031-05-08');
      expect(d.keeper!.timeKey, a.keeper!.timeKey);
      expect(d.keeper!.locked, isFalse);
    },
  );
  test('named clock correction never uses a date operand as a clock', () async {
    final a = old();
    final d = (await _say(
      'Поменяй время этой задачи на 16:09',
      _Bridge((s, c) => prediction(s, 'UPDATE', 'CREATE', [('TIME', '16:09')])),
      active: a,
    )).draft!;
    expect(d.keeper!.id, a.keeper!.id);
    expect(d.keeper!.dateKey, a.keeper!.dateKey);
    expect(d.keeper!.timeKey, '16:09');
    final bad = (await _say(
      'Поменяй дату на 16:09',
      _Bridge((s, c) => prediction(s, 'CREATE', 'CREATE', [('TIME', '16:09')])),
      active: a,
    )).draft!;
    expect(bad.keeper!.id, a.keeper!.id);
    expect(bad.keeper!.values, a.keeper!.values);
    expect(bad.keeper!.unappliedEdit, isTrue);
  });
}

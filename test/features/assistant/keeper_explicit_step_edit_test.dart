import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_explicit_step_edit.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

const _source = 'Подготовить лабораторию';
TaskSuggestion _draft({
  List<String>? steps,
  bool locked = false,
  bool missingTitle = false,
}) => TaskSuggestion(
  title: missingTitle ? '' : _source,
  notes: 'Место: мастерская',
  localDue: DateTime(2027, 2, 4, 17, 15),
  checklist:
      steps ?? ['Проверить розетки', 'Найти кабель', 'Подписать ведомость'],
  keeper: KeeperFields(
    source: _source,
    id: 'draft-step-test',
    revision: 3,
    values: {
      'DATE': '04.02.2027',
      'TIME': '17:15',
      'CATEGORY': 'Работа',
      'PRIORITY': 'высокий',
      'REPEAT': 'еженедельно',
      'REMINDER': 'за 15 минут',
    },
    dateKey: '2027-02-04',
    timeKey: '17:15',
    locked: locked,
    needsTitle: missingTitle,
  ),
);
Map<String, Object> _prediction(
  String text,
  String intent, {
  String decision = 'CORRECT',
  String authorization = 'NONE',
  Map<String, String> labels = const {},
}) => {
  'intent': intent,
  'decision': decision,
  'authorization': authorization,
  'spans': [
    for (final e in labels.entries)
      {
        'label': e.key,
        'text': e.value,
        'start': text.indexOf(e.value),
        'end': text.indexOf(e.value) + e.value.length,
      },
  ],
};
TaskSuggestion? _edit(
  String input,
  TaskSuggestion? draft, {
  String intent = 'UPDATE',
  String decision = 'CORRECT',
  String authorization = 'NONE',
  Map<String, String> labels = const {},
}) => KeeperLiteModel.propose(
  input,
  _prediction(
    input,
    intent,
    decision: decision,
    authorization: authorization,
    labels: labels,
  ),
  draft,
  localNow: DateTime(2027, 2, 1),
).draft;
void _unchanged(TaskSuggestion after, TaskSuggestion before) {
  expect(after.title, before.title);
  expect(after.notes, before.notes);
  expect(after.localDue, before.localDue);
  expect(after.keeper!.id, before.keeper!.id);
  expect(after.keeper!.revision, before.keeper!.revision + 1);
  expect(after.keeper!.dateKey, before.keeper!.dateKey);
  expect(after.keeper!.timeKey, before.keeper!.timeKey);
  expect(after.keeper!.values.toString(), before.keeper!.values.toString());
  expect(after.keeper!.needsTitle, before.keeper!.needsTitle);
}

void main() {
  test(
    'explicit add/remove/replace revise only one existing draft and preserve ordered fields',
    () {
      final original = _draft();
      const add = 'Добавь ещё подзадачу «Проверить запасные лампы»';
      final a = _edit(
        add,
        original,
        labels: {'SUBTASK': 'Проверить запасные лампы'},
      )!;
      expect(
        a.checklist.join('|'),
        'Проверить розетки|Найти кабель|Подписать ведомость|Проверить запасные лампы',
      );
      _unchanged(a, original);
      expect(a.keeper!.source, add);
      expect(a.keeper!.locked, false);
      const remove = 'Убери подзадачу найти кабель';
      final b = _edit(remove, a, labels: {'REMOVE_SUBTASK': 'найти кабель'})!;
      expect(
        b.checklist.join('|'),
        'Проверить розетки|Подписать ведомость|Проверить запасные лампы',
      );
      _unchanged(b, a);
      const replace =
          'Замени подзадачу «Подписать ведомость» на «Напечатать бланк»';
      final c = _edit(
        replace,
        b,
        labels: {
          'REMOVE_SUBTASK': 'Подписать ведомость',
          'SUBTASK': 'Напечатать бланк',
        },
      )!;
      expect(
        c.checklist.join('|'),
        'Проверить розетки|Напечатать бланк|Проверить запасные лампы',
      );
      _unchanged(c, b);
      final d = _edit('Вместо проверить розетки — Осмотреть щит', c)!;
      expect(
        d.checklist.join('|'),
        'Осмотреть щит|Напечатать бланк|Проверить запасные лампы',
      );
      _unchanged(d, c);
      expect(
        original.checklist.join('|'),
        'Проверить розетки|Найти кабель|Подписать ведомость',
      );
    },
  );
  test(
    'unknown, duplicate, contradictory and nonexact reference never mutates checklist',
    () {
      final prior = _draft();
      for (final input in [
        'Убери подзадачу кабель',
        'Убери подзадачу первую',
        'Убери подзадачу Найти кабель или Проверить розетки',
        'Замени подзадачу Найти кабель на Проверить розетки',
        'Добавь подзадачу Проверить розетки',
        'Добавь подзадачу покрасить дверь и ещё удали подзадачу Найти кабель',
        'Замени подзадачу Найти кабель на другой на столе',
        'Добавь подзадачу «незакрытые кавычки',
        'Добавь пунктир',
        'Добавь шагомер',
        'Добавь пунктами',
        'Добавь подзадачу ещёбатареи',
        'Добавь подзадачу покрасить дверь, время: 15:00',
      ]) {
        final result = _edit(input, prior)!;
        expect(
          result.checklist.join('|'),
          prior.checklist.join('|'),
          reason: input,
        );
        expect(result.keeper!.locked, true, reason: input);
        _unchanged(result, prior);
      }
      final duplicate = _draft(steps: ['Снять табличку', 'снять табличку']);
      expect(
        _edit('Удали подзадачу Снять табличку', duplicate)!.checklist.length,
        2,
      );
      final full = _draft(steps: List.generate(24, (i) => 'Элемент $i'));
      expect(
        _edit('Добавь подзадачу заклеить конверт', full)!.checklist.length,
        24,
      );
    },
  );
  test(
    'negative or nonaction confirmations do not mutate a draft even on UPDATE/CORRECT',
    () {
      final prior = _draft();
      for (final input in [
        'Не удаляй подзадачу Найти кабель',
        'Пока не меняй список',
        'Не надо добавлять подзадачу новый фонарь',
        'Не трогай подзадачу Проверить розетки',
        'Оставь всё как есть',
      ]) {
        final result = _edit(
          input,
          prior,
          labels: input.contains('Найти кабель')
              ? {'REMOVE_SUBTASK': 'Найти кабель'}
              : {},
        )!;
        expect(result.checklist.join('|'), prior.checklist.join('|'));
        expect(result.keeper!.locked, true);
        _unchanged(result, prior);
      }
    },
  );
  test(
    'model gates, active/locked state, competing spans and title clarification guard',
    () {
      const text = 'Добавь подзадачу взять линейку';
      final prior = _draft();
      expect(_edit(text, null), isNull);
      for (final (intent, decision, auth) in [
        ('CREATE', 'CREATE', 'NONE'),
        ('UPDATE', 'HOLD', 'NONE'),
        ('UPDATE', 'CORRECT', 'APPROVE'),
        ('UPDATE', 'CORRECT', 'CANCEL'),
      ]) {
        final result = _edit(
          text,
          prior,
          intent: intent,
          decision: decision,
          authorization: auth,
        )!;
        expect(result.checklist.join('|'), prior.checklist.join('|'));
        expect(result.keeper!.locked, true);
      }
      final locked = _draft(locked: true);
      expect(
        _edit(text, locked)!.checklist.join('|'),
        locked.checklist.join('|'),
      );
      expect(
        _edit(
          text,
          prior,
          labels: {'REMOVE_SUBTASK': 'взять линейку'},
        )!.checklist.join('|'),
        prior.checklist.join('|'),
      );
      final malformed = _edit(
        text,
        prior,
        labels: {'TITLE': 'Добавь подзадачу'},
      )!;
      expect(malformed.checklist.join('|'), prior.checklist.join('|'));
      final unnamed = _draft(missingTitle: true);
      final partial = _edit(text, unnamed)!;
      expect(partial.keeper!.needsTitle, true);
      expect(partial.title, '');
      expect(partial.checklist.last, 'взять линейку');
      expect(
        KeeperExplicitStepEdit.looksLike('Добавь задачу проверить витрину'),
        false,
      );
    },
  );
}

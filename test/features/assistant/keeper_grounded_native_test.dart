import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/keeper_source_category.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

final _now = DateTime(2031, 4, 8, 8);

Map<Object?, Object?> _native(
  String input,
  List<(String, String)> slots, {
  String intent = 'CREATE',
  String? decision,
  String authorization = 'NONE',
}) => {
  'intent': intent,
  'decision': decision ?? (intent == 'UPDATE' ? 'CORRECT' : 'CREATE'),
  'authorization': authorization,
  'spans': [
    for (final (label, text) in slots)
      {
        'label': label,
        'text': text,
        'start': input.indexOf(text),
        'end': input.indexOf(text) + text.length,
      },
  ],
};

TaskSuggestion _draft() => TaskSuggestion(
  title: 'Осмотреть макет',
  notes: 'Место: стенд',
  checklist: ['Измерить основу'],
  keeper: KeeperFields(
    source: 'Осмотреть макет',
    values: {'PRIORITY': 'высокий', 'CATEGORY': 'Работа'},
    dateKey: '2031-04-09',
    timeKey: '14:00',
  ),
);

class _Bridge extends KeeperBridge {
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async =>
      _native(text, [('TITLE', 'Проверить стенд')]);
}

void main() {
  test(
    'source-proven introduction does not override an exact native title',
    () {
      for (final wrapper in [
        'У меня задача',
        'Мне надо',
        'Мне нужно',
        'Нужно',
        'Надо будет',
        'Задача:',
        'На повестке',
        'Занеси',
        'Запланировать',
        'Запиши в задачи',
      ]) {
        const title = 'перенести монитор на стенд';
        final source = '$wrapper $title завтра в 12:34';
        final reply = KeeperLiteModel.propose(
          source,
          _native(source, [
            ('TITLE', title),
            ('DATE', 'завтра'),
            ('TIME', '12:34'),
          ]),
          null,
          localNow: _now,
        );
        expect(reply.draft?.title, title, reason: source);
        expect(reply.draft?.keeper?.dateKey, '2031-04-09');
        expect(reply.draft?.keeper?.timeKey, '12:34');
      }
      const explicit = 'Завтра в 15:12 создай задачу Проверь кабели';
      expect(
        KeeperLiteModel.propose(
          explicit,
          _native(explicit, [
            ('TITLE', 'Проверь кабели'),
            ('DATE', 'Завтра'),
            ('TIME', '15:12'),
          ]),
          null,
          localNow: _now,
        ).draft!.title,
        'Проверь кабели',
      );
      // No commander-removal when the native model actually named the whole
      // literal phrase, or an imperative fragment not equal to the residue.
      const literal = 'Завтра надо записать инструкции';
      expect(
        KeeperLiteModel.propose(
          literal,
          _native(literal, [
            ('TITLE', 'надо записать инструкции'),
            ('DATE', 'Завтра'),
          ]),
          null,
          localNow: _now,
        ).draft!.title,
        'надо записать инструкции',
      );
    },
  );

  test('numbered checklist ends at separately labeled schedule after period', () {
    const source =
        'Создай задачу разобрать шкаф. Подзадачи: 1) снять полки 2) сложить крепёж. Дата: завтра; время: 15:10';
    final draft = KeeperLiteModel.propose(
      source,
      _native(source, [
        ('TITLE', 'разобрать шкаф'),
        ('SUBTASK', 'снять полки'),
        ('SUBTASK', 'сложить крепёж'),
        ('DATE', 'завтра'),
        ('TIME', '15:10'),
      ]),
      null,
      localNow: _now,
    ).draft!;
    expect(draft.title, 'разобрать шкаф');
    expect(draft.checklist, ['снять полки', 'сложить крепёж']);
    expect(draft.keeper!.dateKey, '2031-04-09');
    expect(draft.keeper!.timeKey, '15:10');
  });

  test('adjacent native TITLE spans may join, but not over other fields', () {
    const source = 'Проверить комплект стенда, дата: завтра; время: 15:10';
    final draft = KeeperLiteModel.propose(
      source,
      _native(source, [
        ('TITLE', 'Проверить комплект'),
        ('TITLE', 'стенда'),
        ('DATE', 'завтра'),
        ('TIME', '15:10'),
      ]),
      null,
      localNow: _now,
    ).draft!;
    expect(draft.title, 'Проверить комплект стенда');
    expect(draft.keeper!.dateKey, '2031-04-09');
    expect(draft.keeper!.timeKey, '15:10');
    expect(draft.keeper!.locked, false);

    for (final (source, a, b) in [
      ('Осмотреть завтра макет', 'Осмотреть', 'макет'),
      ('Осмотреть макет, подписать акт', 'Осмотреть макет', 'подписать акт'),
      ('Осмотреть макет подписать акт', 'Осмотреть макет', 'подписать акт'),
      ('Осмотреть макет или стенд', 'Осмотреть макет', 'стенд'),
    ]) {
      expect(
        KeeperLiteModel.propose(
          source,
          _native(source, [('TITLE', a), ('TITLE', b)]),
          null,
          localNow: _now,
        ).draft,
        isNull,
        reason: source,
      );
    }
  });

  test('source-bound custom category needs its complete explicit span', () {
    const text = 'Проверить макет, в категорию Архив проектов';
    final draft = KeeperLiteModel.propose(
      text,
      _native(text, [
        ('TITLE', 'Проверить макет'),
        ('CATEGORY', 'Архив проектов'),
      ]),
      null,
      localNow: _now,
    ).draft!;
    expect(draft.title, 'Проверить макет');
    expect(draft.keeper!.values['CATEGORY'], 'Архив проектов');
    for (final (text, name) in [
      ('Осмотреть макет в категорию Архив проектов', 'Архив проектов'),
      ('Осмотреть макет, в категорию Архив проектов', 'Архив'),
      ('Осмотреть макет, в категорию не Архив', 'Архив'),
      ('Осмотреть макет, в категорию Архив или Работа', 'Архив'),
      ('Осмотреть макет, в категорию завтра', 'завтра'),
      ('Осмотреть макет, в категорию Архив база?', 'Архив база'),
    ]) {
      final start = text.indexOf(name);
      expect(
        KeeperSourceCategory.licensesCustomNative(
          text,
          start,
          start + name.length,
        ),
        false,
        reason: text,
      );
    }
  });

  test('fully parsed checklist edit tolerates native whole-command TITLE', () {
    final active = _draft();
    const text = 'Добавь подзадачу проверить расчёт';
    final raw = _native(text, [('TITLE', text)], intent: 'UPDATE');
    final reply = KeeperLiteModel.propose(text, raw, active, localNow: _now);
    expect(reply.draft!.title, active.title);
    expect(reply.draft!.notes, active.notes);
    expect(reply.draft!.checklist, ['Измерить основу', 'проверить расчёт']);
    expect(reply.draft!.keeper!.values, active.keeper!.values);
    expect(reply.draft!.keeper!.dateKey, active.keeper!.dateKey);
    expect(reply.draft!.keeper!.timeKey, active.keeper!.timeKey);
    expect(reply.draft!.keeper!.locked, false);
    expect(active.checklist, ['Измерить основу']);

    final refused = KeeperLiteModel.propose(
      text,
      _native(
        text,
        [('TITLE', text)],
        intent: 'UPDATE',
        authorization: 'CANCEL',
      ),
      active,
      localNow: _now,
    ).draft!;
    expect(refused.checklist, active.checklist);
    expect(refused.keeper!.locked, true);
    const mixed = 'Добавь подзадачу проверить расчёт, время: 17:00';
    final rejected = KeeperLiteModel.propose(
      mixed,
      _native(mixed, [('TITLE', mixed), ('TIME', '17:00')], intent: 'UPDATE'),
      active,
      localNow: _now,
    ).draft!;
    expect(rejected.checklist, active.checklist);
    expect(rejected.keeper!.timeKey, active.keeper!.timeKey);
    expect(rejected.keeper!.locked, true);
  });

  test(
    'opt-in trace captures actual post-parser native call and final draft',
    () async {
      const text = 'Проверить стенд, приоритет высокий, по энергии средняя';
      final events = <KeeperTraceEvent>[];
      final result = await KeeperLiteModel(_Bridge(), trace: events.add).reply(
        history: const [],
        input: text,
        localNow: _now,
        stop: ChatStopToken(),
      );
      expect(events.length, 2);
      final native = events.first as KeeperNativeTrace;
      expect(native.text, 'Проверить стенд');
      expect(native.context, '');
      expect(native.result['intent'], 'CREATE');
      expect(() => native.result['intent'] = 'CANCEL', throwsUnsupportedError);
      final draft = events.last as KeeperDraftTrace;
      expect(draft.source, text);
      expect(draft.proposal, same(result));
      expect(draft.proposal.draft!.keeper!.values['PRIORITY'], 'высокий');
      expect(draft.proposal.draft!.keeper!.energy?.name, 'medium');
    },
  );
}

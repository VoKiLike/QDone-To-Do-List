import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_explicit_steps.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_attention.dart';

final now = DateTime(2026, 12, 24, 21);
Map<String, Object?> spans(
  String input,
  List<(String, String)> values, {
  String intent = 'CREATE',
  String decision = 'CREATE',
}) => {
  'intent': intent,
  'decision': decision,
  'spans': [
    for (final (label, text) in values)
      {
        'label': label,
        'start': input.indexOf(text),
        'end': input.indexOf(text) + text.length,
        'text': text,
      },
  ],
};

void main() {
  test('explicit numbered list recovers all items from original text', () {
    const input =
        'На завтра в 09:20 подготовить стенд. Подзадача: 1. Взять проектор. 2. Найти стойку. 3. Открыть журнал';
    final draft = KeeperLiteModel.propose(
      input,
      spans(input, [
        ('DATE', 'завтра'),
        ('TIME', '09:20'),
        ('TITLE', 'подготовить стенд'),
        ('SUBTASK', 'Найти стойку'),
        ('CATEGORY', 'журнал'),
      ]),
      null,
      localNow: now,
    ).draft!;
    expect(draft.title, 'подготовить стенд');
    expect(draft.checklist, [
      'Взять проектор',
      'Найти стойку',
      'Открыть журнал',
    ]);
    expect(draft.keeper!.values.containsKey('CATEGORY'), false);
    expect(draft.keeper!.dateKey, '2026-12-25');
    expect(draft.keeper!.timeKey, '09:20');
  });
  test('list item clock is not parent deadline; explicit suffix remains', () {
    const input =
        'Подготовить стенд. Подзадачи: 1) взять провод в 10:00 2) вернуть микрофон; дата: завтра; время: 12:00';
    final draft = KeeperLiteModel.propose(
      input,
      spans(input, [
        ('TITLE', 'Подготовить стенд'),
        ('TIME', '10:00'),
        ('DATE', 'завтра'),
        ('TIME', '12:00'),
      ]),
      null,
      localNow: now,
    ).draft!;
    expect(draft.checklist, ['взять провод в 10:00', 'вернуть микрофон']);
    expect(draft.keeper!.timeKey, '12:00');
    expect(draft.keeper!.dateKey, '2026-12-25');
  });
  test(
    'numbered grammar does not interpret arbitrary dates, decimals or malformed list',
    () {
      expect(
        KeeperExplicitSteps.parse('проверить 1.12 и 2.12 в 10:20'),
        isNull,
      );
      expect(KeeperExplicitSteps.parse('версии 1.1 и 2.0'), isNull);
      expect(
        KeeperExplicitSteps.parse(
          'Чек-лист:\n1. найти утюг\n2. купить гель\n3. сложить в сумку',
        )!.items,
        ['найти утюг', 'купить гель', 'сложить в сумку'],
      );
      expect(
        KeeperExplicitSteps.parse(
          'Подзадачи: 1. проверить файл 2. проверить файл',
        )!.items,
        ['проверить файл', 'проверить файл'],
      );
      for (final input in [
        'Подзадачи: 1. взять файл 3. снять копию',
        'Подзадачи: 1. взять файл 1. снять копию',
        'Подзадачи: 1. взять файл 2) снять копию',
        'Подзадачи: 1. взять файл 2. не добавляй копию',
        'Подзадачи: 1. взять файл 2. дата: завтра',
      ]) {
        expect(
          () => KeeperExplicitSteps.parse(input),
          throwsFormatException,
          reason: input,
        );
      }
    },
  );
  test('explicit list never bypasses cancel, hold, destructive update', () {
    const input = 'Подзадачи: 1. взять провод 2. вернуть микрофон';
    for (final pair in [
      ('CREATE', 'HOLD'),
      ('CANCEL', 'CANCEL'),
      ('UPDATE', 'CORRECT'),
    ]) {
      final result = KeeperLiteModel.propose(
        input,
        spans(input, [], intent: pair.$1, decision: pair.$2),
        null,
        localNow: now,
      );
      expect(result.draft, isNull);
    }
  });
  test(
    'missing title is persisted and answered without losing date, time or steps',
    () {
      const input =
          'Завтра в 08:15. Подзадачи: 1. взять папку 2. проверить документы';
      final partial = KeeperLiteModel.propose(
        input,
        spans(input, [('DATE', 'Завтра'), ('TIME', '08:15')]),
        null,
        localNow: now,
      ).draft!;
      expect(partial.title, isEmpty);
      expect(partial.keeper!.needsTitle, true);
      expect(partial.checklist, ['взять папку', 'проверить документы']);
      expect(KeeperReview.forSuggestion(partial).canQuickSave(now), false);
      final serialized = ChatTurn(
        id: '1',
        input: input,
        kind: ChatTurnKind.reply,
        draft: partial,
      );
      final restored = ChatTurn.fromJson(
        Map<String, dynamic>.from(serialized.toJson()),
      ).draft!;
      final confirmed = KeeperLiteModel.propose('Да, верно', {
        'intent': 'CONFIRM',
      }, restored).draft!;
      expect(confirmed.keeper!.needsTitle, true);
      expect(confirmed.title, isEmpty);
      final named = KeeperLiteModel.propose('Название: Утренний осмотр', {
        'intent': 'OTHER',
      }, confirmed).draft!;
      expect(named.title, 'Утренний осмотр');
      expect(named.keeper!.id, partial.keeper!.id);
      expect(named.keeper!.revision, 3);
      expect(named.keeper!.needsTitle, false);
      expect(named.keeper!.dateKey, partial.keeper!.dateKey);
      expect(named.keeper!.timeKey, partial.keeper!.timeKey);
      expect(named.checklist, partial.checklist);
      expect(KeeperReview.forSuggestion(named).canQuickSave(now), true);
    },
  );
  test(
    'a cancellation cannot be turned into a title and clear title works',
    () {
      final partial = TaskSuggestion(
        title: '',
        checklist: ['проверить документы'],
        keeper: KeeperFields(source: 'проверка', values: {}, needsTitle: true),
      );
      final bare = KeeperLiteModel.propose('Утренний осмотр', {
        'intent': 'OTHER',
      }, partial).draft!;
      expect(bare.title, 'Утренний осмотр');
      final cancelled = KeeperLiteModel.propose('Не сохраняй', {
        'intent': 'OTHER',
      }, partial).draft!;
      expect(cancelled.keeper!.locked, true);
      expect(cancelled.keeper!.needsTitle, true);
      expect(cancelled.title, isEmpty);
    },
  );
  test(
    'historical saved snapshot never recalculates relative days or warns',
    () {
      final old = TaskSuggestion(
        title: 'проверить стенд',
        localDue: DateTime(2026, 12, 22, 10, 20),
        keeper: KeeperFields(
          source: 'завтра в 10:20 проверить стенд',
          values: {'DATE': 'завтра', 'TIME': '10:20'},
        ),
      );
      final saved = KeeperReview.forSuggestion(old, historical: true);
      expect(saved.date, DateTime(2026, 12, 22));
      expect(saved.time, const TimeOfDay(hour: 10, minute: 20));
      expect(saved.remaining, isEmpty);
      expect(saved.canQuickSave(DateTime(2026, 12, 21)), false);
      final active = KeeperReview.forSuggestion(old);
      expect(active.date, isNull);
      expect(
        active.remaining.keys,
        containsAll([TaskFormField.date, TaskFormField.time]),
      );
      expect(active.canQuickSave(now), false);
      final unknown = TaskSuggestion(
        title: 'проверить стенд',
        keeper: old.keeper,
      );
      final historical = KeeperReview.forSuggestion(unknown, historical: true);
      expect(historical.date, isNull);
      expect(historical.time, isNull);
      expect(historical.remaining, isEmpty);
    },
  );
  test('time-first explicit title remains an actual title', () {
    const input = 'Время: 09:20; дата: завтра; название: проверить фильтр';
    final draft = KeeperLiteModel.propose(
      input,
      spans(input, [
        ('TIME', '09:20'),
        ('DATE', 'завтра'),
        ('CATEGORY', 'проверить фильтр'),
      ]),
      null,
      localNow: now,
    ).draft!;
    expect(draft.title, 'проверить фильтр');
    expect(draft.keeper!.values.containsKey('CATEGORY'), false);
    expect(draft.keeper!.dateKey, '2026-12-25');
    expect(draft.keeper!.timeKey, '09:20');
  });
}

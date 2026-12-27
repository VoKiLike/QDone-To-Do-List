import 'package:flutter/material.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/keeper_task_attributes.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_review.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

class _Bridge extends KeeperBridge {
  int calls = 0;
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    calls++;
    expect(text, 'Сдать отчёт завтра в 09:00');
    Map<String, Object> span(String label, String raw) => {
      'label': label,
      'text': raw,
      'start': text.indexOf(raw),
      'end': text.indexOf(raw) + raw.length,
    };
    return {
      'intent': 'CREATE',
      'decision': 'CREATE',
      'authorization': 'NONE',
      'spans': [
        span('TITLE', 'Сдать отчёт'),
        span('DATE', 'завтра'),
        span('TIME', '09:00'),
      ],
    };
  }
}

void main() {
  testWidgets(
    'assistant editor preserves both initial sliders through form submit',
    (tester) async {
      final proposal = KeeperReview.fromFields(
        KeeperFields(
          source: 'Сверить план',
          values: {'PRIORITY': 'высокий'},
          energy: EnergyLevel.low,
          dateKey: '2098-12-27',
          timeKey: '09:00',
        ),
      );
      TaskFormValue? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: TaskFormSheet(
              initialTitle: 'Сверить план',
              initialDate: proposal.date,
              initialTime: proposal.time,
              initialPriority: proposal.priority,
              initialEnergy: proposal.energy,
              notificationsEnabled: false,
              onSubmit: (v) async {
                saved = v;
              },
            ),
          ),
        ),
      );
      final button = find.text('Создать задачу');
      await Scrollable.ensureVisible(tester.element(button), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(saved?.priority, TaskPriority.high);
      expect(saved?.energyLevel, EnergyLevel.low);
    },
  );
  test(
    'quoted model PRIORITY evidence cannot silently populate a task setting',
    () {
      const input = 'Обсудить статью «Приоритет высокий»';
      final draft = KeeperLiteModel.propose(input, {
        'intent': 'CREATE',
        'decision': 'CREATE',
        'spans': [
          {'label': 'TITLE', 'text': input, 'start': 0, 'end': input.length},
          {
            'label': 'PRIORITY',
            'text': 'высокий',
            'start': input.indexOf('высокий'),
            'end': input.indexOf('высокий') + 'высокий'.length,
          },
        ],
      }, null).draft!;
      expect(draft.title, input);
      expect(draft.keeper!.values.containsKey('PRIORITY'), false);
    },
  );

  test(
    'natural Russian named values, word order, cases, ASR and conjunctions',
    () {
      for (final (raw, priority, energy) in [
        (
          'приоритет высокий, расход энергии низкий',
          TaskPriority.high,
          EnergyLevel.low,
        ),
        (
          'с низким приоритетом и высокой энергией',
          TaskPriority.low,
          EnergyLevel.high,
        ),
        (
          'выставь средний приоритет; уровень энергии: низкий',
          TaskPriority.medium,
          EnergyLevel.low,
        ),
        (
          'приоритет высокий расход энергии средний',
          TaskPriority.high,
          EnergyLevel.medium,
        ),
        ('приоритет не высокий, а низкий', TaskPriority.low, null),
        ('энергии потребуется много', null, EnergyLevel.high),
        ('потребуется немного сил', null, EnergyLevel.low),
        ('поменяй энергию на высокую', null, EnergyLevel.high),
      ]) {
        final result = KeeperTaskAttributes.parse(raw);
        expect(result.input, isEmpty, reason: raw);
        expect(result.priority, priority, reason: raw);
        expect(result.energy, energy, reason: raw);
      }
    },
  );
  test('sentence-separated and introductory settings do not eat task text', () {
    for (final (source, text, priority, energy) in [
      (
        'Добавь на завтра в 17:00 подготовить лекцию. Расход энергии: высокий.',
        'Добавь на завтра в 17:00 подготовить лекцию',
        null,
        EnergyLevel.high,
      ),
      (
        'Поменяй приоритет на низкий, а расход энергии на высокий.',
        '',
        TaskPriority.low,
        EnergyLevel.high,
      ),
      (
        'Высокий приоритет. Отправить документы завтра к 11:30',
        'Отправить документы завтра к 11:30',
        TaskPriority.high,
        null,
      ),
      (
        'Пожалуйста, мне нужно изменить расход энергии на высокий.',
        '',
        null,
        EnergyLevel.high,
      ),
      (
        'Давай приоритет средний, а низкая энергия.',
        '',
        TaskPriority.medium,
        EnergyLevel.low,
      ),
      (
        'Сдать отчёт до 30.12.2026 в 10:00 на 2,5 ставки. Приоритет высокий',
        'Сдать отчёт до 30.12.2026 в 10:00 на 2,5 ставки',
        TaskPriority.high,
        null,
      ),
      (
        'Позвонить в офис проф. Иванова, энергия средняя',
        'Позвонить в офис проф. Иванова',
        null,
        EnergyLevel.medium,
      ),
    ]) {
      final a = KeeperTaskAttributes.parse(source);
      expect(a.input, text, reason: source);
      expect(a.priority, priority, reason: source);
      expect(a.energy, energy, reason: source);
    }
    for (final source in [
      'Название: отчёт. Приоритет высокий',
      'Купить книгу «Энергия: высокая. Приоритет низкий»',
      'Описание: поговорить с врачом. Энергия низкая',
    ]) {
      final a = KeeperTaskAttributes.parse(source);
      expect(a.input, source);
      expect(a.found, false);
    }
  });

  test('native PRIORITY spans cannot turn unresolved energy into priority', () {
    for (final input in [
      'Сдать отчёт. Расход энергии: крайне высокий.',
      'Сдать отчёт, энергия слишком высокий',
      'Сдать отчёт, очень высокий расход энергии',
      'Сдать отчёт; поставь расход энергии высокий уровень',
    ]) {
      final offset = input.indexOf('высокий');
      final draft = KeeperLiteModel.propose(input, {
        'intent': 'CREATE',
        'decision': 'CREATE',
        'spans': [
          {'label': 'TITLE', 'text': 'Сдать отчёт', 'start': 0, 'end': 11},
          {
            'label': 'PRIORITY',
            'text': 'высокий',
            'start': offset,
            'end': offset + 7,
          },
        ],
      }, null).draft!;
      expect(
        draft.keeper!.values.containsKey('PRIORITY'),
        false,
        reason: input,
      );
    }
    const ordinary = 'Сдать отчёт, приоритет высокий';
    final offset = ordinary.indexOf('высокий');
    expect(
      KeeperTaskAttributes.protectedSpan(ordinary, offset, offset + 7),
      false,
    );
    const reverse = 'Сдать отчёт, высокий приоритет';
    final r = reverse.indexOf('высокий');
    expect(KeeperTaskAttributes.protectedSpan(reverse, r, r + 7), false);
  });

  test('explicit trailing metadata removed without eating task text', () {
    for (final s in [
      'Сдать отчёт, высокий приоритет и низкая энергия',
      'Сдать отчёт с высоким приоритетом и низким расходом энергии',
      'Сдать отчёт приоритет высокий расход энергии низкий',
    ]) {
      final a = KeeperTaskAttributes.parse(s);
      expect(a.input, 'Сдать отчёт', reason: s);
      expect(a.priority, TaskPriority.high);
      expect(a.energy, EnergyLevel.low);
    }
    final quoted = KeeperTaskAttributes.parse(
      'Напомни обсудить «энергия: высокая»; приоритет: средний',
    );
    expect(quoted.input, 'Напомни обсудить «энергия: высокая»');
    expect(quoted.energy, null);
    expect(quoted.priority, TaskPriority.medium);
  });
  test(
    'named descriptions, literal titles, quotes and ordinary actions are not settings',
    () {
      for (final s in [
        'Сравнить высокий расход энергии ноутбуков',
        'Название: обсудить расход энергии низкий',
        'Купить книгу «Энергия: высокая»',
        'Описание: «приоритет высокий; энергия низкая»',
        'Подзадача: проверить низкий расход энергии',
        'У меня мало энергии',
      ]) {
        expect(KeeperTaskAttributes.parse(s).input, s);
        expect(KeeperTaskAttributes.parse(s).found, false);
      }
      final note = KeeperTaskAttributes.parse(
        'Купить мел; описание: поговорить про энергию; расход энергии: высокий',
      );
      expect(note.input, 'Купить мел; описание: поговорить про энергию');
      expect(note.energy, EnergyLevel.high);
    },
  );
  test(
    'alternatives, duplicate values and negated-only choice do not set a level',
    () {
      for (final text in [
        'приоритет высокий, приоритет низкий',
        'приоритет не высокий',
        'энергия высокая или низкая',
      ]) {
        expect(
          () => KeeperTaskAttributes.parse(text),
          throwsFormatException,
          reason: text,
        );
      }
    },
  );
  test(
    'user entry: creation → attribute-only correction → restored typed review with no second model call',
    () async {
      final bridge = _Bridge(), model = KeeperLiteModel(bridge);
      final now = DateTime(2026, 12, 27, 8);
      Future<LocalReply> reply(
        String input, [
        List<ChatTurn> history = const [],
      ]) => model.reply(
        history: history,
        input: input,
        localNow: now,
        stop: ChatStopToken(),
      );
      const raw =
          'Сдать отчёт завтра в 09:00, приоритет низкий, энергия высокая';
      final first = (await reply(raw)).draft!;
      expect(first.title, 'Сдать отчёт');
      expect(first.keeper!.source, raw);
      expect(first.keeper!.dateKey, '2026-12-28');
      final turn = ChatTurn(
        id: 'first',
        input: raw,
        kind: ChatTurnKind.reply,
        draft: first,
      );
      final next = (await reply(
        'Поменяй приоритет на высокий, а энергию на среднюю.',
        [turn],
      )).draft!;
      expect(bridge.calls, 1);
      expect(next.keeper!.id, first.keeper!.id);
      expect(next.keeper!.revision, first.keeper!.revision + 1);
      expect(next.keeper!.dateKey, first.keeper!.dateKey);
      expect(next.keeper!.timeKey, first.keeper!.timeKey);
      expect(next.title, first.title);
      final restored = ChatTurn.fromJson(
        turn.update(kind: ChatTurnKind.reply, draft: next).toJson(),
      );
      final review = KeeperReview.forSuggestion(restored.draft!);
      expect(review.priority, TaskPriority.high);
      expect(review.energy, EnergyLevel.medium);
      expect(review.canQuickSave(now), true);
      expect(
        (await reply('энергия высокая', [
          turn.update(kind: ChatTurnKind.reply, saved: true),
        ])).draft,
        isNull,
      );
      expect((await reply('энергия высокая')).draft, isNull);
      expect(bridge.calls, 1);
    },
  );
  test(
    'optional energy is backward compatible and preserved across unrelated revisions',
    () {
      final old = KeeperFields.fromJson({
        'source': 'Проверить бумаги',
        'values': {},
      });
      expect(old.energy, isNull);
      expect(old.toJson().containsKey('energyLevel'), false);
      final d = TaskSuggestion(
        title: 'Проверить бумаги',
        keeper: old.next(energy: EnergyLevel.low).next(),
      );
      expect(KeeperReview.forSuggestion(d).energy, EnergyLevel.low);
    },
  );
}

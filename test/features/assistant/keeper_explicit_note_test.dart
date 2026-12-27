import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_explicit_note.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

final now = DateTime(2027, 2, 1, 8);
Map<String, Object> _prediction(
  String text,
  String intent,
  Map<String, String> labels, {
  String? decision,
  String auth = 'NONE',
}) => {
  'intent': intent,
  'decision': decision ?? (intent == 'CREATE' ? 'CREATE' : 'CORRECT'),
  'authorization': auth,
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
TaskSuggestion? _propose(
  String input,
  String intent,
  Map<String, String> fields, {
  TaskSuggestion? active,
  String? decision,
  String auth = 'NONE',
}) => KeeperLiteModel.propose(
  input,
  _prediction(input, intent, fields, decision: decision, auth: auth),
  active,
  localNow: now,
).draft;

void main() {
  test(
    'explicit title, literal description, date, place, and independent subtasks',
    () {
      const input =
          'Название: Проверить выставочный макет; описание: Сравнить края, измерить высоту; дата: 04.02.2027, время: 15:10, место: зал; подзадачи: 1) Взять линейку 2) Снять показания';
      final d = _propose(input, 'CREATE', {
        'TITLE': 'Проверить выставочный макет',
        'SUBTASK': 'измерить высоту',
        'DATE': '04.02.2027',
        'TIME': '15:10',
      })!;
      expect(d.title, 'Проверить выставочный макет');
      expect(d.notes, 'Сравнить края, измерить высоту\nМесто: зал');
      expect(d.checklist.join('|'), 'Взять линейку|Снять показания');
      expect(d.keeper!.dateKey, '2027-02-04');
      expect(d.keeper!.timeKey, '15:10');
      expect(d.keeper!.descriptionText, 'Сравнить края, измерить высоту');
      expect(d.keeper!.locationText, 'зал');
      expect(d.keeper!.values.containsKey('DESCRIPTION'), false);
      expect(d.keeper!.source, input);
    },
  );
  test(
    'quote protects literal date, subtask marker, punctuation and quoted title',
    () {
      const input =
          'Название: Навести порядок; описание: «Записать время: 17:20, подзадача: не забыть ключ»; дата: 07.02.2027, время: 16:00';
      final d = _propose(input, 'CREATE', {
        'TITLE': 'Навести порядок',
        'TIME': '17:20',
        'SUBTASK': 'не забыть ключ',
        'DATE': '07.02.2027',
      })!;
      expect(d.title, 'Навести порядок');
      expect(d.notes, 'Записать время: 17:20, подзадача: не забыть ключ');
      expect(d.checklist.length, 0);
      expect(d.keeper!.timeKey, '16:00');
      expect(
        KeeperExplicitNote.parse('Прочитать книгу «Описание: истории»'),
        isNull,
      );
      expect(KeeperExplicitNote.parse('Описание: «История».')!.text, 'История');
      const prose =
          'Поставь задачу разобрать документы, примечание: Требуется аккуратная сортировка';
      final p = _propose(prose, 'CREATE', {'TITLE': 'разобрать документы'})!;
      expect(p.title, 'разобрать документы');
      expect(p.notes, 'Требуется аккуратная сортировка');
    },
  );
  test(
    'note revision and unrelated corrections retain metadata and roundtrip provenance',
    () {
      const initial =
          'Название: Собрать экспозицию; описание: «Место: строка внутри описания»; дата: 04.02.2027, время: 17:00, место: мастерская';
      final prior = _propose(initial, 'CREATE', {
        'TITLE': 'Собрать экспозицию',
        'DATE': '04.02.2027',
        'TIME': '17:00',
      })!;
      final restored = ChatTurn.fromJson(
        ChatTurn(
          id: 'old',
          input: initial,
          kind: ChatTurnKind.reply,
          draft: prior,
        ).toJson(),
      ).draft!;
      expect(restored.keeper!.descriptionText, 'Место: строка внутри описания');
      expect(restored.keeper!.locationText, 'мастерская');
      const change = 'Перенеси на 18:20';
      final changed = _propose(change, 'UPDATE', {
        'TIME': '18:20',
      }, active: restored)!;
      expect(changed.notes, prior.notes);
      expect(changed.keeper!.timeKey, '18:20');
      const description = 'Измени описание: Подготовить два цветных образца';
      final edited = _propose(description, 'UPDATE', {
        'SUBTASK': 'Подготовить два цветных образца',
      }, active: changed)!;
      expect(
        edited.notes,
        'Подготовить два цветных образца\nМесто: мастерская',
      );
      expect(edited.title, prior.title);
      expect(edited.checklist.length, 0);
      expect(edited.keeper!.timeKey, '18:20');
      expect(edited.keeper!.id, prior.keeper!.id);
      const place = 'Место: выставочный зал';
      final relocated = _propose(place, 'UPDATE', {
        'CATEGORY': 'выставочный зал',
      }, active: restored)!;
      expect(
        relocated.notes,
        'Место: строка внутри описания\nМесто: выставочный зал',
      );
      final legacy = KeeperFields.fromJson({
        'source': 'Старый черновик',
        'values': <String, String>{},
        'id': 'legacy',
      });
      expect(legacy.descriptionText, isNull);
      expect(legacy.locationText, isNull);
      final old = TaskSuggestion(
        title: 'Старый черновик',
        notes: 'Место: архив',
        keeper: legacy,
      );
      final upgraded = _propose(
        'Описание: Проверить маркировку',
        'UPDATE',
        {},
        active: old,
      )!;
      expect(upgraded.notes, 'Проверить маркировку\nМесто: архив');
      expect(upgraded.keeper!.id, 'legacy');
    },
  );
  test(
    'malformed markers, negation, duplicates, competing spans and gates fail closed',
    () {
      const initial = 'Название: Сверить дизайн; описание: Старое примечание';
      final prior = _propose(initial, 'CREATE', {'TITLE': 'Сверить дизайн'})!;
      for (final input in [
        'Описание: ',
        'Описание: Новый текст; Примечание: Второй текст',
        'Не добавляй описание: Новый текст',
        'Описание: «Незакрытые кавычки',
        'Описание: лишняя закрывающая кавычка»',
        'Описание: Новая запись дата: 04.02.2027',
        'Описание: Новая запись, время 16:00',
        'Описание: Сверить дизайн',
        'Добавь подзадачу взять бумагу; описание: новый текст',
      ]) {
        final result = _propose(input, 'UPDATE', {}, active: prior)!;
        expect(result.keeper!.locked, true, reason: input);
        expect(result.notes, prior.notes, reason: input);
        expect(result.title, prior.title);
      }
      const crossing = 'Сверить дизайн, описание: Новый текст';
      expect(_propose(crossing, 'CREATE', {'TITLE': crossing}), isNull);
      const labeled = 'Название: Сверить дизайн; описание: Новый текст';
      final recovered = _propose(labeled, 'CREATE', {'TITLE': labeled})!;
      expect(recovered.title, 'Сверить дизайн');
      expect(recovered.notes, 'Новый текст');
      final refused = _propose(
        'Описание: Новое',
        'UPDATE',
        {},
        active: prior,
        decision: 'HOLD',
      )!;
      expect(refused.notes, prior.notes);
      expect(refused.keeper!.locked, true);
      final noDraft = _propose('Описание: Новое', 'UPDATE', {});
      expect(noDraft, isNull);
    },
  );
  test(
    'stale application provenance cannot overwrite manually changed note',
    () {
      final prior = TaskSuggestion(
        title: 'Подготовить стенд',
        notes: 'Текст после ручной правки',
        keeper: KeeperFields(
          source: 'Старый текст',
          values: {},
          descriptionText: 'Старый текст',
          locationText: 'склад',
        ),
      );
      final moved = _propose('Место: мастерская', 'UPDATE', {
        'CATEGORY': 'мастерская',
      }, active: prior)!;
      expect(moved.keeper!.locked, true);
      expect(moved.notes, 'Текст после ручной правки');
      final corrected = _propose('Перенеси на 15:10', 'UPDATE', {
        'TIME': '15:10',
      }, active: prior)!;
      expect(corrected.notes, 'Текст после ручной правки');
      expect(corrected.keeper!.timeKey, '15:10');
      final both = _propose(
        'Описание: Проверить стойки; место: мастерская',
        'UPDATE',
        {'CATEGORY': 'мастерская'},
        active: prior,
      )!;
      expect(both.keeper!.locked, false);
      expect(both.notes, 'Проверить стойки\nМесто: мастерская');
    },
  );
}

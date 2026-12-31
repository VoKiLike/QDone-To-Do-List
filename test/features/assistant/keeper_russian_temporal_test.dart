import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_calendar.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';

Map<String, Object> prediction(
  String text,
  String intent,
  Map<String, String> fields,
) => {
  'intent': intent,
  'decision': intent == 'CREATE' ? 'CREATE' : 'CORRECT',
  'spans': [
    for (final e in fields.entries)
      {
        'label': e.key,
        'start': text.indexOf(e.value),
        'end': text.indexOf(e.value) + e.value.length,
        'text': e.value,
      },
  ],
};

void main() {
  test('spoken civil clock is bounded and ambiguous forms never guess', () {
    for (final (raw, expected) in <(String, String?)>[
      ('в шесть утра', '06:00'),
      ('два часа дня', '14:00'),
      ('час ночи', '01:00'),
      ('двадцать три сорок', '23:40'),
      ('шестнадцать пятьдесят', '16:50'),
      ('ноль семь ноль два', '07:02'),
      ('утром в девять пятнадцать', '09:15'),
      ('полшестого вечера', '17:30'),
      ('четверть пятого дня', '16:15'),
      ('без четверти десять утра', '09:45'),
      ('без пяти четыре дня', '15:55'),
      ('полдень', '12:00'),
      ('полночь', '00:00'),
      ('13:02', '13:02'),
      ('7:05', '07:05'),
      ('время: 15:06', '15:06'),
      ('в шесть', null),
      ('половина первого', null),
      ('девять десять', null),
      ('двадцать пять', null),
      ('утром вечера', null),
      ('23:60', null),
      ('24:00', null),
      ('примерно девять утра', null),
      ('семь утра или в девять утра', null),
    ]) {
      expect(KeeperCalendar.timeKey(raw), expected, reason: raw);
    }
  });

  test('only yearless month/day rolls to its next local occurrence', () {
    final now = DateTime(2026, 12, 30, 21, 05);
    for (final (raw, expected) in <(String, String?)>[
      ('через четыре дня', '2027-01-03'),
      ('через один день', '2026-12-31'),
      ('31 декабря', '2026-12-31'),
      ('третьего января 2027', '2027-01-03'),
      ('третьего января', '2027-01-03'),
      ('третьего января 2026', null),
      ('тридцать первого ноября', null),
      ('в это воскресенье', '2027-01-03'),
      ('в следующую среду', '2027-01-06'),
      ('на этой неделе в понедельник', null),
      ('на следующей неделе', null),
      ('через ноль дней', null),
    ]) {
      expect(KeeperCalendar.dateKey(raw, now), expected, reason: raw);
    }
  });

  test('full spoken source corrects partial span without inventing fields', () {
    const input = 'В шесть пятнадцать вечера проверить принтер';
    final r = KeeperLiteModel.propose(
      input,
      prediction(input, 'CREATE', {
        'TITLE': 'проверить принтер',
        'TIME': 'шесть пятнадцать',
      }),
      null,
      localNow: DateTime(2026, 12, 30, 10),
    ).draft!;
    expect(r.title, 'проверить принтер');
    expect(r.keeper!.source, input);
    expect(r.keeper!.timeKey, '18:15');
    expect(r.keeper!.dateKey, isNull);
    const named = 'Создай задачу купить корм на три дня';
    final safe = KeeperLiteModel.propose(
      named,
      prediction(named, 'CREATE', {'TITLE': 'купить корм на три дня'}),
      null,
      localNow: DateTime(2026, 12, 30, 10),
    ).draft!;
    expect(safe.keeper!.timeKey, isNull);
    final interval = KeeperCalendar.phrases(
      'Заполнить отчёт после девяти утра',
      timeSpan: 'девяти утра',
      update: false,
    );
    expect(interval.time, isNull);
    expect(
      KeeperCalendar.phrases(
        'Репетиция, подзадача позвонить в три часа дня',
        timeSpan: 'три часа дня',
        update: false,
      ).time,
      isNull,
    );
  });

  test('clock correction checks previous time and preserves title/date', () {
    const input = 'Подготовить каталог дата 31.12 время 18:00';
    final old = KeeperLiteModel.propose(
      input,
      prediction(input, 'CREATE', {
        'TITLE': 'Подготовить каталог',
        'DATE': '31.12',
        'TIME': '18:00',
      }),
      null,
      localNow: DateTime(2026, 12, 30),
    ).draft!;
    const edit = 'Не в шесть вечера, а в восемь вечера';
    final changed = KeeperLiteModel.propose(
      edit,
      prediction(edit, 'UPDATE', {
        'OLD_TIME': 'шесть вечера',
        'TIME': 'восемь вечера',
      }),
      old,
      localNow: DateTime(2026, 12, 30),
    ).draft!;
    expect(changed.keeper!.timeKey, '20:00');
    expect(changed.keeper!.dateKey, '2026-12-31');
    expect(changed.title, old.title);
    final wrong = KeeperLiteModel.propose(
      edit,
      prediction(edit, 'UPDATE', {'TIME': 'восемь вечера'}),
      changed,
      localNow: DateTime(2026, 12, 30),
    ).draft!;
    expect(wrong.keeper!.locked, isTrue);
    expect(wrong.keeper!.timeKey, '20:00');
  });
  test('explicit spoken calendar correction checks old date', () {
    final now = DateTime(2026, 12, 30, 9);
    const input = 'Подготовить буклет дата 31.12 время 18:00';
    final old = KeeperLiteModel.propose(
      input,
      prediction(input, 'CREATE', {
        'TITLE': 'Подготовить буклет',
        'DATE': '31.12',
        'TIME': '18:00',
      }),
      null,
      localNow: now,
    ).draft!;
    const edit = 'Не завтра, а послезавтра';
    final changed = KeeperLiteModel.propose(
      edit,
      prediction(edit, 'UPDATE', {'OLD_DATE': 'завтра', 'DATE': 'послезавтра'}),
      old,
      localNow: now,
    ).draft!;
    expect(changed.keeper!.dateKey, '2027-01-01');
    expect(changed.keeper!.timeKey, '18:00');
    final wrong = KeeperLiteModel.propose(
      edit,
      prediction(edit, 'UPDATE', {'DATE': 'послезавтра'}),
      changed,
      localNow: now,
    ).draft!;
    expect(wrong.keeper!.locked, isTrue);
  });
  test('fragmented DATE repair needs a single source-proven week+day', () {
    final now = DateTime(2026, 12, 28, 8);
    Map<String, Object> split(
      String text,
      String first,
      String second, {
      String title = 'проверить освещение',
    }) => {
      'intent': 'CREATE',
      'decision': 'CREATE',
      'spans': [
        for (final e in [('DATE', first), ('DATE', second), ('TITLE', title)])
          {
            'label': e.$1,
            'text': e.$2,
            'start': text.indexOf(e.$2),
            'end': text.indexOf(e.$2) + e.$2.length,
          },
      ],
    };
    const valid = 'На следующей неделе во вторник проверить освещение';
    final a = KeeperLiteModel.propose(
      valid,
      split(valid, 'следующей', 'вторник'),
      null,
      localNow: now,
    ).draft!;
    expect(a.keeper!.dateKey, '2027-01-05');
    expect(a.title, 'проверить освещение');
    expect(a.keeper!.source, valid);
    const suffix = 'В четверг этой недели проверить освещение';
    final b = KeeperLiteModel.propose(
      suffix,
      split(suffix, 'четверг', 'этой'),
      null,
      localNow: now,
    ).draft!;
    expect(b.keeper!.dateKey, '2026-12-31');
    for (final raw in [
      'На следующей неделе во вторник или в пятницу проверить освещение',
      'На следующей неделе во вторник этой недели проверить освещение',
      'На следующей неделе в следующий вторник проверить освещение',
      'На следующей неделе во вторник, завтра проверить освещение',
      'Не на следующей неделе во вторник проверить освещение',
      'На следующей неделе во вторник на выходных проверить освещение',
      'На следующей неделе, отдельно во вторник проверить освещение',
    ]) {
      expect(
        KeeperLiteModel.propose(
          raw,
          split(raw, 'следующей', 'вторник'),
          null,
          localNow: now,
        ).draft,
        isNull,
        reason: raw,
      );
    }
    const titled = 'На следующей неделе во вторник проверить освещение';
    expect(
      KeeperLiteModel.propose(
        titled,
        split(
          titled,
          'следующей',
          'вторник',
          title: 'вторник проверить освещение',
        ),
        null,
        localNow: now,
      ).draft,
      isNull,
    );
    const quoted = '«На следующей неделе во вторник» проверить освещение';
    expect(
      KeeperLiteModel.propose(
        quoted,
        split(quoted, 'следующей', 'вторник'),
        null,
        localNow: now,
      ).draft,
      isNull,
    );
  });
  test(
    'exact clock correction can fill absent time, not conflicting or uncertain time',
    () {
      final now = DateTime(2026, 12, 30, 8);
      const source = 'Подготовить стенд дата 31.12';
      final empty = KeeperLiteModel.propose(
        source,
        prediction(source, 'CREATE', {
          'TITLE': 'Подготовить стенд',
          'DATE': '31.12',
        }),
        null,
        localNow: now,
      ).draft!;
      expect(empty.keeper!.timeKey, isNull);
      const edit = 'Нет, не на 11:15, а на 16:40';
      final filled = KeeperLiteModel.propose(
        edit,
        prediction(edit, 'UPDATE', {'OLD_TIME': '11:15', 'TIME': '16:40'}),
        empty,
        localNow: now,
      ).draft!;
      expect(filled.keeper!.locked, false);
      expect(filled.keeper!.timeKey, '16:40');
      expect(filled.keeper!.values['TIME'], '16:40');
      expect(filled.keeper!.dateKey, '2026-12-31');
      expect(filled.title, empty.title);
      final conflict = KeeperLiteModel.propose(
        edit,
        prediction(edit, 'UPDATE', {'OLD_TIME': '11:15', 'TIME': '16:40'}),
        filled,
        localNow: now,
      ).draft!;
      expect(conflict.keeper!.locked, isTrue);
      expect(conflict.keeper!.timeKey, '16:40');
      const ambiguous = 'Не в одиннадцать, а в четыре дня';
      final unresolved = KeeperLiteModel.propose(
        ambiguous,
        prediction(ambiguous, 'UPDATE', {
          'OLD_TIME': 'одиннадцать',
          'TIME': 'четыре дня',
        }),
        empty,
        localNow: now,
      ).draft!;
      expect(unresolved.keeper!.timeKey, isNull);
      const unclearOld = 'Подготовить стенд дата 31.12 в четыре';
      final hasUnresolved = KeeperLiteModel.propose(
        unclearOld,
        prediction(unclearOld, 'CREATE', {
          'TITLE': 'Подготовить стенд',
          'DATE': '31.12',
          'TIME': 'четыре',
        }),
        null,
        localNow: now,
      ).draft!;
      expect(hasUnresolved.keeper!.timeKey, isNull);
      final blocked = KeeperLiteModel.propose(
        edit,
        prediction(edit, 'UPDATE', {'OLD_TIME': '11:15', 'TIME': '16:40'}),
        hasUnresolved,
        localNow: now,
      ).draft!;
      expect(blocked.keeper!.locked, isTrue);
      expect(blocked.keeper!.timeKey, isNull);
    },
  );
  test(
    'unresolved schedule edits lock atomically and retain every prior field',
    () {
      final now = DateTime(2027, 2, 1, 8, 0);
      final original = TaskSuggestion(
        title: 'Подготовить стенд',
        notes: 'Место: актовый зал',
        localDue: DateTime(2027, 2, 4, 13, 25),
        checklist: ['Проверить розетки', 'Взять маркер'],
        keeper: KeeperFields(
          source: 'Исходный полный черновик',
          id: 'snapshot-original',
          revision: 4,
          values: {
            'DATE': '04.02.2027',
            'TIME': '13:25',
            'CATEGORY': 'Работа',
            'PRIORITY': 'высокий',
            'REPEAT': 'еженедельно',
            'REMINDER': 'за 20 минут',
          },
          dateKey: '2027-02-04',
          timeKey: '13:25',
        ),
      );
      for (final (input, slots) in [
        ('Перенеси на выходных', {'DATE': 'на выходных'}),
        ('Перенеси на 31.02', {'DATE': '31.02'}),
        ('Не в четверг', {'DATE': 'четверг'}),
        ('Встречу перенеси примерно в 18:00', {'TIME': '18:00'}),
        ('Не в 19:45', {'TIME': '19:45'}),
        (
          'Перенеси на 31.02 в 20:10 и принеси колонки',
          {'DATE': '31.02', 'TIME': '20:10', 'SUBTASK': 'принеси колонки'},
        ),
      ]) {
        final result = KeeperLiteModel.propose(
          input,
          prediction(input, 'UPDATE', slots),
          original,
          localNow: now,
        ).draft!;
        expect(result.keeper!.locked, true, reason: input);
        expect(result.title, original.title, reason: input);
        expect(result.notes, original.notes, reason: input);
        expect(result.localDue, original.localDue);
        expect(result.checklist.join('|'), original.checklist.join('|'));
        expect(result.keeper!.source, original.keeper!.source);
        expect(result.keeper!.id, original.keeper!.id);
        expect(result.keeper!.revision, original.keeper!.revision + 1);
        expect(result.keeper!.dateKey, original.keeper!.dateKey);
        expect(result.keeper!.timeKey, original.keeper!.timeKey);
        expect(
          result.keeper!.values.toString(),
          original.keeper!.values.toString(),
        );
      }
      const valid = 'Перенеси на 20:10';
      final changed = KeeperLiteModel.propose(
        valid,
        prediction(valid, 'UPDATE', {'TIME': '20:10'}),
        original,
        localNow: now,
      ).draft!;
      expect(changed.keeper!.locked, false);
      expect(changed.keeper!.timeKey, '20:10');
      expect(changed.keeper!.dateKey, '2027-02-04');
      expect(changed.checklist.join('|'), original.checklist.join('|'));
      expect(changed.notes, original.notes);
      expect(changed.keeper!.values['CATEGORY'], 'Работа');

      final unresolved = TaskSuggestion(
        title: 'Другое дело',
        keeper: KeeperFields(
          source: 'Другое дело на днях',
          values: {'DATE': 'на днях', 'TIME': 'в полдень'},
        ),
      );
      const retry = 'Перенеси на 31.02';
      final retained = KeeperLiteModel.propose(
        retry,
        prediction(retry, 'UPDATE', {'DATE': '31.02'}),
        unresolved,
        localNow: now,
      ).draft!;
      expect(retained.keeper!.locked, true);
      expect(
        retained.keeper!.values.toString(),
        unresolved.keeper!.values.toString(),
      );
      expect(retained.keeper!.dateKey, isNull);
      expect(retained.keeper!.timeKey, isNull);
    },
  );
}

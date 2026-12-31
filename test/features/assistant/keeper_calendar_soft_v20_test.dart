import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_calendar.dart';
import 'package:qdone/features/assistant/domain/keeper_saved_action.dart';

void main() {
  final today = DateTime(2031, 12, 30, 21);
  test('unqualified civil month/day selects its next occurrence', () {
    for (final pair in {
      '4 января': '2032-01-04',
      'на четвертое января': '2032-01-04',
      'на тридцать третье января': null,
      'на двадцать третье января': '2032-01-23',
      '17.02': '2032-02-17',
      '30.12': '2031-12-30',
      '31 декабря': '2031-12-31',
      '29.02': '2032-02-29',
      '02.07.2036': '2036-07-02',
    }.entries) {
      expect(
        KeeperCalendar.dateKey(pair.key, today),
        pair.value,
        reason: pair.key,
      );
    }
  });
  test(
    'explicit past years and invalid or multi-year leap dates stay unresolved',
    () {
      for (final s in [
        '4 января 2031 года',
        '04.01.2031',
        '2031-01-04',
        '0.12',
        '32.11',
        '31 апреля',
        '02.00',
        '10.13',
        '29 февраля 2033',
      ]) {
        expect(KeeperCalendar.dateKey(s, today), isNull, reason: s);
      }
      expect(
        KeeperCalendar.dateKey('29 февраля', DateTime(2032, 3, 5)),
        isNull,
      );
    },
  );
  ({String? date, String? time, bool attemptedDate, bool attemptedTime}) parse(
    String s,
    String? title,
    String? date, {
    bool update = false,
  }) => KeeperCalendar.phrases(
    s,
    titleSpan: title,
    dateSpan: date,
    update: update,
    anchor: today,
  );
  test('saved records retain current-year lookup across equal titles', () {
    for (final (source, expected) in [
      ('04.01', DateTime(2031, 1, 4)),
      ('4 января', DateTime(2031, 1, 4)),
      ('04.01.2032', DateTime(2032, 1, 4)),
    ]) {
      final match = KeeperSavedRequest.parse(
        'Найди задачу «Лекция» за $source',
        localNow: today,
        hasOpenDraft: false,
      );
      expect(match?.request?.sourceDate, expected, reason: source);
    }
  });
  test('year qualifier is not dropped from harvested dates', () {
    for (final text in [
      'в прошлом году встречались, дата 15 января',
      'доставить груз в этом году 18 ноября',
      'в 2030 году на 18 ноября назначили семинар',
      'дата 18 ноября 29 года',
      'вчера 18 ноября обсуждали бумаги',
      'месяц назад 18 ноября состоялась встреча',
    ]) {
      final number = text.contains('15 января') ? '15 января' : '18 ноября';
      expect(parse(text, null, number).date, isNull, reason: text);
    }
    expect(
      parse(
        'поднять бумаги за 18 ноября прошлого года',
        'поднять бумаги',
        '18 ноября',
      ).date,
      isNull,
    );
    expect(parse('дата 18 ноября этого года', null, '18 ноября').date, isNull);
  });
  test(
    'calendar qualifiers cannot be shortened to a future year by the model',
    () {
      const title = 'пересмотреть график';
      const date = '9 марта';
      const time = '14:10';
      for (final year in [
        'на прошлый год',
        'за прошедший год',
        'за предыдущий год',
        'на этот год',
        'на следующий год',
        'за текущий год',
        'к прошлому году',
        'с предыдущим годом',
        'в прошедшем году',
        'за 2030 год',
        'в 2030-м году',
      ]) {
        final s = 'Создай задачу $title $year $date в $time';
        final schedule = parse(s, title, date);
        expect(schedule.date, isNull, reason: year);
        expect(schedule.attemptedDate, isTrue, reason: year);
        final reply = KeeperLiteModel.propose(
          s,
          {
            'intent': 'CREATE',
            'decision': 'CREATE',
            'spans': [
              for (final (label, text) in [
                ('TITLE', title),
                ('DATE', date),
                ('TIME', time),
              ])
                {
                  'label': label,
                  'text': text,
                  'start': s.indexOf(text),
                  'end': s.indexOf(text) + text.length,
                },
            ],
          },
          null,
          localNow: today,
        );
        expect(reply.draft?.keeper?.dateKey, isNull, reason: year);
      }
      expect(
        parse(
          'подготовить письмо 09.03.30',
          'подготовить письмо',
          '09.03',
        ).date,
        isNull,
      );
      expect(
        parse(
          'подготовить письмо 09.03.2034',
          'подготовить письмо',
          '09.03.2034',
        ).date,
        '09.03.2034',
      );
      expect(
        parse(
          'подготовить поздравление на Новый год, дата 31 декабря',
          'подготовить поздравление на Новый год',
          '31 декабря',
        ).date,
        '31 декабря',
      );
    },
  );
  test('source-grounded disjoint date and dated object survive projection', () {
    const title = 'проверить протокол от 6 ноября';
    const date = '4 января';
    const s = 'Поставь задачу $title, дата $date';
    final p = KeeperLiteModel.propose(
      s,
      {
        'intent': 'CREATE',
        'decision': 'CREATE',
        'spans': [
          for (final (label, text) in [('TITLE', title), ('DATE', date)])
            {
              'label': label,
              'text': text,
              'start': s.indexOf(text),
              'end': s.indexOf(text) + text.length,
            },
        ],
      },
      null,
      localNow: today,
    );
    expect(p.draft?.keeper?.dateKey, '2032-01-04');
    expect(p.draft?.title, title);
  });
  test(
    'explicit occasion kept within title; unanchored object-only dates are not deadlines',
    () {
      const t = 'забрать билеты на 8 февраля';
      expect(parse('завтра $t', t, 'завтра').date, 'завтра');
      const t2 = 'проверить выписку за 11 июля';
      final r = parse(t2, t2, null);
      expect(r.date, isNull);
      expect(r.attemptedDate, isFalse);
    },
  );
  test(
    'incomplete, overlapping, conflicting or negated evidence never selects one candidate',
    () {
      const t = 'забрать билеты на 8 февраля';
      for (final (s, title, ds, update) in [
        ('сегодня $t', t, '8 февраля', false),
        ('сегодня $t', t, null, false),
        ('сегодня $t', t, 'сегодня', true),
        ('сегодня $t или завтра', t, 'сегодня', false),
        ('не сегодня $t', t, 'сегодня', false),
        ('между сегодня и завтра $t', t, 'сегодня', false),
        ('завтра $t, $t', t, 'завтра', false),
        (
          'сегодня проверить отчёт завтра',
          'проверить отчёт завтра',
          'сегодня',
          false,
        ),
      ]) {
        expect(parse(s, title, ds, update: update).date, isNull, reason: s);
      }
    },
  );
}

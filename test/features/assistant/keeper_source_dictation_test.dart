import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/keeper_explicit_note.dart';
import 'package:qdone/features/assistant/domain/keeper_explicit_steps.dart';
import 'package:qdone/features/assistant/domain/keeper_source_title.dart';

void main() {
  test(
    'large proven checklist can be projected losslessly for native token limit; no truncation of free prose',
    () {
      final items = [
        for (var i = 1; i <= 12; i++)
          'проверить контрольные кабели стенда номер $i',
      ];
      final body = [
        for (var i = 0; i < items.length; i++) '${i + 1}) ${items[i]}',
      ].join(' ');
      final raw =
          'Поставь задачу подготовить 👩‍💻 выставку. Подзадачи: $body; дата: послезавтра; время: 15:10';
      final reduced = KeeperExplicitSteps.inferenceInput(raw)!;
      expect(reduced.length, raw.length);
      expect(reduced.indexOf('послезавтра'), raw.indexOf('послезавтра'));
      expect(
        reduced.indexOf('подготовить 👩‍💻 выставку'),
        raw.indexOf('подготовить 👩‍💻 выставку'),
      );
      expect(reduced, isNot(contains('контрольные кабели')));
      expect(KeeperExplicitSteps.parse(raw)!.items, items);
      for (final unsafe in [
        raw.replaceFirst('проверить контрольные кабели', 'не сохраняй провода'),
        raw.replaceFirst('проверить контрольные кабели', 'удалить все задачи'),
        raw.replaceFirst('проверить контрольные кабели', 'проверить [SEP]'),
        raw.replaceFirst('выставку', 'выставку или семинар'),
        raw.replaceFirst('12)', '15)'),
        raw * 4,
        'Отложи эту задачу. $body',
        'Поставь задачу подготовить выставку. ${items.join(' ')}',
      ]) {
        expect(
          KeeperExplicitSteps.inferenceInput(unsafe),
          isNull,
          reason: unsafe,
        );
      }
    },
  );
  test(
    'quoted title preserves literal comma, emoji, colon and time without authorizing another field',
    () {
      const t =
          'Название: «Сверить 😀: вариант, в 08:15; место: зал». Дата: завтра';
      final label = KeeperSourceTitle.quotedLabel(t)!;
      expect(label.text, 'Сверить 😀: вариант, в 08:15; место: зал');
      expect(
        t.substring(label.start, label.end),
        'Название: «Сверить 😀: вариант, в 08:15; место: зал»',
      );
      expect(
        KeeperSourceTitle.quotedLabel('Открыть файл «название: пример»'),
        isNull,
      );
      expect(
        KeeperSourceTitle.quotedLabel('Название: текст; время: 15:00'),
        isNull,
      );
      for (final s in [
        'Название: «»',
        'Название: «черновик',
        'Заголовок: «Сборы» и другое имя',
        'Название: «Первое»; название: «Второе»',
      ]) {
        expect(
          () => KeeperSourceTitle.quotedLabel(s),
          throwsFormatException,
          reason: s,
        );
      }
    },
  );
  test(
    'ASR: restore actions, case, and the complete source title; no inference from labels alone',
    () {
      final cases = <(String, String?, String?, String?, String?)>[
        (
          'Послезавтра в 08:15 проверить кабели на втором этаже',
          'кабели на втором этаже',
          'послезавтра',
          '08:15',
          'проверить кабели на втором этаже',
        ),
        (
          'В 11:30 завтра отнести письмо в деканат',
          null,
          'завтра',
          '11:30',
          'отнести письмо в деканат',
        ),
        (
          'Создай задачу позвонить маме сегодня',
          'позвонить маме сегодня',
          'сегодня',
          null,
          'позвонить маме',
        ),
        (
          'На следующей неделе в пятницу в 09:00 отправить заявку на грант',
          'заявку',
          'на следующей неделе в пятницу',
          '09:00',
          'отправить заявку на грант',
        ),
        (
          'Поставь задачу корпоратив дата 25.12, время 17:00, место Кванториум',
          null,
          '25.12',
          '17:00',
          'корпоратив',
        ),
        (
          'Сегодня планёрка группы',
          'Сегодня планёрка группы',
          'сегодня',
          null,
          'планёрка группы',
        ),
        ('Завтра в 08:15, мастерская', null, 'завтра', '08:15', null),
        ('Завтра в 08:15.', null, 'завтра', '08:15', null),
        (
          'Если завтра будет ясно, создай задачу проверить свет',
          null,
          'завтра',
          null,
          null,
        ),
        (
          'Завтра в 08:15 или после встречи позвонить',
          null,
          'завтра',
          '08:15',
          null,
        ),
        ('Купить билет на поезд № 42', null, null, null, null),
        (
          'Послезавтра в 08:15 проверить «Поезд в 09:20, завтра»',
          'Поезд',
          'послезавтра',
          '08:15',
          'проверить «Поезд в 09:20, завтра»',
        ),
        ('Составить впечатление о книге «Завтра»', null, 'завтра', null, null),
        (
          'На завтра проверить счет. Потом напомни отдельно.',
          null,
          'завтра',
          null,
          null,
        ),
        ('Поставь задачу «Имя без конца', null, null, null, null),
      ];
      for (final x in cases) {
        expect(
          KeeperSourceTitle.recover(
            x.$1,
            modelTitle: x.$2,
            date: x.$3,
            time: x.$4,
          ),
          x.$5,
          reason: x.$1,
        );
      }
    },
  );
  test(
    'preserve exact native title after an independently grounded command wrapper',
    () {
      final cases = <(String, String, String?, String?, String)>[
        (
          'Завтра в 08:40 запиши проверить насос',
          'проверить насос',
          'завтра',
          '08:40',
          'проверить насос',
        ),
        (
          'Создай сегодня в 13:15 подготовить образцы',
          'подготовить образцы',
          'сегодня',
          '13:15',
          'подготовить образцы',
        ),
        (
          'Добавь собрать макет на завтра в 09:20',
          'собрать макет',
          'завтра',
          '09:20',
          'собрать макет',
        ),
        (
          'Пожалуйста, запланируй отвезти пакеты в 17:20',
          'отвезти пакеты',
          null,
          '17:20',
          'отвезти пакеты',
        ),
        (
          'Завтра запиши номер двигателя',
          'номер двигателя',
          'завтра',
          null,
          'запиши номер двигателя',
        ),
        (
          'Сегодня поставь подпись',
          'подпись',
          'сегодня',
          null,
          'поставь подпись',
        ),
        (
          'Завтра запиши проверить насос перед запуском',
          'проверить насос',
          'завтра',
          null,
          'запиши проверить насос перед запуском',
        ),
        (
          'Завтра запиши проверить насос',
          'запиши проверить насос',
          'завтра',
          null,
          'запиши проверить насос',
        ),
        (
          'Завтра подготовить конспект лекции',
          'конспект',
          'завтра',
          null,
          'подготовить конспект лекции',
        ),
        (
          'Создай задачу проверить датчик завтра',
          'датчик',
          'завтра',
          null,
          'проверить датчик',
        ),
      ];
      for (final (source, native, date, time, expected) in cases) {
        expect(
          KeeperSourceTitle.recover(
                source,
                modelTitle: native,
                date: date,
                time: time,
              ) ??
              native,
          expected,
          reason: source,
        );
        final prediction = <Object?, Object?>{
          'intent': 'CREATE',
          'decision': 'CREATE',
          'authorization': 'NONE',
          'spans': [
            for (final (key, value) in [
              ('TITLE', native),
              if (date != null) ('DATE', date),
              if (time != null) ('TIME', time),
            ])
              {
                'label': key,
                'start': source.toLowerCase().indexOf(value.toLowerCase()),
                'end':
                    source.toLowerCase().indexOf(value.toLowerCase()) +
                    value.length,
                'text': source.substring(
                  source.toLowerCase().indexOf(value.toLowerCase()),
                  source.toLowerCase().indexOf(value.toLowerCase()) +
                      value.length,
                ),
              },
          ],
        };
        final draft = KeeperLiteModel.propose(
          source,
          prediction,
          null,
          localNow: DateTime(2026, 12, 28, 8),
        ).draft;
        expect(draft?.title, expected, reason: source);
      }
    },
  );
  test(
    'explicit locations retain addresses and quoted markers; ordinary place is not a field',
    () {
      const text =
          'Задача: передать документы. Место: ул. Гоголя, дом 18. Время: 15:10';
      final p = KeeperSourceLocation.parse(text)!;
      expect(p.text, 'ул. Гоголя, дом 18');
      expect(p.mask(text).length, text.length);
      expect(p.mask(text), contains('Время: 15:10'));
      const padded = 'Встреча; место: библиотека                      ';
      expect(
        KeeperSourceLocation.parse(padded)!.end,
        padded.trimRight().length,
      );
      expect(KeeperSourceLocation.parse('Проверить место встречи'), isNull);
      expect(KeeperSourceLocation.parse('Открыть файл «Место: школа»'), isNull);
      expect(
        () => KeeperSourceLocation.parse('Место: зал А или зал Б'),
        throwsA(isA<FormatException>()),
      );
    },
  );
  test(
    'spoken repeated/numbered lists keep all items and literal punctuation in quotes',
    () {
      final table = <(String, List<String>)>[
        (
          'Банкет, подзадача купить салат, вторая подзадача купить напитки',
          ['купить салат', 'купить напитки'],
        ),
        (
          'Сборы первая подзадача сложить провода вторая подзадача упаковать камеры третья подзадача сверить список',
          ['сложить провода', 'упаковать камеры', 'сверить список'],
        ),
        (
          'Проверить стенд. Подзадачи: первое, найти версию 2.0; второе, подписать «Блок, место: зал»; третье, записать номер. Время: 18:20',
          [
            'найти версию 2.0',
            'подписать «Блок, место: зал»',
            'записать номер',
          ],
        ),
        (
          'Подзадача: проверить «план, вторая подзадача открыть»; вторая подзадача распечатать копию',
          ['проверить «план, вторая подзадача открыть»', 'распечатать копию'],
        ),
        (
          'Подзадачи: 1) открыть «2) не заголовок» 2) вернуть файл',
          ['открыть «2) не заголовок»', 'вернуть файл'],
        ),
      ];
      for (final x in table) {
        expect(KeeperExplicitSteps.parse(x.$1)?.items, x.$2, reason: x.$1);
      }
      expect(
        KeeperExplicitSteps.parse('Прочитать «Подзадачи: 1) погода 2) ветер»'),
        isNull,
      );
      for (final input in [
        'Подзадача: текст, третья подзадача: пункт',
        'Подзадачи: первое, открыть; третье, закрыть',
        'Подзадача отправить письмо, вторая подзадача удали старую',
      ]) {
        expect(
          () => KeeperExplicitSteps.parse(input),
          throwsFormatException,
          reason: input,
        );
      }
    },
  );
  test(
    'multisentence note boundaries retain quoted text and following parent fields',
    () {
      const raw =
          'Подготовить отчёт. Описание: Сверить тесты. Не забыть «место: зал». Дата: завтра';
      final n = KeeperExplicitNote.parse(raw)!;
      expect(n.text, 'Сверить тесты. Не забыть «место: зал»');
      expect(n.mask(raw), contains('Дата: завтра'));
    },
  );
  test(
    'production proposal recovers the public dictation with real 0.16 spans and when one step is missing',
    () {
      const s =
          'Поставь задачу корпоратив дата 25.12, время 17:00, место Кванториум, подзадача купить салат, вторая подзадача купить алкоголь';
      // QA replayed this public user example through signed 0.16 at empty context.
      // Grounded labels below; dropping the final SUBTASK tests a separate corruptible case.
      for (final secondStep in [true, false]) {
        final prediction = <Object?, Object?>{
          'intent': 'CREATE',
          'decision': 'CREATE',
          'authorization': 'NONE',
          'spans': [
            for (final (k, v) in [
              ('CATEGORY', 'Кванториум'),
              ('DATE', '25.12'),
              ('TIME', '17:00'),
              ('SUBTASK', 'купить салат'),
              if (secondStep) ('SUBTASK', 'купить алкоголь'),
            ])
              {
                'label': k,
                'start': s.indexOf(v),
                'end': s.indexOf(v) + v.length,
                'text': v,
              },
          ],
        };
        final draft = KeeperLiteModel.propose(
          s,
          prediction,
          null,
          localNow: DateTime(2026, 12, 23),
        ).draft!;
        expect(draft.title, 'корпоратив');
        expect(draft.checklist, ['купить салат', 'купить алкоголь']);
        expect(draft.notes, 'Место: Кванториум');
        expect(draft.keeper!.dateKey, '2026-12-25');
        expect(draft.keeper!.timeKey, '17:00');
        expect(draft.keeper!.values.containsKey('CATEGORY'), false);
      }
    },
  );
}

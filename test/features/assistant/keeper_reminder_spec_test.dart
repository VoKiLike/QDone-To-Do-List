import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/keeper_reminder_spec.dart';

void main() {
  KeeperReminderSpec? read(String s, [List<int>? prior]) =>
      KeeperReminderEdit.parse(
        s,
      )?.apply(prior == null ? null : KeeperReminderSpec(prior));

  group('Russian source-proven reminder settings', () {
    final cases = <String, List<int>>{
      'Напомни за час и за 15 минут': [60, 15],
      'Напомни завтра позвонить маме и напомни за 15 минут': [15],
      'позвонить маме завтра с напоминанием за полчаса': [30],
      'совещание с двумя напоминаниями: за час и за 15 минут': [60, 15],
      'первое напоминание за час, второе — за 5 минут': [60, 5],
      'напомни дважды: за 30 и 10 минут': [30, 10],
      'напомни за полчаса и еще раз за 10 минут': [30, 10],
      'напомни за двадцать и пять минут до начала': [20, 5],
      'Заголовок: купить книгу, напоминание: за день': [1440],
      'напомни за 0 минут': [0],
      'напоминание: 15 минут': [15],
      'В срок и за 5 минут': [0, 5],
      'напомни в срок и за 5 минут': [0, 5],
      'За час и за 15 минут': [60, 15],
      'Напоминание: за день и за полчаса': [1440, 30],
      'два напоминания: за две недели и пятнадцать минут': [20160, 15],
      'Уведоми за четверть часа': [15],
      'поставь уведомление за 3 дня': [4320],
      'напоминания: в момент задачи, за 45 минут': [0, 45],
      'Создай завтра в 19:25 задачу позвонить маме и напомни за час и за пятнадцать минут':
          [60, 15],
      'Встреча в пятницу; напомни за 525600 минут': [525600],
      'Напоминание: за минуту': [1],
      'без напоминаний': [],
      'Не напоминай': [],
      'уведомления: отключены': [],
      'отключи оба напоминания': [],
      'напомни за два часа до начала': [120],
      'Встретиться с Дашей; напомни за 15 мин.': [15],
      'первое напоминание за час, второе напоминание за пять минут': [60, 5],
      'Второе напоминание за 5 минут; первое напоминание за час': [60, 5],
    };
    for (final e in cases.entries) {
      test(e.key, () => expect(read(e.key)?.offsets, e.value));
    }

    test('preserves offsets of date/time/title and emoji across masking', () {
      const s =
          '🚀 В 18:20 проверить «за час», напомни за полчаса и за 5 минут; дата: завтра';
      final e = KeeperReminderEdit.parse(s)!;
      expect(e.apply(null).offsets, [30, 5]);
      final masked = e.mask(s);
      expect(masked.length, s.length);
      expect(
        masked.substring(0, s.indexOf('напомни')),
        s.substring(0, s.indexOf('напомни')),
      );
      expect(masked.indexOf('завтра'), s.indexOf('завтра'));
      expect(masked.contains('5'), isFalse);
    });
  });
  group('no metadata inference from prose', () {
    for (final s in [
      'Напомни завтра в 10 купить молоко',
      'напомни в 12 купить хлеб',
      'читать по часу каждый день',
      'созвон в 14:30, повтор каждый час',
      'Написать отчёт за час',
      'купить подарок за 15 минут',
      'в срок отправить статью',
      'подзадача: напомни за час',
      'заголовок: напомни за час',
      'заголовок: на всякий случай, напомни за час',
      'подзадача: позвони Ане, напомни за пять минут',
      'встреча; описание: напомни за час и за 5 минут',
      'прочитать уведомление',
      'проверить второе напоминание',
      'проверить сигнал',
      'проверить «напомни завтра за пять минут»',
      'купить книгу “без напоминаний”',
      'описание: телефон занят, напомни за час',
      'повтор: через 2 часа',
      'сделать памятку "напомни за 5 минут"',
      'Время: 13:15; повтор: каждый день',
    ]) {
      test(s, () => expect(read(s), isNull));
    }
  });
  group('unsupported explicit requests cannot partially change state', () {
    for (final s in [
      'напомни за пятнадцать минут или за час',
      'напоминание: в 12:45',
      'поставь два напоминания за час',
      'напомни за час и за 60 минут',
      'напомни за 5 минут, за 10 минут, за 20 минут',
      'второе напоминание за 6 минут',
      'не отключи напоминания',
      'напомни за -7 минут',
      'напомни за 525601 минут',
      'напомни за полтора дня',
      'напомни заранее',
      'без напоминаний, второе напоминание за 5 минут',
      'напомни за минуту, или за день',
      'напомни за час и пятнадцать минут',
      'не напоминай за час',
      'напомни за двадцать часов?',
      'напоминание: за 5 минут после',
      'убери первое напоминание',
      'не меняй напоминание: за 30 минут',
      'первое напоминание за 10 минут; первое напоминание за 20 минут',
    ]) {
      test(s, () => expect(() => read(s), throwsFormatException));
    }
  });
  test('follow-up changes only named fields', () {
    final prior = KeeperReminderSpec([60, 15]);
    KeeperReminderSpec apply(String s) =>
        KeeperReminderEdit.parse(s)!.apply(prior);
    expect(apply('поменяй второе напоминание за 5 минут').offsets, [60, 5]);
    expect(apply('убери второе напоминание').offsets, [60]);
    expect(apply('без второго напоминания').offsets, [60]);
    expect(apply('напомни за 2 часа').offsets, [120, 15]);
    expect(apply('напомни только за час').offsets, [60]);
    expect(apply('без уведомлений').offsets, isEmpty);
    expect(read('добавь ещё одно напоминание за 5 минут', [60])?.offsets, [
      60,
      5,
    ]);
    expect(() => apply('второе напоминание за час'), throwsFormatException);
    expect(read('добавь напоминание за 10 минут', [60])?.offsets, [60, 10]);
    expect(
      () => apply('добавь ещё одно напоминание за 20 минут'),
      throwsFormatException,
    );
    expect(apply('второе напоминание не за 15 минут, а за 10 минут').offsets, [
      60,
      10,
    ]);
    expect(
      () => apply('второе напоминание не за 25 минут, а за 10 минут'),
      throwsFormatException,
    );
    expect(prior.offsets, [60, 15]);
  });
  test('legacy REMINDER spans are unusable inside quotes/literal fields', () {
    for (final s in [
      'купить книгу «за 15 минут»',
      'написать «за 15 минут',
      'встреча; название: за 15 минут',
      'встреча, подзадача: позвони Ане, за 15 минут',
      'задача на завтра заголовок: за 15 минут',
      'скажи „за 15 минут“',
      'закончить отчёт за 15 минут',
      'напомни завтра утром закончить отчёт за 15 минут',
    ]) {
      final a = s.indexOf('за 15 минут');
      expect(
        KeeperReminderEdit.protectedSpan(s, a, a + 'за 15 минут'.length),
        isTrue,
      );
    }
    const s = 'Название: купить книгу; напоминание: за 15 минут';
    final a = s.indexOf('за 15 минут');
    expect(KeeperReminderEdit.protectedSpan(s, a, s.length), isFalse);
    expect(KeeperReminderEdit.protectedSpan(s, -1, s.length), isTrue);
  });

  test('strict JSON roundtrip and legacy single decoding', () {
    for (final offsets in <List<int>>[
      [],
      [0],
      [60, 5],
    ]) {
      final s = KeeperReminderSpec(offsets);
      expect(KeeperReminderSpec.fromJson(s.toJson()).offsets, offsets);
      expect(() => s.offsets.add(5), throwsUnsupportedError);
    }
    for (final raw in <Object?>[
      null,
      '5',
      [1, 2, 3],
      [-1],
      [1.5],
      [1, '2'],
      [5, 5],
      [525601],
      {'0': 1},
    ]) {
      expect(() => KeeperReminderSpec.fromJson(raw), throwsFormatException);
    }
    expect(KeeperReminderSpec.legacyMinutes('без напоминания'), -1);
    expect(KeeperReminderSpec.legacyMinutes('в срок'), 0);
    expect(KeeperReminderSpec.legacyMinutes('за 2 днЯ'), 2880);
    expect(KeeperReminderSpec.legacyMinutes('в 12:30'), isNull);
  });
  test('one-shot/expired vs recurring: real form factory, no alarms', () {
    final due = DateTime(2026, 12, 30, 18);
    final s = KeeperReminderSpec([60, 15]);
    List<DateTime> at(int minutes, {bool repeat = false}) => s.times(
      due: due,
      now: due.subtract(Duration(minutes: minutes)),
      recurring: repeat,
    );
    expect(at(70), [
      due.subtract(const Duration(hours: 1)),
      due.subtract(const Duration(minutes: 15)),
    ]);
    expect(at(10), [due]); // overdue offsets converge onto one future deadline
    expect(at(30), [due, due.subtract(const Duration(minutes: 15))]);
    expect(at(-1), isEmpty);
    expect(at(-1, repeat: true), at(70));
    expect(
      KeeperReminderSpec([]).times(due: due, now: due, recurring: true),
      isEmpty,
    );
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/keeper_task_query.dart';

void main() {
  final now = DateTime(2030, 12, 27, 21, 30); // Friday, local.
  KeeperTaskQueryMatch? parse(String s, [DateTime? reference]) =>
      KeeperTaskQuery.parse(s, localNow: reference ?? now);

  test('complete Russian read requests resolve exact civil day/week/range', () {
    final cases = <String, (DateTime, DateTime)>{
      'Какие задачи на сегодня?': (
        DateTime(2030, 12, 27),
        DateTime(2030, 12, 27),
      ),
      'Какие у меня задачи на завтра': (
        DateTime(2030, 12, 28),
        DateTime(2030, 12, 28),
      ),
      'Покажи дела послезавтра': (
        DateTime(2030, 12, 29),
        DateTime(2030, 12, 29),
      ),
      'Что у меня запланировано на завтра?': (
        DateTime(2030, 12, 28),
        DateTime(2030, 12, 28),
      ),
      'Покажи, пожалуйста, план дня': (
        DateTime(2030, 12, 27),
        DateTime(2030, 12, 27),
      ),
      'пожалуйста, покажи задачи на 31.12': (
        DateTime(2030, 12, 31),
        DateTime(2030, 12, 31),
      ),
      'Что запланировано на 2031-01-03?': (
        DateTime(2031, 1, 3),
        DateTime(2031, 1, 3),
      ),
      'что мне нужно сделать сегодня': (
        DateTime(2030, 12, 27),
        DateTime(2030, 12, 27),
      ),
      'план на день': (DateTime(2030, 12, 27), DateTime(2030, 12, 27)),
      'мои задачи на этой неделе': (
        DateTime(2030, 12, 23),
        DateTime(2030, 12, 29),
      ),
      'покажи задачи на следующую неделю': (
        DateTime(2030, 12, 30),
        DateTime(2031, 1, 5),
      ),
      'задачи на прошлой неделе': (
        DateTime(2030, 12, 16),
        DateTime(2030, 12, 22),
      ),
      'что у меня в выходные': (DateTime(2030, 12, 28), DateTime(2030, 12, 29)),
      'покажи задачи на ближайшие три дня': (
        DateTime(2030, 12, 27),
        DateTime(2030, 12, 29),
      ),
      'задачи с 29 по 31 декабря': (
        DateTime(2030, 12, 29),
        DateTime(2030, 12, 31),
      ),
      'покажи задачи 29–31 декабря': (
        DateTime(2030, 12, 29),
        DateTime(2030, 12, 31),
      ),
      'сколько задач с 31.12.2030 по 02.01.2031?': (
        DateTime(2030, 12, 31),
        DateTime(2031, 1, 2),
      ),
      'задачи с завтра по воскресенье': (
        DateTime(2030, 12, 28),
        DateTime(2030, 12, 29),
      ),
      'какие дела вчера': (DateTime(2030, 12, 26), DateTime(2030, 12, 26)),
      'покажи задачи 29 февраля 2028': (
        DateTime(2028, 2, 29),
        DateTime(2028, 2, 29),
      ),
    };
    for (final entry in cases.entries) {
      final q = parse(entry.key)?.query;
      expect(q?.kind, KeeperTaskQueryKind.schedule, reason: entry.key);
      expect((q?.from, q?.to), entry.value, reason: entry.key);
    }
  });

  test('overdue and count-only modes do not invent dates', () {
    for (final input in [
      'Покажи просроченные задачи',
      'Сколько просроченных задач?',
      'Что у меня просрочено?',
      'Какие задачи у меня просрочены?',
      'есть ли просроченные задачи',
      'список моих просроченных задач',
    ]) {
      final q = parse(input)?.query;
      expect(q?.kind, KeeperTaskQueryKind.overdue, reason: input);
      expect(q?.from, isNull);
      expect(q?.countOnly, input.startsWith('Сколько'));
    }
    expect(parse('сколько у меня задач на завтра?')?.query?.countOnly, isTrue);
    expect(parse('сколько задач'), isNull);
    expect(parse('какие задачи'), isNull);
  });

  test('invalid calendar bounds produce a read-only clarification', () {
    for (final input in [
      'задачи на 30.02.2031',
      'задачи с 31.12 по 02.01',
      'задачи с 01.01.2031 по 03.02.2031',
      'задачи на 29 февраля 2031',
      'задачи на ближайшие 0 дней',
      'задачи на ближайшие 99 дней',
      'задачи на 2027-13-01',
      'задачи с 28 по 32 декабря',
    ]) {
      final match = parse(input);
      expect(match?.clarification, isNotNull, reason: input);
      expect(match?.query, isNull, reason: input);
    }
    // Calendar day range, not a 24h elapsed span.
    final month = parse('задачи с 01.03.2031 по 31.03.2031')?.query;
    expect(month?.from, DateTime(2031, 3, 1));
    expect(month?.to, DateTime(2031, 3, 31));
  });

  test(
    'drafts, corrections, mixed actions, titles, negation stay outside the tool',
    () {
      for (final input in [
        'Поставь задачу купить молоко на сегодня',
        'Добавь задачу «Покажи задачи на сегодня»',
        'задача показать план дня',
        'название: какие задачи на завтра',
        'покажи задачи сегодня и создай ещё одну',
        'покажи задачи на завтра, а затем удали их',
        'покажи просроченные задачи и заверши',
        'не показывай задачи на сегодня',
        'а завтра',
        'на завтра',
        'нет, завтра',
        '14:00',
        'без повтора',
        'перенеси на сегодня',
        'что у меня? исправь время',
        'покажи задачи на сегодня или завтра',
        'покажи задачи с сегодня по когда-нибудь',
        'покажи задачи на сегодня\n— купить молоко',
        'план дня: забрать посылку',
        'какие задачи на 12:00',
        'покажи задачи с 01.04 по 02.04 и сохрани',
        'покажи все задачи',
        'задачи на выбранный день',
      ]) {
        expect(parse(input), isNull, reason: input);
      }
    },
  );

  test(
    'next day/week uses local civil fields across year and DST boundaries',
    () {
      final yearEnd = parse(
        'что у меня завтра',
        DateTime(2030, 12, 31, 23, 58),
      )?.query;
      expect(yearEnd?.from, DateTime(2031, 1, 1));
      final transition = parse(
        'задачи на ближайшие три дня',
        DateTime(2031, 3, 29, 22),
      )?.query;
      expect(transition?.from, DateTime(2031, 3, 29));
      expect(transition?.to, DateTime(2031, 3, 31));
    },
  );
  test(
    'explicit remaining/active modifiers select unfinished occurrences only',
    () {
      for (final input in [
        'Покажи невыполненные задачи на сегодня',
        'Покажи список невыполненных задач на сегодня',
        'Какие активные задачи на завтра?',
        'Сколько незавершенных задач на 27 декабря?',
        'Сколько у меня активных задач на сегодня',
        'Сколько осталось задач на завтра',
        'Сколько задач осталось на сегодня',
        'Что у меня осталось сделать сегодня?',
        'Что мне осталось на завтра?',
        'Что осталось сделать на следующей неделе?',
      ]) {
        final q = parse(input)?.query;
        expect(q?.pendingOnly, isTrue, reason: input);
        expect(q?.kind, KeeperTaskQueryKind.schedule, reason: input);
        expect(q?.countOnly, input.startsWith('Сколько'), reason: input);
      }
      for (final input in [
        'Какие задачи на сегодня?',
        'Скажи, какие у меня дела 28 декабря?',
        'Что в плане на 28 декабря?',
        'Что завтра?',
        'планы за 27 декабря',
      ]) {
        final q = parse(input)?.query;
        expect(q?.pendingOnly, isFalse, reason: input);
      }
      expect(
        parse('список просроченных задач на данный момент')?.query?.kind,
        KeeperTaskQueryKind.overdue,
      );
      for (final input in [
        'покажи невыполненные задачи на сегодня и добавь новую',
        'сколько задач осталось на сегодня, перенеси их',
        'не показывай активные задачи завтра',
        'что мне осталось сделать сегодня: купить хлеб',
        'план: что осталось сделать завтра',
        'что осталось сделать',
        'что завтра или послезавтра',
      ]) {
        expect(parse(input), isNull, reason: input);
      }
    },
  );
}

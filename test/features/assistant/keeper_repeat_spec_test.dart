import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/keeper_repeat_spec.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/services/recurrence_service.dart';

void main() {
  final now = DateTime(2026, 12, 27, 19);
  KeeperRepeatSpec parse(String s) => KeeperRepeatSpec.parse(s, localNow: now);
  Task task(RecurrenceRule r) => Task(
    id: 'review',
    title: 'Проверить фильтр',
    createdAt: now,
    dueDate: DateTime(2026, 12, 28),
    dueTime: const TimeOfDay(hour: 8, minute: 0),
    category: const TaskCategory(
      id: 'home',
      name: 'Дом',
      colorValue: 0xff000000,
    ),
    recurrenceRule: r,
  );
  test(
    'interval units and original deadline and task text stay independent',
    () {
      for (final x in [
        ('каждые 15 минут', 15, RecurrenceIntervalUnit.minutes),
        ('раз в два часа', 2, RecurrenceIntervalUnit.hours),
        ('через день', 2, RecurrenceIntervalUnit.days),
        ('каждые 3 недели', 3, RecurrenceIntervalUnit.weeks),
        ('каждые 999 месяцев', 999, RecurrenceIntervalUnit.months),
      ]) {
        final v = parse('Завтра в 08:15 проверить датчик, ${x.$1}');
        expect(v.error, isNull, reason: x.$1);
        expect(v.input, 'Завтра в 08:15 проверить датчик');
        expect((v.rule!.interval, v.rule!.intervalUnit), (x.$2, x.$3));
        expect(v.rule!.timesOfDay, isEmpty);
      }
    },
  );
  test(
    'labelled repeat bounds and slots are order independent, preserve parent deadline',
    () {
      final inputs = [
        'Поверка, дата: 30.12.2026, время: 08:15, повтор: ежедневно, начало повтора: 28.12.2026, окончание повтора: 05.01.2027, время повтора: 08:15 и 18:30',
        'начало повтора: 28.12.2026, Поверка, повтор: ежедневно, дата: 30.12.2026, время: 08:15, время повтора: 08:15, 18:30, дата окончания повтора: 05.01.2027 включительно',
      ];
      for (final input in inputs) {
        final v = parse(input);
        expect(v.error, isNull, reason: input);
        expect(v.input, 'Поверка, дата: 30.12.2026, время: 08:15');
        final r = v.rule!;
        expect(r.startDate, DateTime(2026, 12, 28));
        expect(r.endDate, DateTime(2027, 1, 5, 23, 59, 59, 999, 999));
        expect(r.timesOfDay, [
          const TimeOfDay(hour: 8, minute: 15),
          const TimeOfDay(hour: 18, minute: 30),
        ]);
        final t = task(r).copyWith(
          dueDate: DateTime(2026, 12, 30),
          dueTime: const TimeOfDay(hour: 8, minute: 15),
        );
        final service = RecurrenceService();
        expect(
          service.occurrencesForRange(
            task: t,
            from: DateTime(2027, 1, 5),
            to: DateTime(2027, 1, 7),
          ),
          [DateTime(2027, 1, 5, 8, 15), DateTime(2027, 1, 5, 18, 30)],
        );
      }
    },
  );
  test(
    'prefix anchor applies only when explicitly attached; parent date remains source',
    () {
      final x = parse('Проверить фильтр, начиная с завтра ежедневно в 08:00');
      expect(x.error, isNull);
      expect(x.input, 'Проверить фильтр');
      expect(x.rule!.startDate, DateTime(2026, 12, 28));
      final due = parse('Завтра проверить фильтр, ежедневно в 08:00');
      expect(due.input, 'Завтра проверить фильтр');
      expect(due.rule!.startDate, isNull);
    },
  );
  test(
    'separate labels fail closed when duplicate, negated, incomplete or in literals',
    () {
      for (final s in [
        'ежедневно с завтра, начало повтора: послезавтра',
        'ежедневно в 08:00, время повтора: 09:00',
        'без повтора, начало повтора: завтра',
        'ежедневно, окончание повтора: 31.02.2027',
        'время повтора: 09:00',
        'ежедневно, время повтора: 09:00, 25:00',
        'не начиная с завтра ежедневно',
        'каждые две',
        'раз в 3',
        'Задача, каждый 4',
      ]) {
        final v = parse(s);
        expect(v.error, isNotNull, reason: s);
        expect(v.rule, isNull);
        expect(v.input, s);
      }
      const note =
          'Описание: «начало повтора: завтра», подзадача: каждую неделю проверять записи';
      expect(parse(note).rule, isNull);
      expect(parse(note).input, note);
      const text = 'Проверить каждые две строки';
      expect(parse(text).error, isNull);
    },
  );
  test('weekly calendar filters, slots, inclusive bounds and JSON roundtrip', () {
    final v = parse(
      'Проверить фильтр, повтор: каждые 2 недели по пн и ср в 08:15 и 18:30 с завтра по 13.01.2027 включительно',
    );
    expect(v.error, isNull);
    final r = v.rule!;
    expect(v.input, 'Проверить фильтр');
    expect(r.selectedWeekdays, [1, 3]);
    expect(r.startDate, DateTime(2026, 12, 28));
    expect(r.endDate, DateTime(2027, 1, 13, 23, 59, 59, 999, 999));
    expect(r.timesOfDay.length, 2);
    expect(RecurrenceRule.fromJson(r.toJson()).toJson(), r.toJson());
    expect(KeeperRepeatSpec.describe(r), contains('Пн, Ср'));
    final occurrences = const RecurrenceService().occurrencesForRange(
      task: task(r),
      from: DateTime(2026, 12, 28),
      to: DateTime(2027, 1, 20),
    );
    expect(occurrences, [
      for (final d in [
        DateTime(2026, 12, 28),
        DateTime(2026, 12, 30),
        DateTime(2027, 1, 11),
        DateTime(2027, 1, 13),
      ])
        for (final t in [
          const TimeOfDay(hour: 8, minute: 15),
          const TimeOfDay(hour: 18, minute: 30),
        ])
          DateTime(d.year, d.month, d.day, t.hour, t.minute),
    ]);
  });
  test(
    'multiple month days enumerate real calendar dates, never clamp February',
    () {
      for (final s in [
        'по 1 и 31 числам каждого месяца',
        'ежемесячно по 1 и 31 числам',
      ]) {
        final v = parse('Оплатить счёт, $s');
        expect(v.error, isNull);
        final r = v.rule!;
        expect(r.selectedMonthDays, [1, 31]);
        expect(r.intervalUnit, RecurrenceIntervalUnit.months);
        final occurrences = const RecurrenceService().occurrencesForRange(
          task: task(r),
          from: DateTime(2027),
          to: DateTime(2027, 3, 2),
        );
        expect(occurrences, [
          DateTime(2027, 1, 1, 8),
          DateTime(2027, 1, 31, 8),
          DateTime(2027, 2, 1, 8),
          DateTime(2027, 3, 1, 8),
        ]);
      }
    },
  );
  test('multi-month interval and ordinal days keep deadlines independent', () {
    for (final suffix in [
      'каждые 2 месяца 1-го и 15-го',
      'раз в два месяца по 1 и 15 числам',
    ]) {
      final result = parse(
        'Проверить фильтр, $suffix в 08:00 с 01.01.2027 до 15.05.2027',
      );
      expect(result.error, isNull, reason: suffix);
      expect(result.input, 'Проверить фильтр');
      final r = result.rule!;
      expect(r.type, RecurrenceType.custom);
      expect(r.interval, 2);
      expect(r.intervalUnit, RecurrenceIntervalUnit.months);
      expect(r.selectedMonthDays, [1, 15]);
      expect(KeeperRepeatSpec.describe(r), contains('2 мес.'));
      final saved = RecurrenceRule.fromJson(r.toJson());
      final candidate = task(saved).copyWith(dueDate: DateTime(2027, 1, 1));
      final service = RecurrenceService();
      expect(
        service.occurrencesForRange(
          task: candidate,
          from: DateTime(2027),
          to: DateTime(2027, 6, 1),
        ),
        [
          for (final m in [1, 3, 5])
            for (final day in [1, 15]) DateTime(2027, m, day, 8),
        ],
      );
      final invalid = candidate.copyWith(dueDate: DateTime(2027, 2, 1));
      expect(
        service.occurrencesInRange(
          task: invalid,
          from: invalid.dueDateTime,
          to: invalid.dueDateTime,
        ),
        isEmpty,
      );
      expect(
        service.occurrencesInRange(
          task: candidate,
          from: candidate.dueDateTime,
          to: candidate.dueDateTime,
        ),
        [DateTime(2027, 1, 1, 8)],
      );
    }
  });
  test('exact literal boundaries, no inferred scheduler side effects', () {
    for (final s in [
      'Купить книгу «Каждый день»',
      'Описание: бригада работает по будням, проверяет фильтр каждый день',
      'Подзадача: выяснить, когда открыто, по субботам или воскресеньям',
      'Проверить каждый раздел',
      'Завтра в 18:00 сдать отчёт',
      'Название: отчёт по средам',
    ]) {
      final v = parse(s);
      expect(v.rule, isNull, reason: s);
      expect(v.error, isNull, reason: s);
      expect(v.input, s);
    }
    const s = 'Описание: приходи каждый день, повтор: по будням';
    final v = parse(s);
    expect(v.input, 'Описание: приходи каждый день');
    expect(v.rule!.selectedWeekdays, [1, 2, 3, 4, 5]);
  });
  test(
    'unsupported, ambiguous, invalid, or negated directives do not partially apply',
    () {
      for (final s in [
        'каждые 1000 дней',
        'повтор: каждые -2 дня',
        'каждые 0 минут',
        'каждые 2 часа в 09:00 и 18:00',
        'по 0 и 15 числам каждого месяца',
        'по 1 и 32 числам каждого месяца',
        'каждые 2 месяца по 1 и 15 числам каждого месяца',
        'не каждый вторник',
        'по пятницам или субботам',
        'ежедневно в 17:65',
        'ежедневно с 31.02.2027',
        'ежедневно с 20.01.2027 до 18.01.2027',
        'ежедневно и еженедельно',
        'ежедневно кроме пятницы',
        'без повтора, еженедельно',
        'ежедневно в девять',
        'отчёт, повтор: не знаю',
      ]) {
        final v = parse(s);
        expect(v.error, isNotNull, reason: s);
        expect(v.rule, isNull);
        expect(v.input, s);
      }
    },
  );
  test(
    'reject native labels in literal interiors, including UTF-16 offsets',
    () {
      const s =
          '🦉 «каждый день», подзадача: спросить про повтор, повтор: по будням';
      final a = s.indexOf('каждый день'),
          b = s.indexOf('повтор'),
          c = s.indexOf('по будням');
      expect(KeeperRepeatSpec.protectedSpan(s, a, a + 11), isTrue);
      expect(KeeperRepeatSpec.protectedSpan(s, b, b + 6), isTrue);
      expect(
        KeeperRepeatSpec.protectedSpan(s, c, c + 'по будням'.length),
        isFalse,
      );
      expect(KeeperRepeatSpec.protectedSpan(s, -1, 1), isTrue);
    },
  );
  test(
    'validate first fixed slot in the system time zone; elapsed time remains a duration',
    () {
      final local = DateTime(2027, 3, 28, 2, 30);
      final gap = local.hour != 2 || local.minute != 30;
      final fixed = parse('ежедневно в 02:30 с 28.03.2027');
      expect(fixed.error != null, gap);
      final elapsed = parse('каждые 2 часа с 28.03.2027').rule!;
      final testTask = task(elapsed);
      final entries = const RecurrenceService().occurrencesForRange(
        task: testTask,
        from: DateTime(2027, 3, 28),
        to: DateTime(2027, 3, 29),
      );
      expect(entries.length, greaterThan(2));
      for (var i = 1; i < entries.length; i++) {
        expect(entries[i].difference(entries[i - 1]), const Duration(hours: 2));
      }
    },
  );
  test('natural suffixes and explicit inclusive date labels', () {
    expect(
      parse('еженедельно в понедельник и в пятницу').rule!.selectedWeekdays,
      [1, 5],
    );
    expect(parse('ежемесячно 1 и 15 числа').rule!.selectedMonthDays, [1, 15]);
    final month = parse('ежедневно до конца месяца').rule!.endDate!;
    expect(
      [month.year, month.month, month.day, month.hour],
      [2026, 12, 31, 23],
    );
    expect(parse('по пн–пт').error, isNotNull);
    expect(parse('повтор: нет').rule!.isEnabled, isFalse);
  });
  test('standalone, prefix and disabled are distinct from absence', () {
    expect(parse('без повтора').rule!.isEnabled, isFalse);
    expect(parse('Убери повтор').rule!.isEnabled, isFalse);
    expect(
      parse('Поставь задачу каждый день пить воду').input,
      'Поставь задачу пить воду',
    );
    expect(parse('Каждый день пить воду').input, 'пить воду');
    expect(
      parse('пить воду, каждый день, напоминание: за 5 минут').input,
      'пить воду, напоминание: за 5 минут',
    );
    expect(parse('Повтор: каждую пятницу').rule!.selectedWeekdays, [5]);
    expect(parse('по выходным').rule!.selectedWeekdays, [6, 7]);
    expect(parse('еженедельно').rule!.type, RecurrenceType.weekly);
    expect(parse('каждый год').rule!.type, RecurrenceType.yearly);
  });
}

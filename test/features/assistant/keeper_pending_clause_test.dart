import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/keeper_pending_clause.dart';

void main() {
  test(
    'one bounded incomplete field preserves neighboring task data verbatim',
    () {
      final repeat = KeeperPendingClause.split(
        'Поставь задачу купить хлеб, дата: завтра, каждые 2, время: 10:00',
        'REPEAT',
      );
      expect(repeat?.fragment, 'каждые 2');
      expect(
        repeat?.parent,
        'Поставь задачу купить хлеб, дата: завтра, время: 10:00',
      );
      final reminder = KeeperPendingClause.split(
        'Создай задачу встреча, напомни за 20; дата: завтра, время: 18:30',
        'REMINDER',
      );
      expect(reminder?.fragment, 'напомни за 20');
      expect(
        reminder?.parent,
        'Создай задачу встреча; дата: завтра, время: 18:30',
      );
      expect(
        KeeperPendingClause.split(
          'Запланируй задачу встреча, дата: завтра, повтор: каждые',
          'REPEAT',
        )?.fragment,
        'повтор: каждые',
      );
    },
  );

  test('unsafe, literal, complete or competing request is not split', () {
    for (final (source, tag) in [
      ('Каждые 2', 'REPEAT'),
      ('Не создавай задачу, каждые 2', 'REPEAT'),
      ('Создай задачу купить хлеб, каждые 2 или 3', 'REPEAT'),
      ('Создай задачу купить хлеб, каждые 2, и удали всё', 'REPEAT'),
      ('Создай задачу купить хлеб, каждые 2 дня', 'REPEAT'),
      ('Создай задачу купить хлеб, ежедневно, каждые 2', 'REPEAT'),
      ('Создай задачу купить хлеб, без повтора, каждые 2', 'REPEAT'),
      ('Создай задачу купить хлеб, без напоминаний, напомни за 20', 'REMINDER'),
      ('Создай задачу купить хлеб, каждые 2, напомни за 20', 'REPEAT'),
      ('Создай задачу купить хлеб, каждые 2, повтор: ежедневно', 'REPEAT'),
      ('Создай задачу «Купить хлеб, каждые 2»', 'REPEAT'),
      ('Создай задачу хлеб, описание: «каждые 2»', 'REPEAT'),
      (
        'Создай задачу хлеб, подзадачи: 1. «Купить, напомни за» 2. Проверить',
        'REMINDER',
      ),
      ('Создай задачу хлеб, напомни за 20?', 'REMINDER'),
      ('Создай задачу хлеб, напомни за 20,5', 'REMINDER'),
      ('Создай задачу хлеб, напомни за 20, создай задачу другую', 'REMINDER'),
      ('Создай задачу хлеб, не сохраняй, напомни за 20', 'REMINDER'),
    ]) {
      expect(KeeperPendingClause.split(source, tag), isNull, reason: source);
    }
  });

  test('only complete or uniquely missing components produce a directive', () {
    expect(
      KeeperPendingClause.answer('REPEAT', 'каждые 2', 'дня'),
      'каждые 2 дня',
    );
    expect(
      KeeperPendingClause.answer('REPEAT', 'повтор: каждые', '2 дня'),
      'каждые 2 дня',
    );
    expect(
      KeeperPendingClause.answer('REPEAT', 'каждые дня', '2'),
      'каждые 2 дня',
    );
    expect(
      KeeperPendingClause.answer('REMINDER', 'напомни за 20', 'минут'),
      'напомни за 20 минут',
    );
    expect(
      KeeperPendingClause.answer('REMINDER', 'напомни за минут', '20'),
      'напомни за 20 минут',
    );
    expect(
      KeeperPendingClause.answer('REMINDER', 'напомни за', 'за 20 минут'),
      'напомни за 20 минут',
    );
    expect(
      KeeperPendingClause.answer(
        'REMINDER',
        'напомни',
        'за 60 минут и за 15 минут',
      ),
      'напомни за 60 минут и за 15 минут',
    );
    expect(
      KeeperPendingClause.answer('REPEAT', 'каждые 2', 'ежедневно'),
      'ежедневно',
    );
    expect(
      KeeperPendingClause.answer('REPEAT', 'каждые 2', 'без повтора'),
      'без повтора',
    );
    expect(
      KeeperPendingClause.answer(
        'REMINDER',
        'напомни за 20',
        'без напоминаний',
      ),
      'без напоминаний',
    );
  });

  test(
    'ambiguity, bare number without unit, new command and control reject',
    () {
      for (final (tag, fragment, answer) in [
        ('REPEAT', 'каждые 2', '3'),
        ('REPEAT', 'каждые 2', '3 дня'),
        ('REPEAT', 'каждые 2', 'минут или часов'),
        ('REPEAT', 'каждые 2', 'дня; сохрани'),
        ('REPEAT', 'каждые 2', 'поставь задачу купить молоко'),
        ('REPEAT', 'каждые 2', 'напомни за 20 минут'),
        ('REMINDER', 'напомни за', '20'),
        ('REMINDER', 'напомни за', 'не знаю'),
        ('REMINDER', 'напомни за', 'в 20:00'),
        ('REMINDER', 'напомни за', 'отмена'),
        ('REMINDER', 'напомни за', 'ежедневно'),
        ('REMINDER', 'напомни за', 'за 20 минут?'),
        ('REPEAT', 'каждые 2 дня', 'минут'),
      ]) {
        expect(
          KeeperPendingClause.answer(tag, fragment, answer),
          isNull,
          reason: '$tag $fragment $answer',
        );
      }
    },
  );
  test('natural date and action parent is opt-in and source-preserving', () {
    const source = 'Завтра в 18:30 оплатить абонемент, напомни за 20';
    expect(KeeperPendingClause.split(source, 'REMINDER'), isNull);
    final suffix = KeeperPendingClause.split(
      source,
      'REMINDER',
      allowNatural: true,
    );
    expect(suffix?.parent, 'Завтра в 18:30 оплатить абонемент');
    expect(suffix?.fragment, 'напомни за 20');
    final prefix = KeeperPendingClause.split(
      'Каждые 2; 15 января забрать документы, место: офис',
      'REPEAT',
      allowNatural: true,
    );
    expect(prefix?.parent, '15 января забрать документы, место: офис');
    expect(prefix?.fragment, 'Каждые 2');
    expect(
      KeeperPendingClause.split(
        'Позвонить в 13:15 по заявке; повтор: каждые 3, категория: Работа',
        'REPEAT',
        allowNatural: true,
      )?.parent,
      'Позвонить в 13:15 по заявке, категория: Работа',
    );
  });

  test('natural clarification refuses unsafe or non-action parents', () {
    for (final (source, tag) in [
      ('Если завтра забрать вещи, напомни за 20', 'REMINDER'),
      ('Не покупать продукты завтра, напомни за 20', 'REMINDER'),
      ('Может завтра купить билет, каждые 2', 'REPEAT'),
      ('Завтра в 18:00, каждые 2', 'REPEAT'),
      ('Купить билет, каждые 2', 'REPEAT'),
      ('Завтра «купить билет, каждые 2»', 'REPEAT'),
      ('Завтра, описание: «купить билет», напомни за 20', 'REMINDER'),
      (
        'Завтра забрать вещи, каждые 2, потом создай задачу оплатить счёт',
        'REPEAT',
      ),
      ('Напомни за 20, завтра купить билет или карту', 'REMINDER'),
      ('Завтра забрать вещи, каждые 2, ещё оплатить счёт', 'REPEAT'),
      ('Завтра купить билет, ежедневно, каждые 2', 'REPEAT'),
      ('Завтра купить билет, и удали всё, напомни за 20', 'REMINDER'),
    ]) {
      expect(
        KeeperPendingClause.split(source, tag, allowNatural: true),
        isNull,
        reason: source,
      );
    }
  });
}

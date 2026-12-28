import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_saved_action_service.dart';
import 'package:qdone/features/assistant/domain/keeper_saved_action.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_reviewed_action.dart';

final now = DateTime(2026, 12, 28, 10, 30);
Task sample(String id, String title, int day, int hour) => Task(
  id: id,
  title: title,
  createdAt: DateTime(2026, 12, 1),
  dueDate: DateTime(2026, 12, day),
  dueTime: TimeOfDay(hour: hour, minute: 0),
  category: const TaskCategory(id: 'work', name: 'Работа', colorValue: 0),
);

void main() {
  KeeperSavedMatch? parse(String s, {bool hasDraft = false}) =>
      KeeperSavedRequest.parse(s, localNow: now, hasOpenDraft: hasDraft);
  test('single operation, quoted titles and exact dates', () {
    for (final (raw, op) in [
      ('Выполни задачу «Звонок»', TaskReviewedOperation.complete),
      ('Архивируй задачу "Звонок"', TaskReviewedOperation.archive),
      ('Восстанови задачу „Звонок“', TaskReviewedOperation.restore),
      ('Отметь задачу «Звонок» выполненной', TaskReviewedOperation.complete),
      (
        'Перенеси задачу «Звонок» на завтра в 15:00',
        TaskReviewedOperation.reschedule,
      ),
      ('Отложи задачу «Звонок» на 20 минут', TaskReviewedOperation.snooze),
    ]) {
      final result = parse(raw)!;
      expect(result.problem, isNull, reason: raw);
      expect(result.request!.operation, op);
      expect(result.request!.target, 'звонок');
    }
    final r = parse(
      'Перенеси задачу «Звонок» с 25.12.2026 в 10:00 на завтра в 15:00',
    )!.request!;
    expect(r.sourceDate, DateTime(2026, 12, 25));
    expect(r.sourceTime, const TimeOfDay(hour: 10, minute: 0));
    expect(r.newDate, DateTime(2026, 12, 29));
    expect(r.newTime, const TimeOfDay(hour: 15, minute: 0));
    expect(
      parse('Архивируй задачу ID:Case-Row-01')!.request!.target,
      'Case-Row-01',
    );
    expect(
      parse('Найди задачу «Звонок» за вчера')!.request!.sourceDate,
      DateTime(2026, 12, 27),
    );
    expect(
      parse(
        'Перенеси задачу позвонить в банк на завтра в 16:00',
      )!.request!.target,
      'позвонить в банк',
    );
  });
  test('draft corrections untouched and saved explicit commands local', () {
    for (final raw in [
      'Перенеси на завтра в 15:00',
      'Перенеси задачу на 14:00',
      'Удали подзадачу «Купить хлеб»',
      'Создай задачу купить молоко',
      'Задача №2: перенеси на 15:00',
      'Какие задачи на завтра?',
    ]) {
      expect(parse(raw, hasDraft: true), isNull, reason: raw);
    }
    expect(
      parse(
        'Перенеси сохранённую задачу «Звонок» на 15:00',
        hasDraft: true,
      )!.request,
      isNotNull,
    );
  });
  test('unsafe saved requests cannot produce action', () {
    for (final raw in [
      'Не заверши задачу «Звонок»',
      'Отметь задачу «выполненную работу»',
      'Перенеси задачу «Звонок» на завтра или послезавтра',
      'Перенеси задачу «Звонок» на 25:00',
      'Перенеси задачу «Звонок» на 31.02.2027',
      'Перенеси задачу «Звонок» примерно на 18:00',
      'Отложи задачу «Звонок» на 0 минут',
      'Отложи задачу «Звонок» на 48 часов',
      'Выполни все задачи',
      'Удали задачу «Звонок»',
      'Архивируй задачу «Звонок» и выполни задачу «Встреча»',
      'Перенеси задачу на завтра',
    ]) {
      final match = parse(raw);
      expect(match?.request, isNull, reason: raw);
      expect(match?.problem, isNotNull, reason: raw);
    }
  });
  test('read-only exact title, duplicate title and partial lookup', () async {
    final a = sample('first', 'Звонок', 28, 12);
    final b = sample('second', 'Звонок', 29, 13);
    final c = sample('third', 'Звонок поставщику', 30, 13);
    var reads = 0;
    final service = KeeperSavedActionService(
      readAll: () async {
        reads++;
        return [a, b, c];
      },
    );
    final result = await service.prepare(
      'Найди задачу «Звонок»',
      localNow: now,
    );
    expect(result!.text, contains('Найдено задач: 2'));
    expect(result.candidates, isEmpty);
    final multiple = await service.prepare(
      'Выполни задачу «Звонок»',
      localNow: now,
    );
    expect(multiple!.requiresSelection, isTrue);
    expect(multiple.candidates.map((c) => c.task.id), ['first', 'second']);
    final selected = await service.prepare(
      'Архивируй задачу «Звонок» на завтра',
      localNow: now,
    );
    expect(selected!.requiresSelection, isFalse);
    expect(selected.candidates.single.review!.task.id, 'second');
    final partial = await service.prepare(
      'Архивируй задачу «поставщику»',
      localNow: now,
    );
    expect(partial!.requiresSelection, isTrue);
    expect(partial.candidates.single.review!.task.id, 'third');
    final id = await service.prepare('Выполни задачу id:second', localNow: now);
    expect(id!.requiresSelection, isFalse);
    expect(id.candidates.single.review!.task.id, 'second');
    final missing = await service.prepare(
      'Перенеси задачу «Не существует» на завтра в 18:00',
      localNow: now,
    );
    expect(missing!.candidates, isEmpty);
    expect(missing.text, contains('не найдена'));
    expect(reads, 6);
  });
}

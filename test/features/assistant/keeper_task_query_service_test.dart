import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/keeper_task_query_service.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_occurrence_completion.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2030, 12, 27, 21, 30);
Task _task(
  String id,
  DateTime day,
  int hour, {
  String? title,
  int minute = 0,
  TaskStatus status = TaskStatus.active,
  bool archived = false,
  RecurrenceRule rule = const RecurrenceRule(),
}) => Task(
  id: id,
  title: title ?? id,
  createdAt: DateTime(2030, 12, 1),
  dueDate: DateTime(day.year, day.month, day.day),
  dueTime: TimeOfDay(hour: hour, minute: minute),
  status: status,
  isArchived: archived,
  recurrenceRule: rule,
  category: const TaskCategory(
    id: 'work',
    name: 'Работа',
    colorValue: 0xff000000,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late QDoneDatabase db;
  late LocalTaskRepository repo;
  late KeeperTaskQueryService service;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = QDoneDatabase(NativeDatabase.memory());
    repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
    await repo.initialize();
    service = KeeperTaskQueryService.fromRepository(repo);
  });
  tearDown(() async => db.close());

  Future<String> snapshot() async => jsonEncode({
    'tasks': (await repo.readAll()).map((t) => t.toJson()).toList(),
    'completions': (await repo.readCompletionHistory())
        .map((t) => t.toJson())
        .toList(),
  });

  test(
    'today/tomorrow/range read actual rows and repeating completion projections; no writes',
    () async {
      final today = DateTime(2030, 12, 27), tomorrow = DateTime(2030, 12, 28);
      final beforeDay = DateTime(2030, 12, 26);
      final recurring = _task(
        'repeat',
        today,
        18,
        title: 'Витамины',
        rule: RecurrenceRule(
          isEnabled: true,
          type: RecurrenceType.daily,
          startDate: beforeDay,
          timesOfDay: const [
            TimeOfDay(hour: 9, minute: 0),
            TimeOfDay(hour: 18, minute: 0),
          ],
        ),
      );
      await repo.saveAll([
        recurring,
        _task('today', today, 18, title: 'Встреча'),
        _task('tomorrow', tomorrow, 8, title: 'Документы'),
        _task('done', today, 12, title: 'Почта', status: TaskStatus.completed),
        _task('old', beforeDay, 20, title: 'Опоздавшая'),
        _task('archive', today, 18, title: 'Скрытая', archived: true),
        _task(
          'arch-status',
          today,
          18,
          title: 'Архив',
          status: TaskStatus.archived,
        ),
      ]);
      // Completed recurring slot; underlying row now points to 18:00.
      await repo.putCompletion(
        TaskOccurrenceCompletion(
          id: 'completed-9',
          key: (taskId: recurring.id, day: 20301227, minute: 540),
          completedAt: DateTime(2030, 12, 27, 10),
          completedDay: 20301227,
        ),
      );
      final original = await snapshot();
      final todayReply = (await service.reply(
        'Какие задачи на сегодня?',
        localNow: _now,
      ))!;
      expect(todayReply.draft, isNull);
      expect(todayReply.text, contains('27.12.2030'));
      expect(todayReply.text, contains('Всего: 4. Выполнено: 2. Осталось: 2.'));
      expect(todayReply.text, contains('09:00 — ✓ Витамины'));
      expect(todayReply.text, contains('18:00 — Витамины'));
      expect(todayReply.text, contains('18:00 — Встреча'));
      expect(
        todayReply.text,
        contains('Совпадений точного времени невыполненных задач: 1.'),
      );
      for (final s in ['Скрытая', 'Архив', 'Документы', 'Опоздавшая']) {
        expect(todayReply.text, isNot(contains(s)));
      }
      final tomorrowReply = (await service.reply(
        'что у меня завтра',
        localNow: _now,
      ))!;
      expect(
        tomorrowReply.text,
        contains('Всего: 3. Выполнено: 0. Осталось: 3.'),
      );
      expect(tomorrowReply.text, contains('08:00 — Документы'));
      final range = (await service.reply(
        'задачи с 27.12 по 28.12',
        localNow: _now,
      ))!;
      expect(range.text, contains('Всего: 7. Выполнено: 2. Осталось: 5.'));
      expect(range.text, contains('28.12.2030 08:00 — Документы'));
      final count = (await service.reply(
        'сколько задач на сегодня',
        localNow: _now,
      ))!;
      expect(count.text, contains('Всего: 4.'));
      expect(count.text, isNot(contains('Встреча')));
      expect(await snapshot(), original);
    },
  );

  test(
    'overdue matches QDone open row/current-pointer rule at local midnight',
    () async {
      final oldDay = DateTime(2030, 12, 26), today = DateTime(2030, 12, 27);
      await repo.saveAll([
        _task('yesterday', oldDay, 23, minute: 59),
        _task('thisMorning', today, 8),
        _task('completedY', oldDay, 5, status: TaskStatus.completed),
        _task('archivedY', oldDay, 5, archived: true),
        _task(
          'recurring',
          oldDay,
          18,
          rule: const RecurrenceRule(
            isEnabled: true,
            type: RecurrenceType.daily,
          ),
        ),
      ]);
      final original = await snapshot();
      final reply = (await service.reply(
        'Покажи просроченные задачи',
        localNow: _now,
      ))!;
      expect(reply.text, contains('Просрочено: 2.'));
      expect(reply.text, contains('26.12.2030 23:59 — yesterday'));
      expect(reply.text, contains('26.12.2030 18:00 — recurring'));
      expect(reply.text, isNot(contains('thisMorning')));
      expect(reply.text, isNot(contains('completedY')));
      expect(reply.text, isNot(contains('archivedY')));
      final atMidnight = (await service.reply(
        'сколько просроченных задач',
        localNow: DateTime(2030, 12, 28),
      ))!;
      expect(atMidnight.text, contains('Просрочено: 3.'));
      expect(atMidnight.text, isNot(contains('recurring')));
      expect(await snapshot(), original);
    },
  );

  test(
    'exact coincident minute only; same parent and completed recurrence are not conflicts',
    () async {
      final today = DateTime(2030, 12, 27);
      final completed = _task(
        'repeat-done',
        today,
        18,
        rule: const RecurrenceRule(isEnabled: true, type: RecurrenceType.daily),
      );
      await repo.saveAll([
        _task('one', today, 18),
        _task('two', today, 18),
        _task('minute-later', today, 18, minute: 1),
        _task('different-day', DateTime(2030, 12, 28), 18),
        _task('done', today, 18, status: TaskStatus.completed),
        _task('archive', today, 18, archived: true),
        completed,
      ]);
      await repo.putCompletion(
        TaskOccurrenceCompletion(
          id: 'done-slot',
          key: (taskId: completed.id, day: 20301227, minute: 1080),
          completedAt: DateTime(2030, 12, 27, 19),
          completedDay: 20301227,
        ),
      );
      final original = await snapshot();
      final matches = await service.coincidentTasks(
        DateTime(2030, 12, 27, 18),
        localNow: _now,
      );
      expect(matches.map((t) => t.id), ['one', 'two']);
      expect(await snapshot(), original);
    },
  );

  test(
    'unrecognized input and invalid range perform zero reads; errors do not claim empty plan',
    () async {
      var reads = 0;
      final unavailable = KeeperTaskQueryService(
        readForRange: (_, _) async {
          reads++;
          throw StateError('unavailable');
        },
        readAll: () async {
          reads++;
          throw StateError('unavailable');
        },
      );
      expect(
        await unavailable.reply(
          'Создай задачу проверить планы',
          localNow: _now,
        ),
        isNull,
      );
      final invalid = (await unavailable.reply(
        'задачи на 30.02.2031',
        localNow: _now,
      ))!;
      expect(invalid.text, contains('Уточните даты'));
      expect(invalid.draft, isNull);
      expect(reads, 0);
      await expectLater(
        unavailable.reply('задачи на сегодня', localNow: _now),
        throwsFormatException,
      );
      expect(reads, 1);
      await expectLater(
        unavailable.reply('покажи просроченные задачи', localNow: _now),
        throwsFormatException,
      );
      expect(reads, 2);
      expect(
        (await service.reply('задачи завтра', localNow: _now))!.text,
        contains('Запланированных задач нет'),
      );
      expect(
        (await service.reply('просроченные задачи', localNow: _now))!.text,
        'Просроченных задач нет.',
      );
    },
  );

  test(
    'large lists are bounded and named as truncated, without inventing exact counts',
    () async {
      final day = DateTime(2030, 12, 27);
      final longTitle = List.filled(200, '😀').join();
      await repo.saveAll(
        List.generate(
          30,
          (i) => _task('t$i', day, 9, minute: i, title: longTitle),
        ),
      );
      final result = (await service.reply('план дня', localNow: _now))!;
      expect(result.text, contains('Всего: 30.'));
      expect(result.text, contains('Показаны первые 15 из 30'));
      expect(result.text.length, lessThan(5000));
    },
  );
  test(
    'remaining query filters completed slots including recurrence history, normal plan unchanged',
    () async {
      final day = DateTime(2030, 12, 27);
      final repeat = _task(
        'repeat',
        day,
        9,
        rule: const RecurrenceRule(
          isEnabled: true,
          type: RecurrenceType.daily,
          timesOfDay: [
            TimeOfDay(hour: 9, minute: 0),
            TimeOfDay(hour: 18, minute: 0),
          ],
        ),
      );
      await repo.saveAll([
        repeat,
        _task('active', day, 12),
        _task('already-done', day, 13, status: TaskStatus.completed),
        _task('arch', day, 14, archived: true),
      ]);
      await repo.putCompletion(
        TaskOccurrenceCompletion(
          id: 'completed-9',
          key: (taskId: repeat.id, day: 20301227, minute: 540),
          completedAt: DateTime(2030, 12, 27, 10),
          completedDay: 20301227,
        ),
      );
      final original = await snapshot();
      final remaining = (await service.reply(
        'что у меня осталось сделать сегодня?',
        localNow: _now,
      ))!;
      expect(remaining.text, contains('Осталось: 2.'));
      expect(remaining.text, contains('18:00 — repeat'));
      expect(remaining.text, contains('12:00 — active'));
      expect(remaining.text, isNot(contains('09:00')));
      expect(remaining.text, isNot(contains('already-done')));
      final count = (await service.reply(
        'сколько невыполненных задач на сегодня',
        localNow: _now,
      ))!;
      expect(count.text, contains('Осталось: 2.'));
      expect(count.text, isNot(contains('repeat')));
      final all = (await service.reply('план дня', localNow: _now))!;
      expect(all.text, contains('Всего: 4. Выполнено: 2. Осталось: 2.'));
      expect(await snapshot(), original);
    },
  );
}

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/data/keeper_saved_action_service.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/reminder.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/domain/entities/task_subtask.dart';
import 'package:qdone/features/tasks/domain/services/task_mutation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../support/painted_transition.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;

final fixed = DateTime(2030, 5, 10, 10);
Task makeTask(
  String id,
  DateTime day, {
  String title = 'Звонок',
  bool repeat = false,
}) => Task(
  id: id,
  title: title,
  createdAt: fixed.subtract(const Duration(days: 1)),
  dueDate: DateTime(day.year, day.month, day.day),
  dueTime: const TimeOfDay(hour: 14, minute: 0),
  category: const TaskCategory(id: 'work', name: 'Работа', colorValue: 0),
  recurrenceRule: repeat
      ? const RecurrenceRule(type: RecurrenceType.daily, isEnabled: true)
      : const RecurrenceRule(),
  reminders: [
    Reminder(
      id: '$id-a',
      taskId: id,
      dateTime: DateTime(day.year, day.month, day.day, 13, 30),
    ),
    Reminder(
      id: '$id-b',
      taskId: id,
      dateTime: DateTime(day.year, day.month, day.day, 13),
      isEnabled: false,
    ),
  ],
  subtasks: const [TaskSubtask(id: 'step-1', title: 'Документы')],
);

final class _NoModelBridge extends KeeperBridge {
  int calls = 0;
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    calls++;
    throw StateError('saved tasks must bypass native model');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences prefs;
  late QDoneDatabase db;
  late LocalTaskRepository repo;
  late QuietScheduler scheduler;
  late KeeperSavedActionService search;
  late TaskMutationService mutations;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = QDoneDatabase(NativeDatabase.memory());
    repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
    await repo.initialize();
    scheduler = QuietScheduler();
    search = KeeperSavedActionService.fromRepository(repo);
    mutations = TaskMutationService(
      repository: repo,
      notificationScheduler: scheduler,
      clock: () => fixed,
    );
  });
  tearDown(() async {
    await db.close();
  });
  test(
    'actual database review guard blocks stale, missing, repeated and canceled actions',
    () async {
      final task = makeTask('first', fixed);
      await repo.upsert(task);
      final response = (await search.prepare(
        'Перенеси задачу «Звонок» на завтра в 15:00',
        localNow: fixed,
      ))!;
      final action = response.candidates.single.review!;
      expect((await repo.getById(task.id))!.dueDateTime, task.dueDateTime);
      expect(scheduler.count, 0);
      expect(
        (await mutations.applyReviewed(action, isCurrent: () => false)).applied,
        false,
      );
      await repo.upsert(task.copyWith(priority: TaskPriority.high));
      expect(
        (await mutations.applyReviewed(action, isCurrent: () => true)).applied,
        false,
      );
      expect(scheduler.count, 0);
      final newAction = (await search.prepare(
        'Перенеси задачу «Звонок» на завтра в 15:00',
        localNow: fixed,
      ))!.candidates.single.review!;
      expect(
        (await mutations.applyReviewed(
          newAction,
          isCurrent: () => true,
        )).applied,
        true,
      );
      final result = (await repo.getById(task.id))!;
      expect(result.dueDateTime, DateTime(2030, 5, 11, 15));
      expect(result.priority, TaskPriority.high);
      expect(
        result.reminders.map((r) => r.id),
        task.reminders.map((r) => r.id),
      );
      expect(result.reminders.map((r) => r.isEnabled), [true, false]);
      expect(result.reminders.map((r) => r.dateTime.hour), [14, 14]);
      expect(result.subtasks.single.id, 'step-1');
      expect(
        (await mutations.applyReviewed(
          newAction,
          isCurrent: () => true,
        )).applied,
        false,
      );
      expect(scheduler.count, 1);
      final archive = (await search.prepare(
        'Архивируй задачу «Звонок»',
        localNow: fixed,
      ))!.candidates.single.review!;
      await repo.delete(task.id);
      expect(
        (await mutations.applyReviewed(archive, isCurrent: () => true)).applied,
        false,
      );
      expect(await repo.readAll(), isEmpty);
      expect(scheduler.count, 1);
    },
  );
  test(
    'real occurrence completion, archive/restore and snooze share ordinary semantics',
    () async {
      final task = makeTask('series', fixed, repeat: true);
      await repo.upsert(task);
      Future<bool> apply(String input) async {
        final action = (await search.prepare(
          input,
          localNow: fixed,
        ))!.candidates.single.review!;
        return (await mutations.applyReviewed(
          action,
          isCurrent: () => true,
        )).applied;
      }

      expect(await apply('Выполни задачу «Звонок»'), true);
      final active = (await repo.getById(task.id))!;
      expect(active.isCompleted, false);
      expect(active.dueDateTime, DateTime(2030, 5, 11, 14));
      expect((await repo.readCompletionHistory()).length, 1);
      expect(await apply('Архивируй задачу «Звонок»'), true);
      expect((await repo.getById(task.id))!.isArchived, true);
      expect(await apply('Восстанови задачу «Звонок»'), true);
      expect((await repo.getById(task.id))!.isArchived, false);
      expect((await repo.readCompletionHistory()).length, 1);
      expect(await apply('Отложи задачу «Звонок» на 30 минут'), true);
      final delayed = (await repo.getById(task.id))!;
      expect(delayed.dueDateTime, DateTime(2030, 5, 10, 10, 30));
      expect(delayed.reminders.single.dateTime, delayed.dueDateTime);
      expect(delayed.subtasks.single.id, 'step-1');
    },
  );
  testWidgets(
    'actual page same-slot ambiguity and confirmation only write selected row',
    (tester) async {
      tester.view.physicalSize = const Size(420, 930);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final a = makeTask('same-a', tomorrow), b = makeTask('same-b', tomorrow);
      await tester.runAsync(() async {
        await repo.upsert(a);
        await repo.upsert(b);
      });
      final bridge = _NoModelBridge();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(scheduler),
          keeperStatusProvider.overrideWith(
            (ref) async => KeeperAvailability.ready,
          ),
          localChatModelProvider.overrideWith((ref) => KeeperLiteModel(bridge)),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: LocalAssistantPage()),
          ),
        ),
      );
      await tester.pumpRouteFrames();
      Future<void> send(String msg) async {
        await tester.enterText(
          find.byKey(const ValueKey('assistant-note')),
          msg,
        );
        await tester.pumpRouteFrames();
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pumpRouteFrames();
      }

      Future<void> tapKey(String key) async {
        final f = find.byKey(ValueKey(key));
        await tester.ensureVisible(f);
        await tester.pumpRouteFrames();
        await tester.tap(f);
        await tester.pumpRouteFrames();
      }

      await send('Архивируй задачу «Звонок»');
      expect(bridge.calls, 0);
      expect(find.byKey(const ValueKey('assistant-saved-apply')), findsNothing);
      expect(find.textContaining('ID: same-a'), findsOneWidget);
      expect(find.textContaining('ID: same-b'), findsOneWidget);
      expect(
        (await tester.runAsync(repo.readAll))!.where((t) => t.isArchived),
        isEmpty,
      );
      await tapKey('assistant-saved-choose-same-b');
      expect(
        find.byKey(const ValueKey('assistant-saved-apply')),
        findsOneWidget,
      );
      expect(
        (await tester.runAsync(repo.readAll))!.where((t) => t.isArchived),
        isEmpty,
      );
      await tapKey('assistant-saved-apply');
      expect(bridge.calls, 0);
      expect(
        (await tester.runAsync(() => repo.getById('same-a')))!.isArchived,
        false,
      );
      expect(
        (await tester.runAsync(() => repo.getById('same-b')))!.isArchived,
        true,
      );
      expect(find.byKey(const ValueKey('assistant-saved-apply')), findsNothing);
      await send('Восстанови задачу id:same-b');
      expect(
        find.byKey(const ValueKey('assistant-saved-apply')),
        findsOneWidget,
      );
      await send('да');
      expect(bridge.calls, 0);
      expect(
        (await tester.runAsync(() => repo.getById('same-b')))!.isArchived,
        true,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpRouteFrames();
    },
  );
}

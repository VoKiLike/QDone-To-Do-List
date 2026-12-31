import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../support/painted_transition.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;

final class _BatchBridge extends KeeperBridge {
  _BatchBridge(this.date);
  final String date;
  final contexts = <String>[];
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    contexts.add(context);
    final isMove = text.toLowerCase().contains('перенеси');
    final values = isMove
        ? [('TIME', '15:00')]
        : [
            ('TITLE', text.contains('встреча') ? 'встреча' : 'звонок'),
            ('DATE', date),
            ('TIME', '18:00'),
          ];
    return {
      'intent': isMove ? 'UPDATE' : 'CREATE',
      'decision': isMove ? 'CORRECT' : 'CREATE',
      'authorization': 'NONE',
      'spans': [
        for (final (label, value) in values)
          if (text.contains(value))
            {
              'label': label,
              'text': value,
              'start': text.indexOf(value),
              'end': text.indexOf(value) + value.length,
            },
      ],
    };
  }
}

void main() {
  testWidgets(
    'actual batch chat, exact warning, targeted correction, save and retry after transcript rollback',
    (tester) async {
      tester.view.physicalSize = const Size(420, 930);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      await tester.runAsync(repo.initialize);
      final year = DateTime.now().year + 1;
      final date = '25.12.$year';
      final bridge = _BatchBridge(date);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
          keeperStatusProvider.overrideWith(
            (ref) async => KeeperAvailability.ready,
          ),
          localChatModelProvider.overrideWith((ref) => KeeperLiteModel(bridge)),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final store = container.read(localChatStoreProvider);
      Future<void> open() async {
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
      }

      Future<void> send(String input) async {
        await tester.enterText(
          find.byKey(const ValueKey('assistant-note')),
          input,
        );
        await tester.pumpRouteFrames();
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pumpRouteFrames();
      }

      ChatThread thread() => store.load(store.active)!;
      Future<void> save(ChatTurn member) async {
        final tile = find.byKey(ValueKey(member.id));
        final button = find.descendant(
          of: tile,
          matching: find.byType(QDoneActionKey),
        );
        if (button.evaluate().isEmpty) {
          final scroll = find.byType(ListView).first;
          await tester.scrollUntilVisible(
            button,
            150,
            scrollable: find.descendant(
              of: scroll,
              matching: find.byType(Scrollable),
            ),
          );
        }
        await Scrollable.ensureVisible(tester.element(button), alignment: .5);
        await tester.pumpRouteFrames();
        expect(button.hitTestable(), findsOneWidget);
        await tester.pumpRouteFrames();
        await tester.tap(button);
        await tester.pumpRouteFrames();
      }

      await open();
      // A single, non-batch KEEPER draft uses insert-once too. No text input
      // or receipt replay writes anything until the explicit save gesture.
      await send('Создай задачу встреча, дата $date, время 18:00');
      final singlePreview = thread();
      final single = singlePreview.turns.last;
      expect(single.draft!.title, 'встреча');
      expect(single.batchCreationId, isNull);
      expect(await repo.readAll(), isEmpty);
      await save(single);
      final original = (await repo.readAll()).single;
      await tester.pumpWidget(const SizedBox.shrink());
      await store.save(singlePreview);
      await open();
      await save(thread().turns.last);
      expect((await repo.readAll()).single.id, original.id);
      expect(thread().turns.last.saved, isTrue);
      // Start a clean room and DB for the existing batch scenarios below.
      await repo.delete(original.id);
      await tester.pumpWidget(const SizedBox.shrink());
      await store.select(null);
      await open();
      bridge.contexts.clear();
      await send(
        'Запиши две отдельные задачи: 1. встреча, дата $date, время 18:00; 2. звонок, дата $date, время 18:00',
      );
      final batch = thread().latestBatchId!;
      final first = thread().batchMember(batch, 1)!;
      final second = thread().batchMember(batch, 2)!;
      expect(first.draft!.title, 'встреча');
      expect(second.draft!.title, 'звонок');
      expect(first.batchCreationId, isNot(second.batchCreationId));
      expect(bridge.contexts, ['', '']);
      expect(await repo.readAll(), isEmpty);
      expect(
        find.textContaining(
          'Ещё карточек этой группы на ту же дату и минуту: 1',
        ),
        findsWidgets,
      );

      final calls = bridge.contexts.length;
      await send('перенеси на 15:00');
      expect(bridge.contexts.length, calls);
      expect(await repo.readAll(), isEmpty);
      await send('Задача №1: перенеси на 15:00');
      final revised = thread().batchMember(batch, 1)!;
      expect(revised.draft!.keeper!.id, first.draft!.keeper!.id);
      expect(
        revised.draft!.keeper!.revision,
        greaterThan(first.draft!.keeper!.revision),
      );
      expect(revised.batchCreationId, first.batchCreationId);
      expect(revised.draft!.keeper!.timeKey, '15:00');
      expect(thread().batchMember(batch, 2)!.draft!.keeper!.timeKey, '18:00');
      expect(bridge.contexts.last, contains('встреча'));
      expect(bridge.contexts.last, isNot(contains('звонок')));
      expect(await repo.readAll(), isEmpty);

      final beforeSave = thread();
      await save(revised);
      final stored = (await repo.readAll()).single;
      expect(stored.id, first.batchCreationId);
      expect(stored.title, 'встреча');
      expect(stored.dueTime, const TimeOfDay(hour: 15, minute: 0));
      expect(thread().batchMember(batch, 1), isNull);
      // Simulate process interruption between committed DB row and chat receipt.
      await tester.pumpWidget(const SizedBox.shrink());
      await store.save(beforeSave);
      await open();
      await save(thread().batchMember(batch, 1)!);
      expect((await repo.readAll()).single.id, stored.id);
      expect(thread().batchMember(batch, 1), isNull);
      await save(thread().batchMember(batch, 2)!);
      final rows = await repo.readAll();
      expect(rows.length, 2);
      expect(rows.map((t) => t.id).toSet(), {
        first.batchCreationId,
        second.batchCreationId,
      });
      expect(thread().batchMember(batch, 2), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

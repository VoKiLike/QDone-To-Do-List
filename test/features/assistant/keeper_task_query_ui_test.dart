import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/data/local_chat_store.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/painted_transition.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;

final class _RecordingBridge extends KeeperBridge {
  final calls = <(String, String)>[];
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    calls.add((text, context));
    final move = text.contains('14:00');
    final source = move
        ? <(String, String)>[('TIME', '14:00')]
        : <(String, String)>[
            ('TITLE', 'Купить молоко'),
            ('DATE', 'завтра'),
            ('TIME', '18:00'),
          ];
    return {
      'intent': move ? 'UPDATE' : 'CREATE',
      'decision': move ? 'CORRECT' : 'CREATE',
      'authorization': 'NONE',
      'spans': [
        for (final (label, value) in source)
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
    'actual assistant page reads SQLite without calling the model or writing tasks, and retains an open draft',
    (tester) async {
      tester.view.physicalSize = const Size(420, 930);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory());
      final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      final now = DateTime.now();
      await tester.runAsync(() async {
        await repo.initialize();
        await repo.upsert(
          Task(
            id: 'scheduled',
            title: 'Встреча в университете',
            createdAt: now,
            dueDate: DateTime(now.year, now.month, now.day),
            dueTime: const TimeOfDay(hour: 10, minute: 15),
            category: const TaskCategory(
              id: 'work',
              name: 'Работа',
              colorValue: 0xff000000,
            ),
          ),
        );
      });
      final bridge = _RecordingBridge();
      final store = LocalChatStore(prefs);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
          keeperStatusProvider.overrideWith(
            (ref) async => KeeperAvailability.ready,
          ),
          localChatModelProvider.overrideWith((ref) => KeeperLiteModel(bridge)),
          localChatStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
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
      Future<void> send(String text) async {
        await tester.enterText(
          find.byKey(const ValueKey('assistant-note')),
          text,
        );
        await tester.pumpRouteFrames();
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pumpRouteFrames();
      }

      await send('Купить молоко завтра в 18:00');
      expect(bridge.calls.length, 1);
      expect(find.byKey(const ValueKey('assistant-review')), findsOneWidget);
      final draft = store.load(store.active)!.turns.single.draft!;
      final oldId = draft.keeper!.id;
      await send('Какие задачи на сегодня?');
      expect(
        bridge.calls.length,
        1,
        reason: 'read query must bypass native model',
      );
      final query = store.load(store.active)!.turns.last;
      expect(query.readOnlyQuery, isTrue);
      expect(query.answer, contains('10:15 — Встреча в университете'));
      expect(query.draft, isNull);
      final threadAfterQuery = store.load(store.active)!;
      expect(
        threadAfterQuery.isCurrent(threadAfterQuery.turns.first),
        isTrue,
        reason: 'query is not a newer revision of the open card',
      );
      await send('Перенеси на 14:00');
      expect(bridge.calls.length, 2);
      expect(bridge.calls.last.$2, contains('Купить молоко'));
      final after = store.load(store.active)!.turns.last.draft!;
      expect(after.keeper!.id, oldId);
      expect(after.keeper!.timeKey, '14:00');
      expect((await tester.runAsync(repo.readAll))!.map((t) => t.id), [
        'scheduled',
      ]);
      // Stored read-only marker remains safe after restart/round-trip.
      expect(ChatTurn.fromJson(query.toJson()).readOnlyQuery, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/home_widget/data/home_widget_sync_service.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/entities/recurrence_rule.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('both native envelopes preserve the selected transparency', () {
    const service = HomeWidgetSyncService();
    final now = DateTime(2026, 12, 21, 12);
    for (final value in [0.0, 0.62, 1.0]) {
      final settings = UserSettings(widgetTransparency: value);
      final one = service.buildSnapshot(tasks: [], settings: settings, asOf: now);
      final rolling = service.buildRollingSnapshotFromCandidates(
        candidates: [], settings: settings, asOf: now,
      );
      expect(jsonDecode(one)['transparency'], value);
      expect(jsonDecode(rolling)['transparency'], value);
    }
  });

  test(
    'native bridge saves one dated envelope and only dedupes acknowledged writes',
    () async {
      const channel = MethodChannel('home_widget');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      bool? storeResponse = false;
      bool? refreshResponse = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'saveWidgetData'
            ? storeResponse
            : refreshResponse;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const service = HomeWidgetSyncService();
      final checkpoint = WidgetSyncCheckpoint();
      final when = DateTime(2026, 12, 21, 8);
      final task = _task(id: 'a/b', title: 'План: A | B', date: when);
      final snapshot = service.buildSnapshot(
        tasks: [task],
        settings: const UserSettings(compactWidget: true),
        asOf: when,
      );
      Future<void> publish(String value) =>
          checkpoint.publishIfChanged(value, service.publishSnapshot);

      await expectLater(publish(snapshot), throwsStateError);
      expect(calls.map((c) => c.method), ['saveWidgetData']);
      expect(
        calls.single.arguments['id'],
        WidgetStorageContract.widgetSnapshotKey,
      );
      final dto = jsonDecode(calls.single.arguments['data'] as String) as Map;
      expect(dto['day'], '2026-12-21');
      expect(dto['v'], 1);
      expect(dto['compact'], true);
      expect((dto['tasks'] as List).single['title'], task.title);

      storeResponse = true;
      refreshResponse = null;
      await expectLater(publish(snapshot), throwsStateError);
      refreshResponse = true;
      await publish(snapshot);
      await publish(snapshot);
      expect(calls.map((c) => c.method), [
        'saveWidgetData',
        'saveWidgetData',
        'updateWidget',
        'saveWidgetData',
        'updateWidget',
      ]);
      expect(
        calls.last.arguments['qualifiedAndroidName'],
        'com.volkoweb.qdone.QDoneWidgetProvider',
      );

      // A changed snapshot can be committed before its refresh fails; do not skip
      // the previous snapshot when the user changes their settings back.
      refreshResponse = false;
      final tomorrow = service.buildSnapshot(
        tasks: [task],
        settings: const UserSettings(),
        asOf: DateTime(2026, 12, 22),
      );
      expect((jsonDecode(tomorrow)['tasks'] as List), isEmpty);
      await expectLater(publish(tomorrow), throwsStateError);
      refreshResponse = true;
      final previousCalls = calls.length;
      await publish(snapshot);
      expect(calls.length, previousCalls + 2);
    },
  );

  test(
    'background widget taps: only current day mutates, old cards refresh',
    () async {
      final now = DateTime(2026, 12, 22, 0, 1);
      final changes = <String>[];
      final snapshots = <DateTime>[];
      Future<void> tap(String raw) => WidgetStorageContract.handleToggle(
        uri: Uri.parse(raw),
        toggle: (id) async => changes.add(id),
        refresh: (at) async => snapshots.add(at),
        clock: () => now,
      );
      await tap('qdone://toggle/a%2Fb?day=2026-12-21');
      await tap('qdone://toggle/legacy');
      expect(changes, isEmpty);
      expect(snapshots, [now, now]);
      await tap('qdone://toggle/a%2Fb?day=2026-12-22');
      await tap('qdone://home');
      expect(changes, ['a/b']);
      expect(snapshots, [now, now, now]);
    },
  );

  test('empty days publish distinct snapshots across midnight', () {
    const service = HomeWidgetSyncService();
    final before = DateTime(2026, 12, 21, 23, 59);
    final after = DateTime(2026, 12, 22, 0, 1);
    String encode(DateTime day) => service.buildSnapshot(
      tasks: [],
      settings: const UserSettings(),
      asOf: day,
    );
    expect(encode(before), isNot(encode(after)));
    expect(encode(after.toUtc()), encode(after));
  });

  test(
    'rolling widget stores the next two days without exposing stale tasks',
    () {
      final today = DateTime(2026, 12, 21, 23, 58);
      final tomorrow = DateTime(2026, 12, 22);
      final yesterday = DateTime(2026, 12, 20);
      final repeat = _task(id: 'minute', title: 'Minute timer', date: yesterday)
          .copyWith(
            recurrenceRule: const RecurrenceRule(
              isEnabled: true,
              type: RecurrenceType.custom,
              intervalUnit: RecurrenceIntervalUnit.minutes,
            ),
          );
      final payload =
          jsonDecode(
                const HomeWidgetSyncService()
                    .buildRollingSnapshotFromCandidates(
                      candidates: [
                        _task(id: 'today', title: 'Today', date: today),
                        _task(
                          id: 'tomorrow',
                          title: 'Tomorrow',
                          date: tomorrow,
                        ),
                        _task(
                          id: 'yesterday',
                          title: 'Yesterday',
                          date: yesterday,
                        ),
                        repeat,
                      ],
                      settings: const UserSettings(
                        themeMode: AppThemeMode.turquoise,
                      ),
                      asOf: today,
                    ),
              )
              as Map;
      final days = payload['days'] as Map;
      expect(days.keys, ['2026-12-21', '2026-12-22', '2026-12-23']);
      expect(days['2026-12-21'], payload['tasks']);
      expect(payload['theme'], 'turquoise');
      final tomorrowRows = days['2026-12-22'] as List;
      expect(tomorrowRows.map((row) => row['id']), ['minute', 'tomorrow']);
      expect(tomorrowRows.first['canToggle'], false);
      expect(tomorrowRows.last['canToggle'], true);
      expect(tomorrowRows.last['dueKey'], startsWith('2026-12-22T'));
      expect(days['2026-12-23'], hasLength(1));
    },
  );

  test('widget payload respects task limit and completed visibility', () {
    const service = HomeWidgetSyncService();
    final today = _today();
    final tasks = <Task>[
      _task(id: 'done', title: 'Done', status: TaskStatus.completed),
      _task(id: 'late', title: 'Late', date: today),
      _task(
        id: 'next',
        title: 'Next',
        date: today.add(const Duration(days: 1)),
      ),
    ];

    final payload = service.buildWidgetPayload(
      tasks: tasks,
      settings: const UserSettings(
        widgetTaskLimit: 1,
        widgetShowsCompleted: false,
      ),
    );

    expect(payload.tasks, hasLength(1));
    expect(payload.tasks.single.id, 'late');
    expect(payload.tasks.single.category, 'Личное');
  });

  test('widget payload sorts active tasks before completed tasks', () {
    const service = HomeWidgetSyncService();
    final today = _today();
    final tasks = <Task>[
      _task(
        id: 'done',
        title: 'Done',
        status: TaskStatus.completed,
        completedAt: today,
      ),
      _task(id: 'active', title: 'Active', date: today),
    ];

    final payload = service.buildWidgetPayload(
      tasks: tasks,
      settings: const UserSettings(
        widgetTaskLimit: 5,
        widgetShowsCompleted: true,
      ),
    );

    expect(payload.tasks.map((task) => task.id), <String>['active', 'done']);
  });

  test(
    'widget payload includes overdue tasks completed today when enabled',
    () {
      const service = HomeWidgetSyncService();
      final today = _today();
      final tasks = <Task>[
        _task(
          id: 'overdue-done-today',
          title: 'Overdue done today',
          date: today.subtract(const Duration(days: 6)),
          status: TaskStatus.completed,
          completedAt: today,
        ),
        _task(
          id: 'done-yesterday',
          title: 'Done yesterday',
          date: today.subtract(const Duration(days: 6)),
          status: TaskStatus.completed,
          completedAt: today.subtract(const Duration(days: 1)),
        ),
        _task(id: 'active', title: 'Active', date: today),
      ];

      final payload = service.buildWidgetPayload(
        tasks: tasks,
        settings: const UserSettings(
          widgetTaskLimit: 5,
          widgetShowsCompleted: true,
        ),
      );

      expect(payload.tasks.map((task) => task.id), <String>[
        'active',
        'overdue-done-today',
      ]);
    },
  );

  test('widget payload includes recurring completion marker for today', () {
    const service = HomeWidgetSyncService();
    final today = _today();
    final tasks = <Task>[
      _task(
        id: 'recurring',
        title: 'Recurring',
        date: today.add(const Duration(days: 1)),
        completedAt: today,
        recurrenceRule: RecurrenceRule(
          type: RecurrenceType.daily,
          interval: 1,
          isEnabled: true,
        ),
      ),
    ];

    final payload = service.buildWidgetPayload(
      tasks: tasks,
      settings: const UserSettings(
        widgetTaskLimit: 5,
        widgetShowsCompleted: true,
      ),
    );

    expect(payload.tasks, hasLength(1));
    expect(payload.tasks.single.id, 'recurring');
    expect(payload.tasks.single.isCompleted, isTrue);
    expect(payload.tasks.single.canToggle, isFalse);
  });
}

Task _task({
  required String id,
  required String title,
  DateTime? date,
  DateTime? completedAt,
  TaskStatus status = TaskStatus.active,
  RecurrenceRule recurrenceRule = const RecurrenceRule(),
}) {
  return Task(
    id: id,
    title: title,
    createdAt: DateTime(2026, 5, 10),
    dueDate: date ?? DateTime(2026, 5, 10),
    dueTime: const TimeOfDay(hour: 9, minute: 0),
    completedAt: completedAt,
    status: status,
    category: const TaskCategory(
      id: 'personal',
      name: 'Личное',
      colorValue: 0xFF8B5CF6,
    ),
    recurrenceRule: recurrenceRule,
  );
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

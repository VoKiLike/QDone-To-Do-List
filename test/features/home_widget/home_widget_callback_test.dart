import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/tasks/domain/entities/task.dart';
import 'package:qdone/features/tasks/domain/entities/task_category.dart';
import 'package:qdone/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'registered Android callback: stale tap refreshes, current taps complete and restore in SQLite',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'qdone-widget-callback-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const widget = MethodChannel('home_widget');
      const notifications = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      messenger.setMockMethodCallHandler(
        notifications,
        (call) async => call.method == 'initialize' ? true : null,
      );
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(notifications, null);
      });
      messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(widget, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(paths, null);
        messenger.setMockMethodCallHandler(widget, null);
      });

      final now = DateTime.now();
      final task = Task(
        id: 'keep-me',
        title: 'Проверить виджет',
        createdAt: now,
        dueDate: now,
        dueTime: const TimeOfDay(hour: 23, minute: 59),
        category: const TaskCategory(
          id: 'test',
          name: 'Проверка',
          colorValue: 0xff000000,
        ),
      );
      // The production repository will migrate this fixture into a disposable
      // SQLite DB just as on a first launch. Nothing touches a user's settings.
      SharedPreferences.setMockInitialValues({
        WidgetStorageContract.tasksKey: jsonEncode([task.toJson()]),
        WidgetStorageContract.settingsKey: jsonEncode({
          'notificationsEnabled': false,
          'widgetShowsCompleted': true,
        }),
      });
      final yesterday = DateTime(now.year, now.month, now.day - 1);
      await app.qdoneWidgetCallback(
        Uri(
          scheme: 'qdone',
          host: 'toggle',
          path: '/keep-me',
          queryParameters: {'day': WidgetStorageContract.localDay(yesterday)},
        ),
      );

      expect(calls.map((call) => call.method), [
        'saveWidgetData',
        'updateWidget',
        'updateWidget',
      ]);
      final snapshot =
          jsonDecode(calls.first.arguments['data'] as String) as Map;
      expect(snapshot['day'], WidgetStorageContract.localDay(now));
      final row = (snapshot['tasks'] as List).single as Map;
      expect(row['id'], 'keep-me');
      expect(row['isCompleted'], false);
      final today = Uri(
        scheme: 'qdone',
        host: 'toggle',
        path: '/keep-me',
        queryParameters: {'day': WidgetStorageContract.localDay(now)},
      );
      // A legacy button without expected occurrence/state is refresh-only.
      calls.clear();
      await app.qdoneWidgetCallback(today);
      expect(
        jsonDecode(
          calls.first.arguments['data'] as String,
        )['tasks'].single['isCompleted'],
        false,
      );
      // The launcher can dispatch a cached button after an edit or a second tap.
      final guarded = today.replace(
        queryParameters: {
          ...today.queryParameters,
          'due': WidgetStorageContract.dueKey(task.dueDateTime),
          'done': '0',
        },
      );
      Future<bool> tapAndCheck(Uri link) async {
        calls.clear();
        await app.qdoneWidgetCallback(link);
        final data = jsonDecode(calls.first.arguments['data'] as String);
        return (data['tasks'] as List).single['isCompleted'] as bool;
      }

      expect(
        await tapAndCheck(
          guarded.replace(
            queryParameters: {
              ...guarded.queryParameters,
              'due': '1999-01-01T10:00',
            },
          ),
        ),
        false,
      );
      expect(await tapAndCheck(guarded), true);
      expect(await tapAndCheck(guarded), true);
      final restore = guarded.replace(
        queryParameters: {...guarded.queryParameters, 'done': '1'},
      );
      expect(await tapAndCheck(restore), false);
      expect(await tapAndCheck(restore), false);
      expect(File('${folder.path}/qdone.sqlite').existsSync(), isTrue);
    },
  );
}

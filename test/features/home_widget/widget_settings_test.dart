import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:qdone/features/home_widget/data/home_widget_sync_service.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/features/home_widget/presentation/widget_settings.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingService extends HomeWidgetSyncService {
  final published = <String>[];
  int redrawn = 0;
  @override
  Future<void> redraw() async {
    redrawn++;
  }

  @override
  Future<String> buildRollingSnapshot({
    required TaskRepository taskRepository,
    required UserSettings settings,
    required DateTime asOf,
  }) async => buildRollingSnapshotFromCandidates(
    candidates: [],
    settings: settings,
    asOf: asOf,
  );

  @override
  Future<void> publishSnapshot(String snapshot) async =>
      published.add(snapshot);
}

class _NoTasks extends Fake implements TaskRepository {}

void main() {
  testWidgets(
    'transparency drag commits the setting and redraws once without waiting for tasks',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final recorder = _RecordingService();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          homeWidgetSyncServiceProvider.overrideWithValue(recorder),
          taskRepositoryProvider.overrideWithValue(_NoTasks()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WidgetSettings(settings: UserSettings()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      await tester.ensureVisible(slider);
      final rect = tester.getRect(slider);
      final gesture = await tester.startGesture(rect.center);
      await gesture.moveTo(Offset(rect.right - 30, rect.center.dy));
      await tester.pump();
      expect(recorder.published, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(recorder.redrawn, 1);
      expect(recorder.published, isEmpty);
      final settingsRepo = container.read(settingsRepositoryProvider);
      await settingsRepo.reloadExternal();
      expect((await settingsRepo.read()).widgetTransparency, greaterThan(0.8));

      final overdue = find.text('Показывать просроченные задачи');
      await tester.ensureVisible(overdue);
      await tester.tap(overdue);
      await tester.pumpAndSettle();
      expect(jsonDecode(recorder.published.single)['showOverdue'], isFalse);
      await settingsRepo.reloadExternal();
      expect((await settingsRepo.read()).widgetShowsOverdue, isFalse);
      expect((await settingsRepo.read()).widgetTransparency, greaterThan(0.8));
    },
  );

  testWidgets(
    'widget colour control changes the widget only and requests a redraw',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final service = _RecordingService();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          homeWidgetSyncServiceProvider.overrideWithValue(service),
          taskRepositoryProvider.overrideWithValue(_NoTasks()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WidgetSettings(settings: UserSettings()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final choice = find.widgetWithText(ChoiceChip, 'Индиго');
      await tester.ensureVisible(choice);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      final saved = await container.read(settingsRepositoryProvider).read();
      expect(saved.widgetColorStyle, WidgetColorStyle.indigo);
      expect(saved.themeMode.name, 'dark');
      expect(service.redrawn, 1);
      expect(service.published, isEmpty);
      final all = find.widgetWithText(ChoiceChip, 'До 100');
      await tester.ensureVisible(all);
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(
        (await container.read(settingsRepositoryProvider).read())
            .widgetTaskLimit,
        100,
      );
      expect(jsonDecode(service.published.single)['taskLimit'], 100);
    },
  );

  testWidgets('unsupported launcher has an honest installation fallback', (
    tester,
  ) async {
    const channel = MethodChannel('qdone/widget_host');
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return <String, Object>{
        'installed': 0,
        'canPin': false,
        'appLabel': 'QDone Preview',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WidgetSettings(settings: UserSettings()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, ['status']);
    expect(find.text('Добавить на экран'), findsNothing);
    final manual = find.text('Как добавить');
    await tester.ensureVisible(manual);
    await tester.tap(manual);
    await tester.pumpAndSettle();
    expect(find.text('Добавить виджет QDone Preview'), findsOneWidget);
    expect(find.textContaining('На некоторых Huawei'), findsOneWidget);
    expect(calls, ['status']);
  });

  testWidgets(
    'voice widget pin and microphone permission are explicit and use the shared settings',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const host = MethodChannel('qdone/widget_host');
      const voice = MethodChannel('qdone/voice_input');
      const actions = MethodChannel('qdone/voice_widget');
      final pins = <Object?>[];
      final permissionRequests = <String>[];
      var allowed = false;
      messenger.setMockMethodCallHandler(host, (call) async {
        if (call.method == 'requestPin') {
          pins.add(call.arguments);
          return true;
        }
        return {
          'installed': 1,
          'voiceInstalled': 0,
          'canPin': true,
          'canPinVoice': true,
          'appLabel': 'QDone',
        };
      });
      messenger.setMockMethodCallHandler(
        voice,
        (call) async => call.method == 'availability' ? true : allowed,
      );
      messenger.setMockMethodCallHandler(actions, (call) async {
        permissionRequests.add(call.method);
        allowed = true;
        return true;
      });
      addTearDown(() {
        for (final channel in [host, voice, actions]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final service = _RecordingService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            homeWidgetSyncServiceProvider.overrideWithValue(service),
            taskRepositoryProvider.overrideWithValue(_NoTasks()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WidgetSettings(settings: UserSettings()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(permissionRequests, isEmpty);
      expect(pins, isEmpty);
      expect(find.byType(Slider), findsOneWidget);
      final pin = find.byKey(const ValueKey('widget-voice-pin'));
      await tester.ensureVisible(pin);
      await tester.tap(pin);
      await tester.pumpAndSettle();
      expect(pins, [
        {'kind': 'voice'},
      ]);
      expect(service.published, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final permission = find.byKey(const ValueKey('widget-voice-permission'));
      await tester.ensureVisible(permission);
      await tester.tap(permission);
      await tester.pumpAndSettle();
      expect(permissionRequests, ['requestPermission']);
      expect(find.text('Микрофон: разрешён'), findsOneWidget);
      expect(permission, findsNothing);
    },
  );
}

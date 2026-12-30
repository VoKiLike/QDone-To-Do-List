import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/qdone_app.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/data/voice_widget_bridge.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/assistant/presentation/voice_widget_popup.dart';
import 'package:qdone/features/assistant/presentation/keeper_voice_spectrum.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;
import 'voice_independent_fixture.dart';
import 'voice_independent_route_test.dart' show snap;

/// Separate Flutter transport fixture, modeling a one-shot native pending text.
/// No device launcher / Android Activity rendering / microphone is claimed.
class _WidgetBridge implements VoiceWidgetBridge {
  _WidgetBridge({this.theme = 'indigo', this.transparency = .62});
  final String theme;
  final double transparency;
  final signals = StreamController<void>.broadcast(sync: true);
  final copied = <String>[], handed = <String>[];
  int dismissed = 0, consumed = 0, permissionRequests = 0;
  bool permission = true, allowOpen = true;
  String? pending;
  Completer<bool>? openGate;
  @override
  Future<VoiceWidgetAppearance> appearance() async =>
      VoiceWidgetAppearance(theme: theme, transparency: transparency);
  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return permission;
  }

  @override
  Future<bool> copy(String text) async {
    copied.add(text);
    return true;
  }

  @override
  Future<bool> openKeeper(String text) async {
    handed.add(text);
    return openGate != null ? await openGate!.future : allowOpen;
  }

  @override
  Future<void> dismiss() async {
    dismissed++;
  }

  @override
  Stream<void> get handoffs => signals.stream;
  @override
  Future<String?> consumeHandoff() async {
    final value = pending;
    if (value != null) {
      consumed++;
      pending = null;
    }
    return value;
  }

  void queue(String text) {
    pending = text;
    signals.add(null);
  }

  void duplicatePing() => signals.add(null);
}

const _utterance = 'Купить молоко завтра в 10:00';

class _Prediction extends KeeperBridge {
  final calls = <String>[];
  final gate = Completer<void>();
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    calls.add(text);
    await gate.future;
    return {
      'intent': 'CREATE',
      'decision': 'CREATE',
      'spans': [
        for (final (label, value) in [
          ('TITLE', 'Купить молоко'),
          ('DATE', 'завтра'),
          ('TIME', '10:00'),
        ])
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, paths) in [
      ('QDoneBrand', ['assets/fonts/Orbitron-VariableFont_wght.ttf']),
      (
        'QDoneText',
        ['assets/fonts/Onest-400.ttf', 'assets/fonts/Onest-600.ttf'],
      ),
      ('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']),
    ]) {
      final fontLoader = FontLoader(family);
      for (final path in paths) {
        fontLoader.addFont(rootBundle.load(path));
      }
      await fontLoader.load();
    }
  });
  for (final theme in ['indigo', 'light', 'turquoise', 'dark']) {
    testWidgets(
      'Real widget voice popup: $theme, live review, explicit copy and single handoff',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final bridge = _WidgetBridge(theme: theme, transparency: .62),
            voice = FixtureVoice(),
            capture = GlobalKey();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: capture,
              child: VoiceWidgetPopupApp(voiceInput: voice, bridge: bridge),
            ),
          );
          await frames(t, 12);
          final panelContext = t.element(noted('voice-popup-panel'));
          await t.runAsync(() async {
            await precacheImage(
              const AssetImage('assets/images/qbix_q.png'),
              panelContext,
            );
          });
          await frames(t);
          expect(voice.starts.length, 1);
          voice.recording();
          await frames(t);
          voice.transcript(
            committed: 'Купить молоко',
            partial: 'завтра в десять',
          );
          for (var i = 0; i < 6; i++) {
            voice.pcmTone(.82, 220, phase: 1.6, harmonics: true);
            await t.pump(const Duration(milliseconds: 80));
          }
          expect(find.byType(KeeperVoiceSpectrumPanel), findsOneWidget);
          expect(bridge.handed, isEmpty);
          expect(bridge.copied, isEmpty);
          await snap(t, capture, 'widget-v5-$theme-recording');
          await press(t, 'keeper-voice-copy');
          expect(bridge.copied, ['Купить молоко завтра в десять']);
          expect(bridge.handed, isEmpty);
          expect(voice.stops, isEmpty);
          await press(t, 'keeper-voice-finish');
          expect(voice.stops.length, 1);
          expect(bridge.handed, isEmpty);
          voice.transcript(committed: _utterance, done: true);
          await frames(t, 5);
          expect(noted('voice-popup-review-text'), findsOneWidget);
          expect(bridge.handed, isEmpty);
          expect(bridge.copied, ['Купить молоко завтра в десять']);
          await snap(t, capture, 'widget-v5-$theme-review');
          await press(t, 'voice-popup-copy');
          expect(bridge.copied, ['Купить молоко завтра в десять', _utterance]);
          expect(bridge.handed, isEmpty);
          if (theme == 'indigo') await snap(t, capture, 'widget-v5-copy');
          bridge.openGate = Completer<bool>();
          await press(t, 'voice-popup-keeper');
          expect(bridge.handed, [_utterance]);
          if (noted('voice-popup-keeper').evaluate().isNotEmpty) {
            await t.tap(noted('voice-popup-keeper'), warnIfMissed: false);
            await frames(t);
          }
          expect(bridge.handed, [
            _utterance,
          ], reason: 'double tap must not duplicate native request');
          bridge.openGate!.complete(true);
          await frames(t);
        } finally {
          if (bridge.openGate != null && !bridge.openGate!.isCompleted) {
            bridge.openGate!.complete(false);
          }
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          await bridge.signals.close();
          await voice.stream.close();
        }
      },
    );
  }
  testWidgets(
    'Widget popup cancellation with late native result never copies nor hands off',
    (t) async {
      final bridge = _WidgetBridge(), voice = FixtureVoice();
      await t.pumpWidget(
        VoiceWidgetPopupApp(voiceInput: voice, bridge: bridge),
      );
      await frames(t, 8);
      expect(voice.starts.length, 1);
      voice.recording();
      await frames(t);
      voice.transcript(partial: 'не отправлять');
      await press(t, 'keeper-voice-cancel');
      expect(voice.cancels, contains(voice.id));
      voice.transcript(committed: 'поздно', done: true);
      await frames(t);
      expect(bridge.handed, isEmpty);
      expect(bridge.copied, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      await bridge.signals.close();
      await voice.stream.close();
    },
  );
  testWidgets(
    'Actual assistant consumes explicit widget handoff once, preserves unsent composer, only review writes SQLite',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory()),
          repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      await t.runAsync(repo.initialize);
      final bridge = _WidgetBridge(),
          voice = FixtureVoice(),
          predictor = _Prediction();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
          voiceInputProvider.overrideWithValue(voice),
          voiceWidgetBridgeProvider.overrideWithValue(bridge),
          keeperInstallationProvider.overrideWith(
            (_) async =>
                const KeeperInstallation(KeeperAvailability.ready, '0.19'),
          ),
          keeperStatusProvider.overrideWith(
            (_) async => KeeperAvailability.ready,
          ),
          localChatModelProvider.overrideWith(
            (_) => KeeperLiteModel(predictor, version: '0.19'),
          ),
        ],
      );
      final router = createAppRouter(StartupPage.assistant),
          capture = GlobalKey();
      try {
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: RepaintBoundary(
              key: capture,
              child: QDoneApp(router: router),
            ),
          ),
        );
        await frames(t, 15);
        await t.enterText(
          noted('assistant-note'),
          'мой незавершенный черновик',
        );
        final selection = const TextSelection(baseOffset: 4, extentOffset: 16);
        composer(t).selection = selection;
        await frames(t);
        expect(await repo.readAll(), isEmpty);
        expect(predictor.calls, isEmpty);
        await press(t, 'assistant-mic');
        voice.recording();
        await frames(t);
        bridge.queue(_utterance);
        await frames(t, 5);
        expect(
          bridge.consumed,
          0,
          reason:
              'Do not consume external text while a separate dictation is active',
        );
        expect(predictor.calls, isEmpty);
        await press(t, 'keeper-voice-cancel');
        expect(voice.cancels, contains(voice.id));
        await frames(t, 8);
        expect(bridge.consumed, 1);
        expect(predictor.calls.length, 1);
        expect(predictor.calls.single, contains('Купить молоко'));
        bridge.duplicatePing();
        bridge.duplicatePing();
        await frames(t);
        expect(bridge.consumed, 1);
        expect(predictor.calls.length, 1);
        expect(await repo.readAll(), isEmpty);
        predictor.gate.complete();
        await frames(t, 15);
        expect(noted('assistant-review'), findsOneWidget);
        expect(await repo.readAll(), isEmpty);
        await snap(t, capture, 'widget-v5-keeper-card');
        await press(t, 'assistant-review');
        expect((await repo.readAll()).single.title, 'Купить молоко');
        await t.pump(const Duration(seconds: 6));
        await frames(t, 5);
        expect(find.byType(SnackBar), findsNothing);
        await press(t, 'assistant-widget-return-draft');
        expect(composer(t).text, 'мой незавершенный черновик');
        expect(composer(t).selection, selection);
        router.go('/menu');
        await frames(t);
        router.go('/assistant');
        await frames(t, 8);
        bridge.duplicatePing();
        await frames(t);
        expect(predictor.calls.length, 1);
        expect(bridge.consumed, 1);
        expect(
          voice.starts.length,
          1,
          reason: 'Returning to previous chat never starts another microphone',
        );
        expect((await repo.readAll()).length, 1);
      } finally {
        if (!predictor.gate.isCompleted) predictor.gate.complete();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        router.dispose();
        container.dispose();
        await bridge.signals.close();
        await voice.stream.close();
        await db.close();
      }
    },
  );

  testWidgets(
    'Cold widget route consumes one pending text without signal, restart cannot replay, auto voice never opens',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = QDoneDatabase(NativeDatabase.memory()),
          repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
      await t.runAsync(repo.initialize);
      final bridge = _WidgetBridge()..pending = _utterance,
          voice = FixtureVoice(),
          predictor = _Prediction();
      predictor.gate.complete();
      ProviderContainer makeContainer() => ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          taskRepositoryProvider.overrideWithValue(repo),
          notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
          voiceInputProvider.overrideWithValue(voice),
          voiceWidgetBridgeProvider.overrideWithValue(bridge),
          keeperInstallationProvider.overrideWith(
            (_) async =>
                const KeeperInstallation(KeeperAvailability.ready, '0.19'),
          ),
          keeperStatusProvider.overrideWith(
            (_) async => KeeperAvailability.ready,
          ),
          localChatModelProvider.overrideWith(
            (_) => KeeperLiteModel(predictor, version: '0.19'),
          ),
        ],
      );
      Future<void> cycle() async {
        final c = makeContainer();
        final router = createAppRouter(StartupPage.assistant);
        try {
          await t.pumpWidget(
            UncontrolledProviderScope(
              container: c,
              child: QDoneApp(router: router),
            ),
          );
          await frames(t, 20);
          expect(predictor.calls.length, 1);
          expect(bridge.consumed, 1);
          expect(await repo.readAll(), isEmpty);
          expect(voice.starts, isEmpty);
          expect(noted('assistant-review'), findsOneWidget);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          router.dispose();
          c.dispose();
        }
      }

      try {
        await cycle();
        await cycle();
      } finally {
        await bridge.signals.close();
        await voice.stream.close();
        await db.close();
      }
    },
  );
}

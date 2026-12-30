import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/app/app_router.dart';
import 'package:qdone/app/qdone_app.dart';
import 'package:qdone/features/assistant/data/keeper_lite.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';
import 'package:qdone/features/home_widget/data/widget_storage_contract.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/data/database/qdone_database.dart';
import 'package:qdone/features/tasks/data/datasources/task_local_data_source.dart';
import 'package:qdone/features/tasks/data/repositories/local_task_repository.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../tasks/subtask_storage_test.dart' show QuietScheduler;
import 'voice_independent_fixture.dart';

// Only the voice engine + KEEPER native inference are deterministic. Real app,
// route, themes, chat store, Dart KEEPER parser, card and task SQLite database.
// This is not a recording, an Android screenshot, or a WER/performance test.
class _KnownPrediction extends KeeperBridge {
  final entered = Completer<void>();
  final proceed = Completer<void>();
  @override
  Future<Map<Object?, Object?>> predict(String text, String context) async {
    if (!entered.isCompleted) entered.complete();
    await proceed.future;
    return {
      'intent': 'CREATE',
      'decision': 'CREATE',
      'spans': [
        for (final (label, value) in [
          ('TITLE', 'Подготовить план занятия'),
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

const _source = 'Подготовить план занятия завтра в 10:00';
Future<void> snap(WidgetTester t, GlobalKey k, String name) async {
  final dir = Platform.environment['QDONE_VOICE_SCREENSHOTS'];
  if (dir == null || dir.isEmpty) return;
  if (Platform.environment['QDONE_VOICE_MOTION_ONLY'] == '1' &&
      !name.startsWith('motion/') &&
      !name.startsWith('rotation/')) {
    return;
  }
  final only = Platform.environment['QDONE_VOICE_SCREENSHOT_ONLY'];
  if (only != null && !only.split(',').contains(name)) return;
  await t.pump();
  final b = k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await b.toImage(pixelRatio: 2);
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final file = File('$dir/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Future<ByteData> orbInk(WidgetTester t) async {
  final orb = t.renderObject<RenderRepaintBoundary>(
    noted('keeper-voice-paint-region'),
  );
  return (await t.runAsync(() async {
    final image = await orb.toImage(pixelRatio: .5);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    } finally {
      image.dispose();
    }
  }))!;
}

int changedPixels(ByteData a, ByteData b) {
  expect(a.lengthInBytes, b.lengthInBytes);
  var changes = 0;
  for (var i = 0; i < a.lengthInBytes; i += 4) {
    final delta =
        (a.getUint8(i) - b.getUint8(i)).abs() +
        (a.getUint8(i + 1) - b.getUint8(i + 1)).abs() +
        (a.getUint8(i + 2) - b.getUint8(i + 2)).abs() +
        (a.getUint8(i + 3) - b.getUint8(i + 3)).abs();
    if (delta > 12) changes++;
  }
  return changes;
}

/// Native audio telemetry arrives continuously, not as a one-off sample.
Future<void> sustainSpectrum(
  WidgetTester t,
  FixtureVoice voice,
  double phase, {
  int count = 5,
}) async {
  for (var i = 0; i < count; i++) {
    voice.pcmTone(
      .80,
      190 + 65 * math.sin(phase),
      phase: phase,
      harmonics: true,
    );
    await t.pump(const Duration(milliseconds: 80));
  }
}

Future<void> sustainPeak(
  WidgetTester t,
  FixtureVoice voice,
  double level,
  double center, {
  int count = 12,
}) async {
  for (var i = 0; i < count; i++) {
    voice.spectralPeak(level, center);
    await t.pump(const Duration(milliseconds: 80));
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
      final loader = FontLoader(family);
      for (final path in paths) {
        loader.addFont(rootBundle.load(path));
      }
      await loader.load();
    }
  });
  for (final (palette, scale, full, viewport) in [
    (AppThemeMode.indigo, 1.0, true, const Size(390, 844)),
    (AppThemeMode.light, 1.0, false, const Size(390, 844)),
    (AppThemeMode.turquoise, 1.0, false, const Size(390, 844)),
    (AppThemeMode.dark, 1.5, false, const Size(390, 844)),
    (AppThemeMode.dark, 1.5, false, const Size(320, 640)),
  ]) {
    testWidgets(
      'Real QDone shell · ${palette.name} · text $scale · ${viewport.width.round()}×${viewport.height.round()} · local voice preview',
      (t) async {
        t.view.physicalSize = viewport;
        if (viewport.width < 350) {
          t.view.padding = const FakeViewPadding(top: 24, bottom: 22);
          t.view.viewPadding = const FakeViewPadding(top: 24, bottom: 22);
          addTearDown(t.view.resetPadding);
          addTearDown(t.view.resetViewPadding);
        }
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        SharedPreferences.setMockInitialValues({
          WidgetStorageContract.settingsKey: jsonEncode(
            UserSettings(
              themeMode: palette,
              dockStyle: DockStyle.frost,
            ).toJson(),
          ),
        });
        final prefs = await SharedPreferences.getInstance();
        final db = QDoneDatabase(NativeDatabase.memory());
        final repo = LocalTaskRepository(db, TaskLocalDataSource(prefs));
        await t.runAsync(repo.initialize);
        final asr = FixtureVoice(), predictor = _KnownPrediction();
        final copied = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            taskRepositoryProvider.overrideWithValue(repo),
            notificationSchedulerProvider.overrideWithValue(QuietScheduler()),
            voiceInputProvider.overrideWithValue(asr),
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
            key = GlobalKey();
        try {
          await t.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: RepaintBoundary(
                key: key,
                child: QDoneApp(router: router),
              ),
            ),
          );
          await frames(t, 15);
          expect(router.state.uri.path, '/assistant');
          expect(asr.starts, isEmpty);
          expect(noted('assistant-mic'), findsOneWidget);
          if (full) await snap(t, key, '01-chat-before');
          await press(t, 'assistant-mic');
          asr.recording();
          await frames(t);
          asr.transcript(partial: 'Подготовить');
          await sustainSpectrum(t, asr, .3);
          if (full) await snap(t, key, '02-first-words');
          Rect rect(String key) => t.getRect(noted(key));
          final status = rect('keeper-voice-status');
          final header = t.getRect(
            find.byKey(const ValueKey('assistant-model-settings')),
          );
          final dock = rect('frost-feathered-glass');
          final firstActions = rect('keeper-voice-finish');
          final firstText = rect('keeper-voice-transcript-box');
          final firstOrb = rect('keeper-voice-paint-region');
          // Measure real shell geometry: title retains separation from status,
          // action targets are reachable and never enter the lower glass layer.
          expect(status.top, greaterThanOrEqualTo(header.bottom - 1));
          expect(firstActions.bottom, lessThanOrEqualTo(dock.top + 1));
          expect(firstActions.height, greaterThanOrEqualTo(48));
          expect(firstOrb.top, greaterThanOrEqualTo(status.bottom));
          expect(firstOrb.bottom, lessThanOrEqualTo(firstText.top + 1));
          if (viewport.height >= 844 && scale == 1) {
            expect(firstOrb.width, greaterThanOrEqualTo(220));
            expect(
              (firstOrb.center.dx - viewport.width / 2).abs(),
              lessThan(8),
            );
          }

          asr.transcript(
            committed: 'Подготовить план занятия',
            partial: 'завтра в десять',
          );
          await sustainSpectrum(t, asr, 1.6);
          final live = t
              .widget<Text>(noted('keeper-voice-transcript'))
              .textSpan!
              .toPlainText();
          expect(live, 'Подготовить план занятия завтра в десять');
          expect(noted('assistant-review'), findsNothing);
          expect(predictor.entered.isCompleted, isFalse);
          expect(container.read(localChatStoreProvider).summaries, isEmpty);
          expect(await repo.readAll(), isEmpty);
          await snap(
            t,
            key,
            full
                ? '03-recording-indigo'
                : '07-recording-${palette.name}-${scale}x${viewport.width < 350 ? '-narrow' : ''}',
          );
          // Copy is a genuine system clipboard request, never a submission.
          expect(noted('keeper-voice-copy'), findsOneWidget);
          final copyTarget = t.getRect(noted('keeper-voice-copy'));
          expect(copyTarget.bottom, lessThanOrEqualTo(dock.top + 1));
          expect(copyTarget.width, greaterThanOrEqualTo(44));
          expect(copyTarget.height, greaterThanOrEqualTo(44));
          expect(copied, isEmpty);
          await press(t, 'keeper-voice-copy');
          expect(copied, ['Подготовить план занятия завтра в десять']);
          expect(asr.stops, isEmpty);
          expect(asr.cancels, isEmpty);
          expect(predictor.entered.isCompleted, isFalse);
          expect(await repo.readAll(), isEmpty);
          if (full) {
            await sustainSpectrum(t, asr, 1.6, count: 3);
            await snap(t, key, '16-copied-transcript');
          }
          // Transcript grows upward and can scroll, never pushes visible actions under glass.
          final long =
              'Подготовить подробный план занятия, собрать материалы, проверить сценарии и расписать задания ученикам. Потом сверить встречи, отправить список задач и согласовать время на следующую неделю.';
          asr.transcript(
            committed: long,
            partial: 'Приоритет высокий, категория работа.',
          );
          await sustainSpectrum(t, asr, .9);
          final longText = rect('keeper-voice-transcript-box');
          final longActions = rect('keeper-voice-finish');
          expect(
            (longActions.bottom - firstActions.bottom).abs(),
            lessThanOrEqualTo(1),
          );
          expect(longText.top, lessThan(firstText.top));
          expect(longText.height, greaterThan(firstText.height));
          expect(longText.bottom, lessThanOrEqualTo(longActions.top + 2));
          expect(
            rect('keeper-voice-paint-region').bottom,
            lessThanOrEqualTo(longText.top + 1),
          );
          final longScroll = find.descendant(
            of: noted('keeper-voice-transcript-box'),
            matching: find.byType(Scrollable),
          );
          expect(longScroll, findsOneWidget);
          final scroll = t.state<ScrollableState>(longScroll).position;
          expect(scroll.maxScrollExtent, greaterThan(0));
          scroll.jumpTo(scroll.maxScrollExtent);
          await frames(t, 2);
          expect(scroll.pixels, scroll.maxScrollExtent);
          scroll.jumpTo(0);
          await frames(t, 2);
          expect(await repo.readAll(), isEmpty);
          expect(t.takeException(), isNull);
          if (full || viewport.width < 350) {
            await snap(
              t,
              key,
              full ? '11-overflow-transcript' : '10-narrow-long-transcript',
            );
          }
          if (full) {
            asr.transcript(
              committed:
                  'Подготовить план занятия и собрать материалы для практики',
              partial: 'завтра в десять, приоритет высокий',
            );
            await frames(t, 5);
            expect(
              rect('keeper-voice-transcript-box').height,
              greaterThan(firstText.height),
            );
            await sustainSpectrum(t, asr, .9, count: 5);
            await snap(t, key, '09-long-transcript');
          }
          // Return to the shorter utterance for the original manual-send flow.
          asr.transcript(
            committed: 'Подготовить план занятия',
            partial: 'завтра в десять',
          );
          await sustainSpectrum(t, asr, 1.6);
          if (full && Platform.environment['QDONE_VOICE_PCM_ONLY'] == '1') {
            for (final (label, amplitude, hz, harmonic) in [
              ('low', .8, 160.0, false),
              ('high', .8, 420.0, false),
              ('harmonic', .88, 215.0, true),
              ('silence', 0.0, 0.0, false),
            ]) {
              for (var i = 0; i < 13; i++) {
                asr.pcmTone(amplitude, hz, phase: .63, harmonics: harmonic);
                await t.pump(const Duration(milliseconds: 42));
              }
              await snap(t, key, 'pcm-$label');
            }
            await press(t, 'keeper-voice-cancel');
            expect(await repo.readAll(), isEmpty);
            expect(predictor.entered.isCompleted, isFalse);
            return;
          }
          if (full && Platform.environment['QDONE_VOICE_MOTION_ONLY'] != '1') {
            // Probe the actual painter (not a synthetic chart), varying one
            // peak at constant amplitude and then dropping to true silence.
            await sustainPeak(t, asr, 0, 4);
            final silence = await orbInk(t);
            await snap(t, key, '12-silence');
            await sustainPeak(t, asr, .14, 4);
            final low = await orbInk(t);
            await snap(t, key, '13-soft-voice');
            await sustainPeak(t, asr, .84, 4);
            final left = await orbInk(t);
            await snap(t, key, '14-local-peak-a');
            await sustainPeak(t, asr, .84, 19);
            final right = await orbInk(t);
            await snap(t, key, '15-local-peak-b');
            expect(changedPixels(silence, low), greaterThan(30));
            expect(changedPixels(low, left), greaterThan(30));
            expect(changedPixels(left, right), greaterThan(30));
            // Fixed audio input must still visibly rotate, silence eventually rests.
            await sustainPeak(t, asr, .84, 19, count: 15);
            final rotated = await orbInk(t);
            expect(changedPixels(right, rotated), greaterThan(30));
            await sustainPeak(t, asr, 0, 0, count: 18);
            final rested = await orbInk(t);
            await frames(t, 8);
            final restedLater = await orbInk(t);
            expect(changedPixels(rested, restedLater), lessThan(8));
            expect(
              changedPixels(silence, rested),
              lessThan(changedPixels(silence, left)),
            );
            expect(await repo.readAll(), isEmpty);
            expect(predictor.entered.isCompleted, isFalse);
          }
          if (!full) {
            final id = asr.id;
            router.go('/menu');
            await frames(t, 8);
            expect(
              asr.cancels,
              contains(id),
              reason: 'Background indexedStack chat must release microphone',
            );
            asr.transcript(
              committed: 'поздний чужой результат',
              done: true,
              session: id,
            );
            router.go('/assistant');
            await frames(t, 8);
            expect(composer(t).text, isEmpty);
            expect(asr.starts.length, 1);
            return;
          }
          if (Platform.environment['QDONE_VOICE_ROTATION'] == '1') {
            // Five actual whole-page samples over sustained voice. A shorter
            // 4-sec video separately illustrates speech bursts and pauses.
            for (var i = 0; i < 200; i++) {
              asr.spectralPeak(.88, 6, harmonic: 16, phase: .7);
              await t.pump(const Duration(milliseconds: 80));
              if (i % 50 == 0 || i == 199) {
                await snap(
                  t,
                  key,
                  'rotation/frame-${i.toString().padLeft(3, '0')}',
                );
              }
            }
            await press(t, 'keeper-voice-cancel');
            expect(await repo.readAll(), isEmpty);
            return;
          }
          if (Platform.environment['QDONE_VOICE_MOTION_FRAMES'] == '1') {
            final start =
                int.tryParse(
                  Platform.environment['QDONE_VOICE_MOTION_START'] ?? '0',
                ) ??
                0;
            final end =
                int.tryParse(
                  Platform.environment['QDONE_VOICE_MOTION_END'] ?? '96',
                ) ??
                96;
            for (var i = 0; i < end; i++) {
              final syllable =
                  (.1 + .85 * math.pow(math.sin(i * .22).abs(), .8)).toDouble();
              final pause =
                  i >= 18 && i < 26 || i >= 45 && i < 53 || i >= 80 && i < 86;
              asr.pcmTone(
                pause ? 0.0 : syllable,
                170 + 95 * math.sin(i * .12) + (i >= 54 ? 110 : 0),
                phase: 1.6 + i * .27,
                harmonics: i >= 27,
              );
              await t.pump(const Duration(milliseconds: 42));
              if (i >= start) {
                await snap(
                  t,
                  key,
                  'motion/frame-${i.toString().padLeft(3, '0')}',
                );
              }
            }
            if (Platform.environment['QDONE_VOICE_MOTION_ONLY'] == '1') {
              await press(t, 'keeper-voice-cancel');
              expect(composer(t).text, isEmpty);
              expect(await repo.readAll(), isEmpty);
              return;
            }
          }
          await press(t, 'keeper-voice-finish');
          expect(asr.stops, [asr.id]);
          asr.transcript(committed: _source, done: true);
          await frames(t, 5);
          expect(composer(t).text, _source);
          expect(predictor.entered.isCompleted, isFalse);
          expect(await repo.readAll(), isEmpty);
          await snap(t, key, '04-editable-draft');
          await press(t, 'assistant-send');
          await frames(t, 6);
          expect(predictor.entered.isCompleted, isTrue);
          await snap(t, key, '05-sent-message');
          predictor.proceed.complete();
          await frames(t, 15);
          expect(noted('assistant-review'), findsOneWidget);
          expect(await repo.readAll(), isEmpty);
          expect(container.read(localChatStoreProvider).summaries.length, 1);
          await snap(t, key, '06-task-card');
          // Only the explicit production card action may create a task. This is
          // a disposable in-memory SQLite fixture, never a user's database.
          await press(t, 'assistant-review');
          final saved = (await repo.readAll()).single;
          expect(saved.title, 'Подготовить план занятия');
          expect(saved.dueTime, const TimeOfDay(hour: 10, minute: 0));
          expect(noted('assistant-review'), findsNothing);
          router.go('/menu/keeper-settings');
          await frames(t, 8);
          final setting = noted('assistant-auto-start-voice');
          // Lazily built menu content may be below the fold on a small phone.
          if (setting.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              setting,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await Scrollable.ensureVisible(t.element(setting), alignment: .42);
          await frames(t, 4);
          expect(t.widget<SwitchListTile>(setting).value, isFalse);
          await t.pump(const Duration(seconds: 6));
          await frames(t, 5);
          expect(find.byType(SnackBar), findsNothing);
          await snap(t, key, '08-opt-in-settings');
          await t.tap(setting);
          await frames(t);
          expect(t.widget<SwitchListTile>(setting).value, isTrue);
          expect(
            asr.starts.length,
            1,
            reason:
                'Enabling the setting is not permission to start recording now',
          );
          expect(t.takeException(), isNull);
        } finally {
          if (!predictor.proceed.isCompleted) predictor.proceed.complete();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          router.dispose();
          container.dispose();
          await asr.stream.close();
          await db.close();
        }
      },
    );
  }
}

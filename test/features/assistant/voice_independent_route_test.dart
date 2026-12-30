import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
  final only = Platform.environment['QDONE_VOICE_SCREENSHOT_ONLY'];
  if (only != null && only != name) return;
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
  for (final (palette, scale, full) in [
    (AppThemeMode.indigo, 1.0, true),
    (AppThemeMode.light, 1.0, false),
    (AppThemeMode.turquoise, 1.0, false),
    (AppThemeMode.dark, 1.5, false),
  ]) {
    testWidgets(
      'Real QDone shell · ${palette.name} · text $scale · local voice preview',
      (t) async {
        t.view.physicalSize = const Size(390, 844);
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
          asr.spectrum(.3);
          await frames(t);
          if (full) await snap(t, key, '02-first-words');
          asr.transcript(
            committed: 'Подготовить план занятия',
            partial: 'завтра в десять',
          );
          asr.spectrum(1.6);
          await frames(t, 4);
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
                : '07-recording-${palette.name}-${scale}x',
          );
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
          if (Platform.environment['QDONE_VOICE_MOTION_FRAMES'] == '1') {
            for (var i = 0; i < 32; i++) {
              asr.spectrum(1.6 + i * .24);
              await t.pump(const Duration(milliseconds: 62));
              await snap(
                t,
                key,
                'motion/frame-${i.toString().padLeft(3, '0')}',
              );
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

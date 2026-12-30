import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/presentation/keeper_voice_spectrum.dart';

final spoken = KeeperVoiceSpectrumFrame(
  level: 0.18,
  bands: List<double>.generate(
    24,
    (i) =>
        0.035 + 0.31 * math.pow(math.sin(i * 0.41 + 0.3).abs(), 2).toDouble(),
    growable: false,
  ),
  waveform: List<double>.generate(
    48,
    (i) => 0.44 * math.sin(i * 1.94) * math.cos(i * 0.31 + 0.6).abs(),
    growable: false,
  ),
);

Widget _fixture({
  required ThemeData theme,
  required ValueNotifier<KeeperVoiceSpectrumFrame> frames,
  required KeeperVoicePanelPhase phase,
  String transcript = 'Завтра в 10 часов встретиться с командой,',
  String partial = 'подготовить материалы…',
  VoidCallback? finish,
  VoidCallback? cancel,
  bool reduceMotion = false,
  bool active = true,
  double textScale = 1,
  double width = 360,
}) => MaterialApp(
  theme: theme,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: reduceMotion,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: RepaintBoundary(
            key: const ValueKey('voice-spectrum-golden'),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppColors.backgroundGradientFor(context),
              ),
              child: SizedBox(
                width: width,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: TickerMode(
                    enabled: active,
                    child: KeeperVoiceSpectrumPanel(
                      spectrum: frames,
                      transcript: transcript,
                      partial: partial,
                      phase: phase,
                      elapsed: const Duration(seconds: 8),
                      onFinish: finish ?? () {},
                      onCancel: cancel ?? () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<ByteData> _pixels(WidgetTester tester) async {
  final b = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('keeper-voice-paint-region')),
  );
  final image = await b.toImage();
  final bytes = await image.toByteData();
  image.dispose();
  return bytes!;
}

void main() {
  test('uniform bands yield a round corona, and silence stays still', () {
    final shape = KeeperVoiceRayShape();
    for (final level in [0.0, 0.02, 0.11, 0.22]) {
      shape.update(level, List.filled(24, 0.16));
      expect(shape.lengths.length, KeeperVoiceRayShape.rayCount);
      expect(
        shape.lengths.reduce(math.max) - shape.lengths.reduce(math.min),
        lessThan(1e-8),
      );
      expect(
        shape.intensities.reduce(math.max) - shape.intensities.reduce(math.min),
        lessThan(1e-8),
      );
    }
    shape.update(0.003, List.generate(24, (i) => i / 24));
    expect(shape.activity, 0);
    expect(shape.lengths.every((x) => (x - 0.047).abs() < 1e-8), isTrue);
    expect(shape.intensities.every((x) => x == 0), isTrue);
  });

  test('quiet speech is visible and strong speech expands the corona', () {
    final shape = KeeperVoiceRayShape();
    final bands = List.filled(24, 0.023);
    shape.update(0.02, bands);
    final whisper = shape.lengths.first;
    expect(whisper, greaterThan(0.09));
    expect(shape.intensities.first, greaterThan(0.10));
    shape.update(0.12, bands);
    final ordinary = shape.lengths.first;
    expect(ordinary, greaterThan(whisper + 0.08));
    shape.update(0.22, bands);
    expect(shape.lengths.first, greaterThan(ordinary + 0.05));
    expect(shape.lengths.every((x) => x <= 0.47), isTrue);
  });

  test(
    'spectral peaks move to actual frequency sectors, not five fixed lobes',
    () {
      final shape = KeeperVoiceRayShape();
      List<double> at(int band) => List<double>.generate(
        24,
        (i) => 0.007 + 0.34 * math.exp(-math.pow((i - band) / 1.5, 2)),
      );
      int maxIndex() => shape.lengths.indexOf(shape.lengths.reduce(math.max));
      shape.update(0.18, at(3));
      final low = List<double>.of(shape.lengths);
      final lowPeak = maxIndex();
      expect(low.reduce(math.max) - low.reduce(math.min), greaterThan(0.10));
      shape.update(0.18, at(19));
      final highPeak = maxIndex();
      final distance = (lowPeak - highPeak).abs();
      expect(
        math.min(distance, KeeperVoiceRayShape.rayCount - distance),
        greaterThan(12),
      );
      expect(shape.lengths[highPeak], greaterThan(low[highPeak] + 0.07));
      expect(low[lowPeak], greaterThan(shape.lengths[lowPeak] + 0.07));
      expect(shape.lengths.every((x) => x.isFinite && x <= 0.47), isTrue);
    },
  );

  test('multiple spectral clusters open independent soft petals', () {
    final shape = KeeperVoiceRayShape();
    List<double> at({required double low, required double high}) =>
        List<double>.generate(
          24,
          (i) =>
              0.007 +
              low * math.exp(-math.pow((i - 3) / 1.5, 2)) +
              high * math.exp(-math.pow((i - 19) / 1.5, 2)),
        );
    shape.update(0.18, at(low: 0.34, high: 0));
    final lower = List<double>.of(shape.lengths);
    final lowPetal = lower.indexOf(lower.reduce(math.max));
    shape.update(0.18, at(low: 0, high: 0.34));
    final upper = List<double>.of(shape.lengths);
    final highPetal = upper.indexOf(upper.reduce(math.max));

    final combinedInput = at(low: 0.34, high: 0.34);
    shape.update(0.18, combinedInput);
    final combined = List<double>.of(shape.lengths);
    expect(combined[lowPetal], greaterThan(upper[lowPetal] + 0.05));
    expect(combined[highPetal], greaterThan(lower[highPetal] + 0.05));
    for (var i = 0; i < combined.length; i++) {
      final next = (i + 1) % combined.length;
      // Smooth shoulders and the seam at 360 degrees, even with separate
      // strong frequency groups lively enough to open several petals.
      expect((combined[i] - combined[next]).abs(), lessThan(0.06));
    }
    shape.update(0.18, combinedInput);
    expect(shape.lengths, orderedEquals(combined));
  });

  testWidgets('only recording enables finish, and cancel remains available', (
    tester,
  ) async {
    final frames = ValueNotifier(spoken);
    addTearDown(frames.dispose);
    var finishes = 0;
    var cancels = 0;
    for (final phase in KeeperVoicePanelPhase.values) {
      await tester.pumpWidget(
        _fixture(
          theme: AppTheme.indigo(),
          frames: frames,
          phase: phase,
          finish: () => finishes++,
          cancel: () => cancels++,
        ),
      );
      await tester.pumpAndSettle();
      final finish = find.byKey(const ValueKey('keeper-voice-finish'));
      final cancel = find.byKey(const ValueKey('keeper-voice-cancel'));
      expect(
        tester.widget<TextButton>(finish).onPressed != null,
        phase == KeeperVoicePanelPhase.recording,
      );
      expect(tester.widget<TextButton>(cancel).onPressed, isNotNull);
      await tester.tap(finish);
      await tester.tap(cancel);
    }
    expect(finishes, 1);
    expect(cancels, 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'changes in real telemetry repaint without rebuilding the panel',
    (tester) async {
      final frames = ValueNotifier(const KeeperVoiceSpectrumFrame());
      addTearDown(frames.dispose);
      await tester.pumpWidget(
        _fixture(
          theme: AppTheme.dark(),
          frames: frames,
          phase: KeeperVoicePanelPhase.recording,
        ),
      );
      await tester.pumpAndSettle();
      final painter = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byKey(const ValueKey('keeper-voice-paint-region')),
          matching: find.byType(CustomPaint),
        ),
      );
      final quiet = await tester.runAsync(() => _pixels(tester));
      frames.value = spoken;
      await tester.pumpAndSettle();
      final active = await tester.runAsync(() => _pixels(tester));
      expect(quiet!.buffer.asUint8List(), isNot(active!.buffer.asUint8List()));
      expect(
        tester.widget<CustomPaint>(
          find.descendant(
            of: find.byKey(const ValueKey('keeper-voice-paint-region')),
            matching: find.byType(CustomPaint),
          ),
        ),
        same(painter),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('covered, muted and finishing views do not keep ticker alive', (
    tester,
  ) async {
    final frames = ValueNotifier(const KeeperVoiceSpectrumFrame());
    addTearDown(frames.dispose);
    for (final config in [
      (false, false, KeeperVoicePanelPhase.recording),
      (true, true, KeeperVoicePanelPhase.recording),
      (false, false, KeeperVoicePanelPhase.finalizing),
    ]) {
      await tester.pumpWidget(
        _fixture(
          theme: AppTheme.turquoise(),
          frames: frames,
          phase: config.$3,
          reduceMotion: config.$1,
          active: config.$2,
        ),
      );
      await tester.pumpAndSettle();
      frames.value = spoken;
      await tester.pump();
      expect(
        tester.binding.transientCallbackCount,
        0,
        reason: config.toString(),
      );
      frames.value = const KeeperVoiceSpectrumFrame();
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tolerates unusual telemetry, a long transcript and large font', (
    tester,
  ) async {
    final frames = ValueNotifier(
      const KeeperVoiceSpectrumFrame(
        level: double.nan,
        bands: [-0.5, 9.0, double.infinity],
        waveform: [double.nan, -2.0, 0.4],
      ),
    );
    addTearDown(frames.dispose);
    await tester.pumpWidget(
      _fixture(
        theme: AppTheme.light(),
        frames: frames,
        phase: KeeperVoicePanelPhase.recording,
        transcript: List.filled(15, 'Записанный текст.').join(' '),
        partial: 'Следующее слово.',
        width: 260,
        textScale: 2,
        reduceMotion: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(
      find.byKey(const ValueKey('keeper-voice-transcript')),
    );
    expect(text.textSpan!.toPlainText(), contains('Следующее слово.'));
    expect(find.text('Готово').hitTestable(), findsOneWidget);
    expect(find.text('Отмена').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('large orb and anchored footer with expanding transcript', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 680);
    addTearDown(tester.view.reset);
    final frames = ValueNotifier(spoken);
    addTearDown(frames.dispose);
    Widget view(String text, {double width = 366, double textScale = 1}) =>
        _fixture(
          theme: AppTheme.indigo(),
          frames: frames,
          phase: KeeperVoicePanelPhase.recording,
          transcript: text,
          partial: '',
          width: width,
          textScale: textScale,
        );
    final box = find.byKey(const ValueKey('keeper-voice-transcript-box'));
    final orb = find.byKey(const ValueKey('keeper-voice-paint-region'));
    final status = find.byKey(const ValueKey('keeper-voice-status'));
    final controls = find.byKey(const ValueKey('keeper-voice-controls'));
    await tester.pumpWidget(view('Проверить задачи.'));
    await tester.pumpAndSettle();
    final initialOrb = tester.getRect(orb);
    final initialTranscript = tester.getRect(box);
    final initialStatus = tester.getRect(status);
    final initialControls = tester.getRect(controls);
    expect(initialOrb.width, greaterThan(265));
    expect(initialControls.bottom, greaterThan(640));
    expect(initialStatus.top, lessThan(40));

    await tester.pumpWidget(
      view(List.filled(20, 'Проверить задачи.').join(' ')),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(status).top, initialStatus.top);
    expect(tester.getRect(controls).bottom, initialControls.bottom);
    expect(tester.getRect(box).height, greaterThan(initialTranscript.height));
    expect(tester.getRect(box).top, lessThan(initialTranscript.top));
    expect(
      tester.getRect(orb).bottom,
      lessThanOrEqualTo(tester.getRect(box).top),
    );
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(320, 520);
    await tester.pumpWidget(
      view(
        List.filled(40, 'Сообщение для проверки большой диктовки.').join(' '),
        width: 320,
        textScale: 1.5,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(orb).bottom,
      lessThanOrEqualTo(tester.getRect(box).top),
    );
    expect(tester.getRect(controls).bottom, lessThan(520));
    expect(find.text('Готово').hitTestable(), findsOneWidget);
    expect(find.text('Отмена').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('component renders', () {
    setUpAll(() async {
      final text = FontLoader('QDoneText')
        ..addFont(rootBundle.load('assets/fonts/Onest-400.ttf'))
        ..addFont(rootBundle.load('assets/fonts/Onest-600.ttf'));
      final brand = FontLoader('QDoneBrand')
        ..addFont(
          rootBundle.load('assets/fonts/Orbitron-VariableFont_wght.ttf'),
        );
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await text.load();
      await brand.load();
      await icons.load();
    });

    final states = [
      ('light-recording', AppTheme.light(), KeeperVoicePanelPhase.recording),
      ('indigo-recording', AppTheme.indigo(), KeeperVoicePanelPhase.recording),
      ('graphite-recording', AppTheme.dark(), KeeperVoicePanelPhase.recording),
      (
        'turquoise-recording',
        AppTheme.turquoise(),
        KeeperVoicePanelPhase.recording,
      ),
      ('graphite-starting', AppTheme.dark(), KeeperVoicePanelPhase.starting),
      (
        'indigo-finalizing',
        AppTheme.indigo(),
        KeeperVoicePanelPhase.finalizing,
      ),
    ];
    for (final state in states) {
      testWidgets(state.$1, (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 680);
        addTearDown(tester.view.reset);
        final frames = ValueNotifier(spoken);
        addTearDown(frames.dispose);
        await tester.pumpWidget(
          _fixture(
            theme: state.$2,
            frames: frames,
            phase: state.$3,
            transcript: state.$3 == KeeperVoicePanelPhase.starting
                ? ''
                : 'Завтра в 10 часов встретиться с командой,',
            partial: state.$3 == KeeperVoicePanelPhase.recording
                ? 'подготовить материалы…'
                : '',
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byKey(const ValueKey('voice-spectrum-golden')),
          matchesGoldenFile('goldens/keeper-voice-${state.$1}.png'),
        );
        await tester.pumpWidget(const SizedBox());
        // Raster/font-engine comparisons are pinned to this Linux runner;
        // behavioral tests above run on every supported desktop host.
      }, skip: !Platform.isLinux);
    }
  });
}

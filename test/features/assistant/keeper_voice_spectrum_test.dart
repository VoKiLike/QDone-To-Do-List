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

// Synthetic 40 ms, 16 kHz, int16-quantized PCM; mirror VoiceMeter's
// RMS, signed bin peaks and Hann-windowed Goertzel magnitudes. This is a
// display regression fixture, not a physical microphone recording.
KeeperVoiceSpectrumFrame _pcmFrame(double amplitude, {double phase = 0}) {
  const size = 640;
  const n = 256;
  final pcm = List<double>.generate(size, (i) {
    final t = 2 * math.pi * 215 * i / 16000 + phase;
    final value =
        amplitude *
        (0.65 * math.sin(t) +
            0.25 * math.sin(2 * t + 0.5) +
            0.10 * math.sin(3.1 * t + 1.2));
    return (value * 32768).round().clamp(-32768, 32767) / 32768;
  });
  final level = math.sqrt(pcm.fold<double>(0, (a, v) => a + v * v) / size);
  final waveform = List<double>.generate(48, (j) {
    final start = j * size ~/ 48;
    final end = math.max((j + 1) * size ~/ 48, start + 1);
    var peak = 0.0;
    for (var i = start; i < end; i++) {
      if (pcm[i].abs() > peak.abs()) peak = pcm[i];
    }
    return peak;
  });
  final bands = List<double>.generate(24, (j) {
    final frequency = 100 * math.pow(70.0, j / 23.0);
    final coefficient = 2 * math.cos(2 * math.pi * frequency / 16000);
    var last = 0.0;
    var previous = 0.0;
    for (var i = 0; i < n; i++) {
      final window = 0.5 - 0.5 * math.cos(2 * math.pi * i / (n - 1));
      final next = pcm[i] * window + coefficient * last - previous;
      previous = last;
      last = next;
    }
    final power = math.max(
      0,
      last * last + previous * previous - coefficient * last * previous,
    );
    return (math.sqrt(power) * 4 / n).clamp(0.0, 1.0);
  });
  return KeeperVoiceSpectrumFrame(
    level: level,
    bands: bands,
    waveform: waveform,
  );
}

int _differentPixels(ByteData a, ByteData b) {
  final x = a.buffer.asUint8List();
  final y = b.buffer.asUint8List();
  var count = 0;
  for (var i = 0; i < x.length; i += 4) {
    if ((x[i] - y[i]).abs() +
            (x[i + 1] - y[i + 1]).abs() +
            (x[i + 2] - y[i + 2]).abs() >
        15) {
      count++;
    }
  }
  return count;
}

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

Future<void> _feedSpeech(
  WidgetTester tester,
  ValueNotifier<KeeperVoiceSpectrumFrame> frames,
  int ticks, {
  KeeperVoiceSpectrumFrame? input,
}) async {
  final speech = input ?? spoken;
  for (var i = 0; i < ticks; i++) {
    // Same voiced telemetry, fresh native frame identity.
    frames.value = KeeperVoiceSpectrumFrame(
      level: speech.level,
      bands: speech.bands,
      waveform: speech.waveform,
    );
    await tester.pump(const Duration(milliseconds: 42));
  }
}

void main() {
  test('silence is round and the six-lobe envelope has softer troughs', () {
    final shape = KeeperVoiceRayShape();
    final bands = List.filled(24, 0.16);
    shape.update(0.18, bands);
    final energy = math.sqrt(bands.first) / (math.sqrt(bands.first) + 0.22);
    final gain = shape.activity * (0.91 + 0.09 * energy);
    expect(shape.lengths.length, KeeperVoiceRayShape.rayCount);
    for (var i = 0; i < shape.lengths.length; i++) {
      final u = i * 2 * math.pi / shape.lengths.length;
      final rounded =
          0.56 + 0.44 * math.pow(0.5 + 0.5 * math.cos(u * 6 + 0.45), 0.65);
      expect(shape.lengths[i], closeTo(0.047 + 0.44 * gain * rounded, 1e-10));
    }
    shape.update(0.0008, List.generate(24, (i) => i / 24), angle: 1.4);
    expect(shape.activity, 0);
    expect(shape.lengths.every((x) => (x - 0.047).abs() < 1e-8), isTrue);
    expect(shape.intensities.every((x) => x == 0), isTrue);
  });

  test(
    'quiet handset PCM is visible and strong speech never saturates early',
    () {
      final shape = KeeperVoiceRayShape();
      final wave = KeeperVoiceWaveShape();
      final levels = <double>[];
      final lengths = <double>[];
      final peaks = <double>[];
      for (final amplitude in [0.0045, 0.014, 0.06, 0.24, 0.9]) {
        final frame = _pcmFrame(amplitude);
        levels.add(frame.level);
        shape.update(frame.level, frame.bands);
        wave.update(frame.level, frame.waveform);
        expect(wave.visible, isTrue);
        lengths.add(shape.lengths.reduce(math.max));
        peaks.add(wave.samples.map((v) => v.abs()).reduce(math.max));
        expect(shape.activity, lessThan(1));
        expect(shape.lengths.every((v) => v.isFinite && v < 0.487), isTrue);
      }
      expect(levels.first, lessThan(0.003));
      expect(lengths.first, greaterThan(0.13));
      expect(peaks.first, greaterThan(0.10));
      for (var i = 1; i < levels.length; i++) {
        expect(lengths[i], greaterThan(lengths[i - 1] + 0.025));
        expect(peaks[i], greaterThan(peaks[i - 1] + 0.035));
      }
      expect(peaks.last, lessThan(0.85));
    },
  );

  test(
    'the same six petals rotate about the center and wrap at 360 degrees',
    () {
      final shape = KeeperVoiceRayShape();
      final bands = List.filled(24, 0.16);
      shape.update(0.18, bands);
      final initial = List<double>.of(shape.lengths);
      int peaks(List<double> xs) => List<int>.generate(xs.length, (i) => i)
          .where(
            (i) =>
                xs[i] > xs[(i + 1) % xs.length] &&
                xs[i] > xs[(i + xs.length - 1) % xs.length],
          )
          .length;
      expect(KeeperVoiceRayShape.lobeCount, 6);
      expect(peaks(initial), 6);
      shape.update(0.18, bands, angle: math.pi / 6);
      final rotated = List<double>.of(shape.lengths);
      expect(peaks(rotated), 6);
      expect(rotated[0], lessThan(initial[0] - 0.10));
      shape.update(0.18, bands, angle: 2 * math.pi);
      for (var i = 0; i < initial.length; i++) {
        expect(shape.lengths[i], closeTo(initial[i], 1e-10));
      }
    },
  );

  test('frequency changes accent the flower without dragging one side out', () {
    final shape = KeeperVoiceRayShape();
    List<double> at(int band) => List<double>.generate(
      24,
      (i) => 0.007 + 0.34 * math.exp(-math.pow((i - band) / 1.5, 2)),
    );
    shape.update(0.18, at(3));
    final a = List<double>.of(shape.lengths);
    shape.update(0.18, at(19));
    final b = List<double>.of(shape.lengths);
    final difference = List.generate(
      a.length,
      (i) => (a[i] - b[i]).abs(),
    ).reduce(math.max);
    expect(difference, greaterThan(0.005));
    expect(difference, lessThan(0.04));
    for (var i = 0; i < b.length; i++) {
      expect((b[i] - b[(i + 1) % b.length]).abs(), lessThan(0.06));
    }
  });

  test('wave signature responds to actual PCM and never invents silence', () {
    final wave = KeeperVoiceWaveShape();
    final a = List<double>.generate(48, (i) => 0.32 * math.sin(i * 0.7));
    final b = List<double>.generate(48, (i) => 0.32 * math.cos(i * 1.1));
    wave.update(0.15, a);
    final signatureA = List<double>.of(wave.samples);
    expect(wave.visible, isTrue);
    expect(signatureA.first.abs(), lessThan(1e-10));
    expect(signatureA.last.abs(), lessThan(1e-10));
    wave.update(0.15, b);
    expect(wave.samples, isNot(orderedEquals(signatureA)));
    expect(wave.samples.every((x) => x.isFinite && x.abs() <= 1), isTrue);
    wave.update(0.15, List.filled(48, 0));
    expect(wave.visible, isFalse);
    expect(wave.samples.every((x) => x == 0), isTrue);
    wave.update(0.0008, a);
    expect(wave.visible, isFalse);
    expect(wave.samples.every((x) => x == 0), isTrue);
  });

  test(
    'bounded adaptive trace gain makes whisper visible but preserves loudness',
    () {
      final wave = KeeperVoiceWaveShape();
      double amplitude(double level, double height) {
        wave.update(
          level,
          List.generate(48, (i) => height * math.sin(i * 0.65)),
        );
        expect(wave.visible, isTrue);
        return wave.samples.map((x) => x.abs()).reduce(math.max);
      }

      final whisper = amplitude(0.0025, 0.005);
      final spoken = amplitude(0.012, 0.023);
      final loud = amplitude(0.18, 0.39);
      expect(whisper, greaterThan(0.10));
      expect(spoken, greaterThan(whisper + 0.15));
      expect(loud, greaterThan(spoken + 0.15));
      expect(loud, lessThanOrEqualTo(1));
      wave.update(0.18, const [double.nan, double.infinity, -2.0, 0.4]);
      expect(wave.samples.every((x) => x.isFinite && x.abs() <= 1), isTrue);
    },
  );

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
      await _feedSpeech(tester, frames, 8);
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

  testWidgets('fresh steady audio rotates; missing telemetry returns to rest', (
    tester,
  ) async {
    final frames = ValueNotifier(const KeeperVoiceSpectrumFrame());
    addTearDown(frames.dispose);
    await tester.pumpWidget(
      _fixture(
        theme: AppTheme.indigo(),
        frames: frames,
        phase: KeeperVoicePanelPhase.recording,
      ),
    );
    await tester.pumpAndSettle();
    final quiet = await tester.runAsync(() => _pixels(tester));
    await _feedSpeech(tester, frames, 8);
    final first = await tester.runAsync(() => _pixels(tester));
    // Keep an identical amplitude and waveform while the decorative mask
    // turns. A true frame-to-frame pixel difference proves visible rotation.
    await _feedSpeech(tester, frames, 36);
    final rotated = await tester.runAsync(() => _pixels(tester));
    expect(first!.buffer.asUint8List(), isNot(rotated!.buffer.asUint8List()));
    // A microphone stall (no silence event!) must eventually stop the ticker
    // and return to exactly the quiet rendering.
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    final rested = await tester.runAsync(() => _pixels(tester));
    expect(
      rested!.buffer.asUint8List(),
      orderedEquals(quiet!.buffer.asUint8List()),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'quiet PCM repaints visibly, decays smoothly and silence is idle',
    (tester) async {
      final frames = ValueNotifier(const KeeperVoiceSpectrumFrame());
      addTearDown(frames.dispose);
      await tester.pumpWidget(
        _fixture(
          theme: AppTheme.indigo(),
          frames: frames,
          phase: KeeperVoicePanelPhase.recording,
        ),
      );
      await tester.pumpAndSettle();
      final silence = (await tester.runAsync(() => _pixels(tester)))!;
      // Sub-floor ADC noise is gated before scheduling a vsync ticker.
      for (var i = 0; i < 10; i++) {
        frames.value = _pcmFrame(0.0008, phase: i * 0.11);
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.binding.transientCallbackCount, 0);
      }
      final floor = (await tester.runAsync(() => _pixels(tester)))!;
      expect(_differentPixels(silence, floor), 0);

      await _feedSpeech(tester, frames, 8, input: _pcmFrame(0.0045));
      final whisper = (await tester.runAsync(() => _pixels(tester)))!;
      final whisperPixels = _differentPixels(silence, whisper);
      expect(whisperPixels, greaterThan(100));
      await _feedSpeech(tester, frames, 8, input: _pcmFrame(0.014));
      final ordinary = (await tester.runAsync(() => _pixels(tester)))!;
      final ordinaryPixels = _differentPixels(silence, ordinary);
      expect(ordinaryPixels, greaterThan(whisperPixels));

      frames.value = const KeeperVoiceSpectrumFrame();
      await tester.pump(const Duration(milliseconds: 100));
      final releasing = (await tester.runAsync(() => _pixels(tester)))!;
      final releasingPixels = _differentPixels(silence, releasing);
      expect(releasingPixels, greaterThan(0));
      expect(releasingPixels, lessThan(ordinaryPixels));
      await tester.pumpAndSettle();
      final rested = (await tester.runAsync(() => _pixels(tester)))!;
      expect(tester.binding.transientCallbackCount, 0);
      expect(_differentPixels(silence, rested), 0);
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
    final ink = find.descendant(of: orb, matching: find.byType(CustomPaint));
    final initialPainter = tester.widget<CustomPaint>(ink).painter;
    expect(initialOrb.width, greaterThan(265));
    expect(initialControls.bottom, greaterThan(640));
    expect(initialStatus.top, lessThan(40));

    await tester.pumpWidget(
      view(List.filled(20, 'Проверить задачи.').join(' ')),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(status).top, initialStatus.top);
    expect(tester.getRect(controls).bottom, initialControls.bottom);
    expect(tester.widget<CustomPaint>(ink).painter, same(initialPainter));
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
      (
        'light-recording',
        AppTheme.light(),
        KeeperVoicePanelPhase.recording,
        spoken,
      ),
      (
        'indigo-recording',
        AppTheme.indigo(),
        KeeperVoicePanelPhase.recording,
        spoken,
      ),
      (
        'indigo-quiet-pcm',
        AppTheme.indigo(),
        KeeperVoicePanelPhase.recording,
        _pcmFrame(0.0045),
      ),
      (
        'indigo-normal-pcm',
        AppTheme.indigo(),
        KeeperVoicePanelPhase.recording,
        _pcmFrame(0.014),
      ),
      (
        'graphite-recording',
        AppTheme.dark(),
        KeeperVoicePanelPhase.recording,
        spoken,
      ),
      (
        'turquoise-recording',
        AppTheme.turquoise(),
        KeeperVoicePanelPhase.recording,
        spoken,
      ),
      (
        'graphite-starting',
        AppTheme.dark(),
        KeeperVoicePanelPhase.starting,
        spoken,
      ),
      (
        'indigo-finalizing',
        AppTheme.indigo(),
        KeeperVoicePanelPhase.finalizing,
        spoken,
      ),
    ];
    for (final state in states) {
      testWidgets(state.$1, (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 680);
        addTearDown(tester.view.reset);
        final frames = ValueNotifier(state.$4);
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
        if (state.$3 == KeeperVoicePanelPhase.recording) {
          await _feedSpeech(tester, frames, 8, input: state.$4);
        } else {
          await tester.pumpAndSettle();
        }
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

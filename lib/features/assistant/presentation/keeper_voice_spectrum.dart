import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/features/assistant/presentation/chat_copy_action.dart';

/// Low-rate, normalized visual telemetry from the same microphone used by
/// recognition. No audio capture, recognition, or task writes in this layer.
@immutable
class KeeperVoiceSpectrumFrame {
  const KeeperVoiceSpectrumFrame({
    this.level = 0,
    this.bands = const [],
    this.waveform = const [],
  });

  final double level;
  final List<double> bands;
  final List<double> waveform;
}

enum KeeperVoicePanelPhase { starting, recording, finalizing }

class KeeperVoiceSpectrumPanel extends StatelessWidget {
  const KeeperVoiceSpectrumPanel({
    super.key,
    required this.spectrum,
    required this.transcript,
    this.partial = '',
    required this.phase,
    required this.onFinish,
    required this.onCancel,
    this.elapsed = Duration.zero,
  });

  final ValueListenable<KeeperVoiceSpectrumFrame> spectrum;
  final String transcript;
  final String partial;
  final KeeperVoicePanelPhase phase;
  final VoidCallback onFinish;
  final VoidCallback onCancel;
  final Duration elapsed;

  String get _status => switch (phase) {
    KeeperVoicePanelPhase.starting => 'Подготовка микрофона',
    KeeperVoicePanelPhase.recording => 'Диктовка',
    KeeperVoicePanelPhase.finalizing => 'Завершаем распознавание',
  };

  String get _emptyHint => switch (phase) {
    KeeperVoicePanelPhase.starting => 'Подождите немного…',
    KeeperVoicePanelPhase.recording => 'Говорите, текст появится здесь.',
    KeeperVoicePanelPhase.finalizing => 'Собираем текст…',
  };

  String get _clock {
    final total = math.max(0, elapsed.inSeconds);
    return '${(total ~/ 60).toString().padLeft(2, '0')}:${(total % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final t = AppColors.tokens(context);
    final type = Theme.of(context).textTheme;
    final recording = phase == KeeperVoicePanelPhase.recording;
    final fontScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final confirmed = transcript.trim();
    final evolving = partial.trim();
    final visibleTranscript = [
      confirmed,
      evolving,
    ].where((text) => text.isNotEmpty).join(' ');
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth.isFinite ? bounds.maxWidth : 340.0;
        // A tight parent gives the recording studio its own workspace.
        // Fall back to an intrinsically compact region in standalone hosts.
        final height = bounds.hasBoundedHeight
            ? bounds.maxHeight
            : math.max(380.0, math.min(540.0, width * 1.48));
        final transcriptLimit = math.max(
          48.0,
          math.min(108.0 * math.min(fontScale, 2.0), height * 0.29),
        );
        final status = Row(
          children: [
            Icon(
              recording ? Icons.mic_rounded : Icons.mic_none_rounded,
              size: 16,
              color: recording ? t.primary : t.subdued,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _status,
                  key: const ValueKey('keeper-voice-status'),
                  style: type.labelMedium?.copyWith(color: t.foreground),
                ),
              ),
            ),
            Text(
              _clock,
              key: const ValueKey('keeper-voice-clock'),
              style: type.labelMedium?.copyWith(
                color: t.subdued,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        );
        final transcriptBox = Container(
          key: const ValueKey('keeper-voice-transcript-box'),
          width: double.infinity,
          constraints: BoxConstraints(
            minHeight: math.min(
              48.0 * math.min(fontScale, 2.0),
              transcriptLimit,
            ),
            maxHeight: transcriptLimit,
          ),
          decoration: BoxDecoration(
            color: t.elevatedSurface.withValues(alpha: 0.81),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.line.withValues(alpha: 0.40)),
          ),
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: SingleChildScrollView(
                    reverse: true,
                    child: confirmed.isEmpty && evolving.isEmpty
                        ? Text(
                            _emptyHint,
                            style: type.bodyMedium?.copyWith(color: t.subdued),
                          )
                        : Text.rich(
                            TextSpan(
                              style: type.bodyMedium?.copyWith(
                                height: 1.42,
                                color: t.foreground,
                              ),
                              children: [
                                if (confirmed.isNotEmpty)
                                  TextSpan(text: confirmed),
                                if (confirmed.isNotEmpty && evolving.isNotEmpty)
                                  const TextSpan(text: ' '),
                                if (evolving.isNotEmpty)
                                  TextSpan(
                                    text: evolving,
                                    style: TextStyle(color: t.subdued),
                                  ),
                              ],
                            ),
                            key: const ValueKey('keeper-voice-transcript'),
                          ),
                  ),
                ),
              ),
              if (visibleTranscript.isNotEmpty)
                ChatCopyAction(
                  key: const ValueKey('keeper-voice-copy'),
                  text: visibleTranscript,
                  tooltip: 'Скопировать текст диктовки',
                  failureMessage: 'Не удалось скопировать текст диктовки',
                )
              else
                const SizedBox(width: 12),
            ],
          ),
        );
        final controls = OverflowBar(
          key: const ValueKey('keeper-voice-controls'),
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.center,
          children: [
            TextButton(
              key: const ValueKey('keeper-voice-cancel'),
              onPressed: onCancel,
              style: TextButton.styleFrom(
                foregroundColor: t.subdued,
                textStyle: type.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                minimumSize: const Size(48, 48),
              ),
              child: const Text('Отмена'),
            ),
            TextButton.icon(
              key: const ValueKey('keeper-voice-finish'),
              onPressed: recording ? onFinish : null,
              style: TextButton.styleFrom(
                foregroundColor: t.primary,
                disabledForegroundColor: t.subdued.withValues(alpha: 0.48),
                disabledIconColor: t.subdued.withValues(alpha: 0.48),
                textStyle: type.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                minimumSize: const Size(48, 48),
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Готово'),
            ),
          ],
        );
        final studio = SizedBox(
          width: width,
          height: math.max(height, 260.0 * math.min(fontScale, 1.2)),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 7, bottom: 4),
                child: status,
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, remaining) {
                    final size = math.max(
                      0.0,
                      math.min(
                        math.min(330.0, width * 0.9),
                        remaining.maxHeight - 8,
                      ),
                    );
                    return Center(
                      child: SizedBox.square(
                        dimension: size,
                        child: RepaintBoundary(
                          key: const ValueKey('keeper-voice-paint-region'),
                          child: _SpectrumInk(
                            spectrum: spectrum,
                            phase: phase,
                            tokens: t,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              transcriptBox,
              const SizedBox(height: 3),
              controls,
            ],
          ),
        );
        // A very small viewport (split screen/large text) can still reach
        // both controls, without clipping or letting the orb overlap them.
        return height < 260.0 * math.min(fontScale, 1.2)
            ? SingleChildScrollView(child: studio)
            : studio;
      },
    );
  }
}

/// Painter state is updated independently of the transcript and page. A vsync
/// ticker is used only while catching up to a new microphone sample, and the
/// repaint budget is capped even on high-refresh displays.
class _SpectrumInk extends StatefulWidget {
  const _SpectrumInk({
    required this.spectrum,
    required this.phase,
    required this.tokens,
  });

  final ValueListenable<KeeperVoiceSpectrumFrame> spectrum;
  final KeeperVoicePanelPhase phase;
  final QDoneThemeTokens tokens;

  @override
  State<_SpectrumInk> createState() => _SpectrumInkState();
}

class _SpectrumInkState extends State<_SpectrumInk>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _ink = _SpectrumState();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _enabled = false;
  bool _reduced = false;
  AppLifecycleState? _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    widget.spectrum.addListener(_sample);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .reduceMotion;
    _enabled =
        TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _sync();
  }

  @override
  void didUpdateWidget(covariant _SpectrumInk oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spectrum != oldWidget.spectrum) {
      oldWidget.spectrum.removeListener(_sample);
      widget.spectrum.addListener(_sample);
    }
    if (widget.phase != oldWidget.phase ||
        widget.spectrum != oldWidget.spectrum) {
      _sync();
    }
  }

  bool get _visible =>
      _enabled &&
      (_lifecycle == null || _lifecycle == AppLifecycleState.resumed);

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
    _last = Duration.zero;
  }

  void _sync() {
    if (!_visible || widget.phase != KeeperVoicePanelPhase.recording) {
      _stopTicker();
      _ink.target(const KeeperVoiceSpectrumFrame());
      _ink.step(1, snap: true);
    } else {
      _sample();
    }
  }

  void _sample() {
    if (!_visible || widget.phase != KeeperVoicePanelPhase.recording) return;
    _ink.target(widget.spectrum.value);
    if (_reduced) {
      _stopTicker();
      _ink.step(1, snap: true);
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = elapsed - _last;
    if (dt.inMicroseconds < 16666) return;
    _last = elapsed;
    final changed = _ink.step(math.min(0.1, dt.inMicroseconds / 1e6));
    if (!changed) _stopTicker();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.spectrum.removeListener(_sample);
    _ticker.dispose();
    _ink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _SpectrumPainter(
      _ink,
      widget.tokens,
      widget.phase,
      reduced: _reduced,
    ),
    child: const SizedBox.expand(),
  );
}

class _SpectrumState extends ChangeNotifier {
  static const bandCount = 24;
  static const sampleCount = 48;
  double level = 0;
  double _levelTarget = 0;
  final bands = List<double>.filled(bandCount, 0);
  final waveform = List<double>.filled(sampleCount, 0);
  final _bandTarget = List<double>.filled(bandCount, 0);
  final _waveTarget = List<double>.filled(sampleCount, 0);

  static double _bounded(double x, double lower) =>
      x.isFinite ? x.clamp(lower, 1.0) : 0;

  static void _resample(List<double> source, List<double> out, double lower) {
    final n = source.length;
    for (var i = 0; i < out.length; i++) {
      if (n == 0) {
        out[i] = 0;
        continue;
      }
      final x = i * (n - 1) / (out.length - 1);
      final j = x.floor();
      final k = math.min(n - 1, j + 1);
      final a = _bounded(source[j], lower);
      final b = _bounded(source[k], lower);
      out[i] = a + (b - a) * (x - j);
    }
  }

  void target(KeeperVoiceSpectrumFrame frame) {
    _levelTarget = _bounded(frame.level, 0);
    _resample(frame.bands, _bandTarget, 0);
    _resample(frame.waveform, _waveTarget, -1);
  }

  bool step(double dt, {bool snap = false}) {
    var moving = false;
    var updated = false;
    double approach(double a, double b, {bool fast = false}) {
      final delta = b - a;
      final rise = b.abs() > a.abs();
      final time = fast ? 0.035 : (rise ? 0.045 : 0.12);
      final next = snap || delta.abs() < 0.002
          ? b
          : a + delta * (1 - math.exp(-dt / time));
      moving |= (next - b).abs() >= 0.002;
      updated |= next != a;
      return next;
    }

    level = approach(level, _levelTarget);
    for (var i = 0; i < bands.length; i++) {
      bands[i] = approach(bands[i], _bandTarget[i]);
    }
    for (var i = 0; i < waveform.length; i++) {
      waveform[i] = approach(waveform[i], _waveTarget[i], fast: true);
    }
    if (updated) notifyListeners();
    return moving;
  }
}

/// Circular baseline plus independently deformable petals. The five broad
/// windows only group spectral energy: each petal's height and centroid come
/// from the microphone spectrum, not a phase clock or a fixed star profile.
/// Equal bands remain round and silence rests without a synthetic pulse.
@visibleForTesting
class KeeperVoiceRayShape {
  static const rayCount = 112;
  static const _bandCount = _SpectrumState.bandCount;
  static const _petalCount = 5;
  static const _sector = rayCount / _petalCount;

  static final _primary = List<double>.generate(rayCount, (i) {
    final a = i * 2 * math.pi / rayCount;
    return (0.5 + 0.5 * math.cos(a - math.pi * 0.13)) * (_bandCount - 1);
  }, growable: false);
  static final _secondary = List<double>.generate(rayCount, (i) {
    final a = i * 2 * math.pi / rayCount;
    return (0.5 + 0.5 * math.cos(a + math.pi * 0.28)) * (_bandCount - 1);
  }, growable: false);

  final lengths = List<double>.filled(rayCount, 0.047);
  final intensities = List<double>.filled(rayCount, 0);
  final _energy = List<double>.filled(_bandCount, 0);
  final _angularEnergy = List<double>.filled(rayCount, 0);
  final _petalCenters = List<double>.filled(_petalCount, 0);
  final _petalHeights = List<double>.filled(_petalCount, 0);
  double activity = 0;

  void update(double level, List<double> bands) {
    final safeLevel = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
    activity = (math.sqrt(math.max(0, safeLevel - 0.006)) * 2.15).clamp(
      0.0,
      1.0,
    );
    if (activity == 0) {
      lengths.fillRange(0, rayCount, 0.047);
      intensities.fillRange(0, rayCount, 0);
      return;
    }
    var mean = 0.0;
    // Soft spectral compression retains differences between loud frequency
    // bins instead of hard clipping them to identical values.
    for (var i = 0; i < _bandCount; i++) {
      final raw = i < bands.length && bands[i].isFinite
          ? bands[i].clamp(0.0, 1.0)
          : 0.0;
      final root = math.sqrt(raw);
      final energy = root / (root + 0.22);
      _energy[i] = energy;
      mean += energy;
    }
    mean /= _bandCount;
    // Two folded sweeps avoid a seam and a rigid mirror symmetry.
    for (var i = 0; i < rayCount; i++) {
      _angularEnergy[i] =
          0.82 * _sample(_primary[i]) + 0.18 * _sample(_secondary[i]);
    }
    // Each broad, overlapping window follows its own positive spectral
    // contrast. The local energy centroid can shift its peak within the
    // window. A weak window recedes into the circular baseline instead of
    // producing one of five permanently protruding points.
    for (var p = 0; p < _petalCount; p++) {
      final center = (p + 0.35) * _sector;
      var weightSum = 0.0;
      var mass = 0.0;
      var moment = 0.0;
      var peak = 0.0;
      for (var i = 0; i < rayCount; i++) {
        final distance = _circularDistance(i.toDouble(), center);
        final weight = _softWindow(distance / (_sector * 0.68));
        if (weight == 0) continue;
        final positive = math.max(0.0, _angularEnergy[i] - mean);
        final weighted = positive * weight;
        weightSum += weight;
        mass += weighted;
        moment += weighted * distance;
        peak = math.max(peak, weighted);
      }
      final shift = mass < 1e-8
          ? 0.0
          : (moment / mass).clamp(-_sector * 0.23, _sector * 0.23);
      _petalCenters[p] = center + shift;
      final prominence = 0.68 * peak + 0.32 * mass / weightSum;
      _petalHeights[p] = (prominence * 4.1).clamp(0.0, 1.0);
    }
    for (var i = 0; i < rayCount; i++) {
      final energy = _angularEnergy[i];
      final contrast = energy - mean;
      final localPeak = math.max(0.0, contrast * 2.15).clamp(0.0, 1.0);
      final localDip = math.min(0.0, contrast);
      var unlit = 1.0;
      for (var p = 0; p < _petalCount; p++) {
        final distance = _circularDistance(i.toDouble(), _petalCenters[p]);
        final envelope = _softWindow(distance / (_sector * 0.69));
        // A smooth union lets adjacent strong petals merge naturally and
        // avoids adding two full-height peaks at the same ray.
        unlit *= 1 - envelope * _petalHeights[p];
      }
      final wave = 1 - unlit;
      lengths[i] =
          (0.047 +
                  activity *
                      (0.25 +
                          0.048 * mean +
                          0.12 * localPeak +
                          0.20 * wave +
                          0.045 * localDip))
              .clamp(0.047, 0.47);
      intensities[i] =
          activity *
          (0.46 + 0.40 * energy + 0.09 * localPeak + 0.07 * wave).clamp(
            0.0,
            1.0,
          );
    }
  }

  // Polynomial windows have soft shoulders and no per-frame trigonometry.
  static double _softWindow(double x) {
    if (x.abs() >= 1) return 0;
    final shoulder = 1 - x * x;
    return shoulder * shoulder;
  }

  static double _circularDistance(double x, double center) =>
      (x - center + rayCount / 2) % rayCount - rayCount / 2;

  double _sample(double band) {
    final j = band.floor();
    final k = math.min(_bandCount - 1, j + 1);
    return _energy[j] + (_energy[k] - _energy[j]) * (band - j);
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter(this.ink, this.tokens, this.phase, {required this.reduced})
    : super(repaint: ink);

  final _SpectrumState ink;
  final QDoneThemeTokens tokens;
  final KeeperVoicePanelPhase phase;
  final bool reduced;

  static const _rayCount = KeeperVoiceRayShape.rayCount;
  static final _directions = List<Offset>.generate(_rayCount, (i) {
    final a = i * 2 * math.pi / _rayCount;
    return Offset(math.cos(a), math.sin(a));
  }, growable: false);
  final _shape = KeeperVoiceRayShape();

  Size? _lastSize;
  Paint? _halo;
  Paint? _core;
  Paint? _rim;
  Paint? _waveInk;
  List<Color> _rayColors = const [];
  final _stroke = Paint()
    ..isAntiAlias = true
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  final _dot = Paint()..isAntiAlias = true;

  void _prepare(Size size, Offset center, double radius, double orbit) {
    if (_lastSize == size) return;
    _lastSize = size;
    final light = tokens.isLight;
    final c1 = tokens.primary;
    final c2 = tokens.secondary;
    final c3 = tokens.tertiary;
    final voidInk = light
        ? Color.lerp(tokens.foreground, tokens.primary, 0.28)!
        : tokens.canvas;
    final coreTint = Color.lerp(voidInk, c2, light ? 0.17 : 0.24)!;
    final palette = <Color>[c1, c2, c3, c1, c2, c1];
    _rayColors = List<Color>.generate(_rayCount, (i) {
      final x = i / _rayCount * (palette.length - 1);
      final j = x.floor();
      final color = Color.lerp(palette[j], palette[j + 1], x - j)!;
      return Color.lerp(color, tokens.foreground, light ? 0.1 : 0.19)!;
    }, growable: false);

    _halo = Paint()
      ..shader = RadialGradient(
        colors: [
          c2.withValues(alpha: 0),
          c2.withValues(alpha: light ? 0.06 : 0.12),
          c1.withValues(alpha: light ? 0.13 : 0.23),
          c3.withValues(alpha: light ? 0.04 : 0.09),
          c2.withValues(alpha: 0),
        ],
        stops: const [0, 0.37, 0.53, 0.75, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    _core = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.45),
        radius: 1.02,
        colors: [coreTint, voidInk, Color.lerp(voidInk, Colors.black, 0.09)!],
        stops: const [0, 0.62, 1],
      ).createShader(Rect.fromCircle(center: center, radius: orbit));
    _rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..shader = SweepGradient(
        colors: palette
            .map(
              (c) => Color.lerp(
                c,
                light ? Colors.white : tokens.foreground,
                light ? 0.35 : 0.3,
              )!,
            )
            .toList(growable: false),
      ).createShader(Rect.fromCircle(center: center, radius: orbit));
    _waveInk = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.65
      ..shader = LinearGradient(
        colors: [
          Color.lerp(c2, Colors.white, light ? 0.75 : 0.55)!,
          light ? Colors.white : tokens.foreground,
          Color.lerp(c1, Colors.white, light ? 0.72 : 0.48)!,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: orbit));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2;
    final orbit = radius * 0.435;
    _prepare(size, center, radius, orbit);
    final recording = phase == KeeperVoicePanelPhase.recording;
    // Actual, smoothed PCM and frequency bins drive the entire corona.
    // The painter's buffers and angular maps are reused between frames.
    _shape.update(recording ? ink.level : 0, recording ? ink.bands : const []);
    final activity = _shape.activity;

    canvas.drawCircle(center, radius, _halo!);

    if (!reduced) {
      for (var i = 0; i < _rayCount; i++) {
        final signal = _shape.intensities[i];
        final start = radius * 0.49;
        final length = radius * _shape.lengths[i];
        final arc = _directions[i];
        final middle = center + arc * (start + length * 0.69);
        final end = center + arc * (start + length);
        final hue = _rayColors[i];

        _stroke
          ..strokeWidth = i % 4 == 0 ? 1.45 : 0.95
          ..color = hue.withValues(alpha: 0.21 + 0.69 * signal);
        canvas.drawLine(center + arc * start, middle, _stroke);

        _stroke
          ..strokeWidth = i % 4 == 0 ? 0.95 : 0.70
          ..color = hue.withValues(alpha: 0.095 + 0.57 * signal);
        canvas.drawLine(middle, end, _stroke);

        // A few very fine, speech-driven terminal highlights break the
        // radial silhouette without adding moving decorative particles.
        if (i % 7 == 0 && signal > 0.55) {
          _dot.color = hue.withValues(alpha: 0.34 + signal * 0.40);
          canvas.drawCircle(end + arc * 2, 0.8, _dot);
        }
      }
      _stroke
        ..strokeWidth = 0.7
        ..color = tokens.primary.withValues(alpha: 0.17 + activity * 0.20);
      canvas.drawCircle(center, orbit + radius * 0.022, _stroke);
    }

    canvas.drawCircle(center, orbit, _core!);
    canvas.drawCircle(center, orbit, _rim!);
    _stroke
      ..strokeWidth = 0.65
      ..color = Colors.white.withValues(alpha: 0.10);
    canvas.drawCircle(center, orbit * 0.94, _stroke);

    // Reduced motion retains a stationary themed core and quantized level.
    if (reduced) {
      final span = orbit * 1.18;
      for (var i = 0; i < 5; i++) {
        final x = center.dx - span / 2 + i * span / 4;
        final active = recording && activity * 5 > i;
        final height = orbit * (0.24 + i * 0.075);
        _stroke
          ..color = Colors.white.withValues(alpha: active ? 0.9 : 0.20)
          ..strokeWidth = 2.2;
        canvas.drawLine(
          Offset(x, center.dy - height / 2),
          Offset(x, center.dy + height / 2),
          _stroke,
        );
      }
      return;
    }

    final halfWidth = orbit * 0.79;
    // Minimal fixed measurement ticks, recessed behind the live waveform.
    _stroke
      ..color = Colors.white.withValues(alpha: 0.11)
      ..strokeWidth = 0.65;
    for (var i = 1; i < 9; i++) {
      final x = center.dx - halfWidth + 2 * halfWidth * i / 9;
      canvas.drawLine(
        Offset(x, center.dy - orbit * 0.21),
        Offset(x, center.dy + orbit * 0.21),
        _stroke,
      );
    }
    canvas.drawLine(
      center - Offset(halfWidth, 0),
      center + Offset(halfWidth, 0),
      _stroke,
    );

    final path = Path();
    for (var i = 0; i < ink.waveform.length; i++) {
      final x = i / (ink.waveform.length - 1);
      final envelope = math.sin(math.pi * x);
      final y = recording ? (ink.waveform[i] * 2.15).clamp(-1.0, 1.0) : 0.0;
      final p = Offset(
        center.dx + (x * 2 - 1) * halfWidth,
        center.dy - y * orbit * 0.66 * envelope,
      );
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    // A wide translucent under-stroke gives the waveform depth, without
    // a saveLayer, image filter, or any expensive glow/shader animation.
    _stroke
      ..color = tokens.primary.withValues(alpha: 0.15 + activity * 0.17)
      ..strokeWidth = 4;
    canvas.drawPath(path, _stroke);
    canvas.drawPath(path, _waveInk!);
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.tokens != tokens ||
      oldDelegate.phase != phase ||
      oldDelegate.reduced != reduced;
}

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
    this.onCopy,
  });

  final ValueListenable<KeeperVoiceSpectrumFrame> spectrum;
  final String transcript;
  final String partial;
  final KeeperVoicePanelPhase phase;
  final VoidCallback onFinish;
  final VoidCallback onCancel;
  final Duration elapsed;
  final Future<bool> Function(String)? onCopy;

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
                  onCopy: onCopy,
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
  _SpectrumPainter? _painter;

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
      _ink.angle = 0;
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
    } else if (!_ticker.isActive && _ink.hasPendingWork) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = elapsed - _last;
    if (dt.inMicroseconds < 16666) return;
    _last = elapsed;
    final seconds = dt.inMicroseconds / 1e6;
    final changed = _ink.step(math.min(0.1, seconds), elapsed: seconds);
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
  Widget build(BuildContext context) {
    final previous = _painter;
    // The timer and partial transcription rebuild the containing panel.
    // Preserve cached geometry and shader handles across those updates;
    // only a new palette, phase or accessibility mode changes the painter.
    if (previous == null ||
        previous.tokens != widget.tokens ||
        previous.phase != widget.phase ||
        previous.reduced != _reduced) {
      _painter = _SpectrumPainter(
        _ink,
        widget.tokens,
        widget.phase,
        reduced: _reduced,
      );
    }
    return CustomPaint(painter: _painter, child: const SizedBox.expand());
  }
}

class _SpectrumState extends ChangeNotifier {
  static const bandCount = 24;
  static const sampleCount = 48;
  double level = 0;
  double angle = 0;
  double _sampleAge = 0;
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

  // Do not restart the frame ticker 25 times/second for silence packets.
  bool get hasPendingWork =>
      _levelTarget > 0 ||
      level > 0 ||
      bands.any((v) => v != 0) ||
      waveform.any((v) => v != 0);

  void target(KeeperVoiceSpectrumFrame frame) {
    _sampleAge = 0;
    final rawLevel = _bounded(frame.level, 0);
    // The microphone delivers normalized signed PCM (int16 / 32768).
    // Only the visual meter is gated; the exact same PCM still goes to ASR.
    if (rawLevel <= KeeperVoiceRayShape.quietFloor) {
      _levelTarget = 0;
      _bandTarget.fillRange(0, bandCount, 0);
      _waveTarget.fillRange(0, sampleCount, 0);
      return;
    }
    _levelTarget = rawLevel;
    _resample(frame.bands, _bandTarget, 0);
    _resample(frame.waveform, _waveTarget, -1);
  }

  bool step(double dt, {bool snap = false, double? elapsed}) {
    if (!snap) {
      _sampleAge += elapsed ?? dt;
      // The audio channel normally delivers at 25 Hz. Never keep a stale
      // loud sample spinning if capture stalls or the stream stops.
      if (_sampleAge > 0.25) {
        _levelTarget = 0;
        _bandTarget.fillRange(0, bandCount, 0);
        _waveTarget.fillRange(0, sampleCount, 0);
      }
    }
    var moving = false;
    var updated = false;
    double approach(double a, double b, {bool fast = false}) {
      final delta = b - a;
      final rise = b.abs() > a.abs();
      // Signed peaks represent a new audio window, not a phase-aligned
      // waveform. A short attack keeps successive windows from cancelling
      // each other. RMS/band release remains smoother than the live trace.
      final time = fast ? (b == 0 ? 0.055 : 0.012) : (rise ? 0.035 : 0.135);
      const epsilon = 0.00006;
      final interpolated = snap || delta.abs() < epsilon
          ? b
          : a + delta * (1 - math.exp(-dt / time));
      final next = (interpolated - b).abs() < epsilon ? b : interpolated;
      moving |= (next - b).abs() >= epsilon;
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
    if (!snap && _sampleAge <= 0.25) {
      final voice = KeeperVoiceRayShape.displayActivity(level);
      if (voice > 0.01) {
        // A slow native carousel: 360 degrees in roughly 12–16 seconds of
        // ordinary voiced audio, slowing during a whisper and stopping in
        // silence. Only the lobe envelope moves; the waveform is live PCM.
        angle = (angle + dt * (0.25 + 0.28 * voice)) % (2 * math.pi);
        moving = true;
        updated = true;
      }
    }
    if (updated) notifyListeners();
    return moving;
  }
}

/// The rounded six-lobed envelope, with a speech-gated angle supplied
/// by the repaint state. RMS scales the whole flower, and actual spectral
/// energy adds only a restrained local accent, never a lopsided second shape.
@visibleForTesting
class KeeperVoiceRayShape {
  static const rayCount = 112;
  static const lobeCount = 6;
  static const _bandCount = _SpectrumState.bandCount;

  // Precomputed sin/cos let us rotate the six evenly spaced lobes using only
  // two trigonometric evaluations per frame. The rounded profile is unchanged.
  static final _cosine = List<double>.generate(rayCount, (i) {
    final u = i * 2 * math.pi / rayCount;
    return math.cos(u * lobeCount + 0.45);
  }, growable: false);
  static final _sine = List<double>.generate(rayCount, (i) {
    final u = i * 2 * math.pi / rayCount;
    return math.sin(u * lobeCount + 0.45);
  }, growable: false);
  static final _bandPositions = List<double>.generate(rayCount, (i) {
    final u = i * 2 * math.pi / rayCount;
    return (0.5 + 0.5 * math.cos(u - math.pi * 0.13)) * (_bandCount - 1);
  }, growable: false);

  final lengths = List<double>.filled(rayCount, 0.047);
  final intensities = List<double>.filled(rayCount, 0);
  final _energy = List<double>.filled(_bandCount, 0);
  double activity = 0;

  // Normalized int16 RMS. The prior 0.006 gate (-44.4 dBFS) hid quiet
  // voices on low-gain handsets. Retain a true quiet floor (-58.4 dBFS),
  // apply a gentle perceptual/log curve above it, and reserve full scale
  // for digital full-scale PCM instead of saturating already near 0.22 RMS.
  static const quietFloor = 0.0012;
  static const _knee = 0.00065;
  static final _logRange = math.log(1 + (1 - quietFloor) / _knee);

  static double displayActivity(double level) {
    final safeLevel = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
    if (safeLevel <= quietFloor) return 0;
    final perceptual =
        math.log(1 + (safeLevel - quietFloor) / _knee) / _logRange;
    return math.pow(perceptual.clamp(0.0, 1.0), 0.72).toDouble();
  }

  void update(double level, List<double> bands, {double angle = 0}) {
    activity = displayActivity(level);
    if (activity == 0) {
      lengths.fillRange(0, rayCount, 0.047);
      intensities.fillRange(0, rayCount, 0);
      return;
    }
    var mean = 0.0;
    for (var i = 0; i < _bandCount; i++) {
      final raw = i < bands.length && bands[i].isFinite
          ? bands[i].clamp(0.0, 1.0)
          : 0.0;
      final root = math.sqrt(raw);
      _energy[i] = root / (root + 0.22);
      mean += _energy[i];
    }
    mean /= _bandCount;
    final phase = (angle.isFinite ? angle : 0.0) * lobeCount;
    final c = math.cos(phase);
    final s = math.sin(phase);
    for (var i = 0; i < rayCount; i++) {
      final band = _bandPositions[i];
      final j = band.floor();
      final k = math.min(_bandCount - 1, j + 1);
      final local = _energy[j] + (_energy[k] - _energy[j]) * (band - j);
      // The rounded six-lobe envelope about the fixed center, with the same
      // 18.5% shallower trough used in the approved V6 revision.
      final cosine = (_cosine[i] * c + _sine[i] * s).clamp(-1.0, 1.0);
      final petal = 0.56 + 0.44 * math.pow(0.5 + 0.5 * cosine, 0.65).toDouble();
      // Keep local spectral emphasis intentionally small: the six petals
      // retain their familiar shape and grow together with the actual RMS.
      final signal =
          activity *
          (0.91 + 0.09 * mean + 0.085 * (local - mean)).clamp(0.0, 1.0);
      lengths[i] = (0.047 + 0.44 * signal * petal).clamp(0.047, 0.487);
      intensities[i] = signal * (0.68 + 0.32 * petal).clamp(0.0, 1.0);
    }
  }
}

/// A bounded display transform of the actual signed PCM peaks. It adds no
/// synthetic samples, periodic shape, or noise. A quiet voice gets a little
/// more gain, but stronger PCM still produces a larger trace.
@visibleForTesting
class KeeperVoiceWaveShape {
  static const sampleCount = _SpectrumState.sampleCount;
  final samples = List<double>.filled(sampleCount, 0);
  final _raw = List<double>.filled(sampleCount, 0);
  static final _endTaper = List<double>.generate(
    sampleCount,
    (i) => math.sin(math.pi * i / (sampleCount - 1)),
    growable: false,
  );
  bool visible = false;

  void update(double level, List<double> waveform) {
    final safeLevel = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
    visible = false;
    final activity = KeeperVoiceRayShape.displayActivity(safeLevel);
    if (activity == 0 || waveform.isEmpty) {
      samples.fillRange(0, sampleCount, 0);
      return;
    }
    // Keep interpolation strictly between supplied peaks; a very small amount
    // of neighboring PCM reduces the hard sawtooth look without losing sign.
    for (var i = 0; i < sampleCount; i++) {
      final x = i * (waveform.length - 1) / (sampleCount - 1);
      final j = x.floor();
      final k = math.min(waveform.length - 1, j + 1);
      final a = _safe(waveform[j]);
      final b = _safe(waveform[k]);
      _raw[i] = a + (b - a) * (x - j);
    }
    // Match the visible trace to the same perceptual RMS, while preserving
    // this frame's actual signed envelope. Low-level PCM needs much more gain
    // than the former 4x cap. Bound amplification and soft-limit the display
    // so the loudest windows remain distinct and never overshoot the core.
    var framePeak = 0.0;
    for (var i = 0; i < sampleCount; i++) {
      framePeak = math.max(framePeak, _raw[i].abs());
    }
    if (framePeak < 0.00006) {
      samples.fillRange(0, sampleCount, 0);
      return;
    }
    final desiredPeak = 0.99 * math.pow(activity, 1.15).toDouble();
    final gain = (desiredPeak / framePeak).clamp(0.0, 80.0);
    for (var i = 0; i < sampleCount; i++) {
      final previous = _raw[math.max(0, i - 1)];
      final next = _raw[math.min(sampleCount - 1, i + 1)];
      final peak = 0.92 * _raw[i] + 0.04 * previous + 0.04 * next;
      final amplified = peak * gain;
      final compressed = amplified / (1 + 0.25 * amplified.abs());
      samples[i] = compressed.clamp(-1.0, 1.0) * _endTaper[i];
      visible |= samples[i].abs() > 0.004;
    }
  }

  static double _safe(double value) =>
      value.isFinite ? value.clamp(-1.0, 1.0) : 0.0;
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
  final _wave = KeeperVoiceWaveShape();

  Size? _lastSize;
  Paint? _halo;
  Paint? _radialWash;
  Paint? _core;
  Paint? _glassSheen;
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
    // Cached, very faint radial depth between the rim and the outer rays.
    // This is a fixed gradient, not a sampled backdrop or blur filter.
    _radialWash = Paint()
      ..shader = RadialGradient(
        colors: [
          c2.withValues(alpha: 0),
          c1.withValues(alpha: light ? 0.045 : 0.08),
          c3.withValues(alpha: light ? 0.025 : 0.05),
          c2.withValues(alpha: 0),
        ],
        stops: const [0.39, 0.48, 0.68, 0.98],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    _core = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.45),
        radius: 1.02,
        colors: [coreTint, voidInk, Color.lerp(voidInk, Colors.black, 0.09)!],
        stops: const [0, 0.62, 1],
      ).createShader(Rect.fromCircle(center: center, radius: orbit));
    _glassSheen = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.49, -0.62),
        radius: 1.04,
        colors: [
          Colors.white.withValues(alpha: light ? 0.095 : 0.12),
          c2.withValues(alpha: light ? 0.035 : 0.07),
          Colors.white.withValues(alpha: 0),
        ],
        stops: const [0, 0.38, 1],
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
    // Actual, smoothed PCM controls amplitude and local spectral accents.
    // The six-lobed decorative mask turns about the fixed center while
    // there is fresh, voiced audio. Reuse geometry buffers between frames.
    _shape.update(
      recording ? ink.level : 0,
      recording ? ink.bands : const [],
      angle: reduced ? 0 : ink.angle,
    );
    final activity = _shape.activity;

    canvas.drawCircle(center, radius, _halo!);
    canvas.drawCircle(center, radius, _radialWash!);

    if (!reduced) {
      // Faint fixed radial filaments lend the moving foreground a sense of
      // depth. Their visibility follows voice level, and silence has none.
      if (activity > 0) {
        for (var i = 0; i < _rayCount; i += 4) {
          final arc = _directions[i];
          _stroke
            ..strokeWidth = 0.55
            ..color = _rayColors[i].withValues(
              alpha: activity * (tokens.isLight ? 0.06 : 0.09),
            );
          canvas.drawLine(
            center + arc * (radius * 0.46),
            center + arc * (radius * 0.93),
            _stroke,
          );
        }
      }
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
    canvas.drawCircle(center, orbit, _glassSheen!);
    canvas.drawCircle(center, orbit, _rim!);
    _stroke
      ..strokeWidth = 0.65
      ..color = Colors.white.withValues(alpha: 0.10);
    canvas.drawCircle(center, orbit * 0.94, _stroke);
    // A restrained glass reflection and inner filaments sit inside the
    // colored edge, with no additional compositing layer or image filter.
    _stroke
      ..strokeWidth = 0.9
      ..color = Colors.white.withValues(alpha: 0.27);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: orbit * 0.966),
      -2.72,
      0.94,
      false,
      _stroke,
    );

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
    _wave.update(recording ? ink.level : 0, ink.waveform);
    // A genuinely empty core at silence: no fixed axis or measuring ticks,
    // and no zero-amplitude horizontal line masquerading as active speech.
    if (!_wave.visible) return;
    final path = Path();
    Offset point(int i) {
      final x = i / (_wave.samples.length - 1);
      return Offset(
        center.dx + (x * 2 - 1) * halfWidth,
        center.dy - _wave.samples[i] * orbit * 0.66,
      );
    }

    final first = point(0);
    path.moveTo(first.dx, first.dy);
    var previous = first;
    for (var i = 1; i < _wave.samples.length; i++) {
      final next = point(i);
      final shoulder = (next.dx - previous.dx) * 0.30;
      // Smooth between two real peaks without overshooting either value.
      // The curve passes through each supplied sample, preserving its own
      // amplitude and signed signature instead of flattening short peaks.
      path.cubicTo(
        previous.dx + shoulder,
        previous.dy,
        next.dx - shoulder,
        next.dy,
        next.dx,
        next.dy,
      );
      previous = next;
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

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';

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
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final compact = bounds.maxWidth < 320 || fontScale > 1.3;
          final orbSize = math.min(
            compact ? 116.0 : 164.0,
            math.max(0.0, bounds.maxWidth - 24),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    recording ? Icons.mic_rounded : Icons.mic_none_rounded,
                    size: 15,
                    color: recording ? t.primary : t.subdued,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _status,
                        style: type.labelMedium?.copyWith(color: t.foreground),
                      ),
                    ),
                  ),
                  Text(
                    _clock,
                    style: type.labelMedium?.copyWith(
                      color: t.subdued,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              SizedBox.square(
                dimension: orbSize,
                child: RepaintBoundary(
                  key: const ValueKey('keeper-voice-paint-region'),
                  child: _SpectrumInk(
                    spectrum: spectrum,
                    phase: phase,
                    tokens: t,
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                constraints: BoxConstraints(
                  minHeight: 40 * math.min(fontScale, 2.0),
                  maxHeight: 66 * math.min(fontScale, 2.0),
                ),
                decoration: BoxDecoration(
                  color: t.elevatedSurface.withValues(alpha: 0.79),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.line.withValues(alpha: 0.40)),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: confirmed.isEmpty && evolving.isEmpty
                    ? Text(
                        _emptyHint,
                        style: type.bodyMedium?.copyWith(color: t.subdued),
                      )
                    : SingleChildScrollView(
                        reverse: true,
                        child: Text.rich(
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
              const SizedBox(height: 4),
              // Use the ordinary themed control feedback rather than a second
              // oversized glowing CTA that competes with the waveform.
              OverflowBar(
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
                      disabledForegroundColor: t.subdued.withValues(
                        alpha: 0.48,
                      ),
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
              ),
            ],
          );
        },
      ),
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

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter(this.ink, this.tokens, this.phase, {required this.reduced})
    : super(repaint: ink);

  final _SpectrumState ink;
  final QDoneThemeTokens tokens;
  final KeeperVoicePanelPhase phase;
  final bool reduced;

  static const _rayCount = 88;
  static final _directions = List<Offset>.generate(_rayCount, (i) {
    final a = i * 2 * math.pi / _rayCount;
    return Offset(math.cos(a), math.sin(a));
  }, growable: false);
  Size? _lastSize;
  Paint? _halo;
  Paint? _core;
  final _stroke = Paint()
    ..isAntiAlias = true
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;

  void _prepare(Size size, Offset center, double radius, double orbit) {
    if (_lastSize == size) return;
    _lastSize = size;
    _halo = Paint()
      ..shader = RadialGradient(
        colors: [
          tokens.primary.withValues(alpha: 0),
          tokens.primary.withValues(alpha: tokens.isLight ? 0.10 : 0.17),
          tokens.secondary.withValues(alpha: tokens.isLight ? 0.045 : 0.075),
          tokens.secondary.withValues(alpha: 0),
        ],
        stops: const [0, 0.46, 0.68, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    _core = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.2, -0.3),
        radius: 0.92,
        colors: [tokens.elevatedSurface, tokens.surface, tokens.canvas],
        stops: const [0, 0.60, 1],
      ).createShader(Rect.fromCircle(center: center, radius: orbit));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2;
    final orbit = radius * 0.48;
    _prepare(size, center, radius, orbit);
    final recording = phase == KeeperVoicePanelPhase.recording;
    // Microphone telemetry is linear PCM amplitude: ordinary speech is
    // well below full scale. A gentle display-only companding curve gives
    // quiet voices a visible response while a small noise floor preserves
    // the still appearance of silence.
    final activity = recording
        ? (math.sqrt(math.max(0, ink.level - 0.006)) * 2.2).clamp(0.0, 1.0)
        : 0.0;

    canvas.drawCircle(center, radius, _halo!);

    if (!reduced) {
      for (var i = 0; i < _rayCount; i++) {
        final u = i * 2 * math.pi / _rayCount;
        final arc = (math.sin(u - math.pi / 6) + 1) / 2;
        final band = arc * (_SpectrumState.bandCount - 1);
        final j = band.floor();
        final k = math.min(_SpectrumState.bandCount - 1, j + 1);
        final b = recording
            ? ink.bands[j] + (ink.bands[k] - ink.bands[j]) * (band - j)
            : 0.0;
        // A restrained fan at rest; energy changes separated groups of
        // strands, never the radius of the actual orb.
        final contour = 0.75 + 0.25 * math.cos(u * 3 + 0.4).abs();
        final signal =
            (math.sqrt(b) * 1.65).clamp(0.0, 1.0) * (0.12 + activity * 0.88);
        final from = orbit + radius * 0.06;
        final length = radius * (0.075 + 0.36 * signal) * contour;
        _stroke
          ..strokeWidth = i % 4 == 0 ? 1.0 : 0.75
          ..color = Color.lerp(
            tokens.secondary,
            tokens.primary,
            arc,
          )!.withValues(alpha: (0.22 + 0.56 * signal).clamp(0, 1));
        canvas.drawLine(
          center + _directions[i] * from,
          center + _directions[i] * (from + length),
          _stroke,
        );
      }
    }

    canvas.drawCircle(center, orbit, _core!);
    _stroke
      ..color = Color.lerp(
        tokens.line,
        tokens.primary,
        0.65,
      )!.withValues(alpha: tokens.isLight ? 0.86 : 0.8)
      ..strokeWidth = 0.9;
    canvas.drawCircle(center, orbit, _stroke);

    // Keep an authentic level indicator if the OS requests reduced motion.
    if (reduced) {
      final span = orbit * 1.18;
      for (var i = 0; i < 5; i++) {
        final x = center.dx - span / 2 + i * span / 4;
        final active = recording && activity * 5 > i;
        final height = orbit * (0.24 + i * 0.075);
        _stroke
          ..color = tokens.primary.withValues(alpha: active ? 0.92 : 0.20)
          ..strokeWidth = 2.2;
        canvas.drawLine(
          Offset(x, center.dy - height / 2),
          Offset(x, center.dy + height / 2),
          _stroke,
        );
      }
      return;
    }
    _stroke
      ..color = tokens.line.withValues(alpha: 0.42)
      ..strokeWidth = 0.6;
    final halfWidth = orbit * 0.78;
    canvas.drawLine(
      center - Offset(halfWidth, 0),
      center + Offset(halfWidth, 0),
      _stroke,
    );

    final path = Path();
    for (var i = 0; i < ink.waveform.length; i++) {
      final x = i / (ink.waveform.length - 1);
      // Taper only the ends; the actual signed input determines the trace.
      final envelope = math.sin(math.pi * x);
      final y = recording ? (ink.waveform[i] * 1.65).clamp(-1.0, 1.0) : 0.0;
      final p = Offset(
        center.dx + (x * 2 - 1) * halfWidth,
        center.dy - y * orbit * 0.58 * envelope,
      );
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    _stroke
      ..color = Color.lerp(
        tokens.primary,
        tokens.foreground,
        0.32,
      )!.withValues(alpha: 0.94)
      ..strokeWidth = 1.15;
    canvas.drawPath(path, _stroke);
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.tokens != tokens ||
      oldDelegate.phase != phase ||
      oldDelegate.reduced != reduced;
}

import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Observe pointer events without participating in the foreground gesture arena.
class RibbonTouch {
  Size size = Size.zero;
  double phase = 0;
  int band = -1;
  double lane = 0, from = 0;
  final Stopwatch age = Stopwatch();
  void touch(Offset p) {
    if (size.isEmpty) return;
    final v = (p.dy / size.height).clamp(0.0, 1.0),
        u = p.dx / size.width,
        t = phase * 2 * math.pi;
    var best = double.infinity, offset = 0.0;
    var selected = -1;
    for (var b = 0; b < 2; b++) {
      final center = _axis(v, t, b),
          half = _half(v, t, b),
          d = (u - center).abs();
      if (d <= half.abs() + 16 / size.width && d < best) {
        best = d;
        selected = b;
        offset = half.abs() < .001 ? 0 : ((u - center) / half).clamp(-1.0, 1.0);
      }
    }
    if (selected < 0) return;
    band = selected;
    lane = offset;
    from = v;
    age
      ..reset()
      ..start();
  }
}

double _axis(double v, double t, int b) =>
    .5 +
    .21 * math.sin(v * 5.4 - .75 + t) +
    (b == 0 ? 1 : -1) * .32 * math.cos(v * 6.8 + .4 - t);
double _half(double v, double t, int b) =>
    .138 * math.sin(v * 5.2 + t + b * 2.4);

/// Original woven contours: two batched paths, shared sample columns,
/// no texture, offscreen blur, frame-by-frame layout or particle list.
class InterferenceRibbonPainter extends CustomPainter {
  InterferenceRibbonPainter(
    this.phase,
    this.colors,
    this.light,
    this.economical,
    this.touch,
  ) : super(repaint: phase);
  final ValueNotifier<double> phase;
  final List<Color> colors;
  final bool light, economical;
  final RibbonTouch touch;
  final _path = Path();
  final _pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  static const _steps = 40;
  final _center = List<double>.filled(_steps + 1, 0),
      _width = List<double>.filled(_steps + 1, 0);
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = phase.value * 2 * math.pi;
    touch
      ..size = size
      ..phase = phase.value;
    final count = economical ? 9 : 15;
    for (var b = 0; b < 2; b++) {
      for (var j = 0; j <= _steps; j++) {
        final v = j / _steps;
        _center[j] = _axis(v, t, b) * size.width;
        _width[j] = _half(v, t, b) * size.width;
      }
      _path.reset();
      for (var k = 0; k < count; k++) {
        final lane = 2 * k / (count - 1) - 1;
        _path.moveTo(_center[0] + lane * _width[0], 0);
        for (var j = 1; j <= _steps; j++) {
          _path.lineTo(_center[j] + lane * _width[j], size.height * j / _steps);
        }
      }
      _pen
        ..style = PaintingStyle.stroke
        ..strokeWidth = b == 0 ? 1.02 : .85
        ..color = colors[b].withValues(
          alpha: light
              ? .19
              : b == 0
              ? .31
              : .22,
        );
      canvas.drawPath(_path, _pen);
      if (touch.band == b && touch.age.isRunning) {
        final elapsed = touch.age.elapsedMicroseconds / 1100000;
        if (elapsed >= 1) {
          touch.age.stop();
          continue;
        }
        for (final sign in const [-1, 1]) {
          for (var tail = 0; tail < 5; tail++) {
            final d = elapsed * .72 - tail * .014, v = touch.from + sign * d;
            if (v < 0 || v > 1 || d < 0) continue;
            final u = _axis(v, t, b) + _half(v, t, b) * touch.lane;
            canvas.drawCircle(
              Offset(size.width * u, size.height * v),
              2.4 - tail * .28,
              _pen
                ..style = PaintingStyle.fill
                ..color = colors[b].withValues(
                  alpha: (.82 - tail * .11) * (1 - elapsed),
                ),
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(InterferenceRibbonPainter old) =>
      old.phase != phase ||
      old.colors != colors ||
      old.light != light ||
      old.economical != economical ||
      old.touch != touch;
}

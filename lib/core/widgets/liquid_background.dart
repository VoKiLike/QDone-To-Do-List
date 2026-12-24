import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';
import 'package:qdone/core/theme/app_colors.dart';
import 'package:qdone/core/widgets/interference_ribbons.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

class LiquidBackground extends StatefulWidget {
  const LiquidBackground({
    super.key,
    required this.child,
    this.limitDecorativeMotion = false,
  });

  final Widget child;
  final bool limitDecorativeMotion;

  @override
  State<LiquidBackground> createState() => _LiquidBackgroundState();
}

class _LiquidBackgroundState extends State<LiquidBackground> {
  final _touch = RibbonTouch();
  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final ribbonColors = AppColors.ribbonColorsFor(context);
    final variant = context.qdoneAmbientBackground;
    final ribbons = variant == AmbientBackgroundStyle.ribbons;
    return Listener(
      onPointerDown:
          ribbons &&
              !MediaQuery.disableAnimationsOf(context) &&
              !WidgetsBinding
                  .instance
                  .platformDispatcher
                  .accessibilityFeatures
                  .reduceMotion
          ? (e) => _touch.touch(e.localPosition)
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppColors.backgroundGradientFor(context),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AmbientLayer(
                  decorativePaintHz: widget.limitDecorativeMotion
                      ? 30
                      : ribbons
                      ? 60
                      : null,
                  period: Duration(
                    seconds: switch (variant) {
                      AmbientBackgroundStyle.grid => 18,
                      AmbientBackgroundStyle.aurora => 22,
                      AmbientBackgroundStyle.currents => 17,
                      AmbientBackgroundStyle.ribbons => 16,
                    },
                  ),
                  builder: (_, phase) => CustomPaint(
                    key: ValueKey('ambient-${variant.name}'),
                    painter: switch (variant) {
                      AmbientBackgroundStyle.grid => _WovenField(
                        phase,
                        ribbonColors.first,
                        isLight,
                      ),
                      AmbientBackgroundStyle.aurora => _SilkCurtains(
                        phase,
                        ribbonColors,
                        isLight,
                      ),
                      AmbientBackgroundStyle.ribbons =>
                        InterferenceRibbonPainter(
                          phase,
                          ribbonColors,
                          isLight,
                          widget.limitDecorativeMotion,
                          _touch,
                        ),
                      AmbientBackgroundStyle.currents => _TidalContours(
                        phase,
                        ribbonColors,
                        isLight,
                      ),
                    },
                  ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// A sparse woven field, inspired by QBiX's hero-fibers. Shared intersections
/// keep the threads attached. One path, no blur, shaders, images or per-frame layout.
class _WovenField extends CustomPainter {
  _WovenField(this.phase, this.color, this.light) : super(repaint: phase);
  final ValueNotifier<double> phase;
  final Color color;
  final bool light;
  final _ink = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = .95;
  final _threads = Path();
  static const cols = 8, rows = 10;
  final points = List<Offset>.filled(cols * rows, Offset.zero);
  @override
  void paint(Canvas canvas, Size s) {
    final t = phase.value * 2 * math.pi;
    for (var y = 0; y < rows; y++) {
      final v = y / (rows - 1);
      final sway = math.sin(t + 4.7 * v);
      for (var x = 0; x < cols; x++) {
        final u = x / (cols - 1);
        points[y * cols + x] = Offset(
          (u * 1.24 - .12 + .064 * sway + .03 * math.sin(t - 3 * u + 7 * v)) *
              s.width,
          (v * 1.24 - .12 + .045 * math.sin(t + 5.2 * u - 2 * v)) * s.height,
        );
      }
    }
    _threads.reset();
    void strand(int start, int stride, int n) {
      var last = points[start];
      _threads.moveTo(last.dx, last.dy);
      for (var i = 1; i < n; i++) {
        final next = points[start + i * stride];
        _threads.quadraticBezierTo(
          last.dx,
          last.dy,
          (last.dx + next.dx) * .5,
          (last.dy + next.dy) * .5,
        );
        last = next;
      }
      _threads.lineTo(last.dx, last.dy);
    }

    for (var i = 0; i < rows; i++) {
      strand(i * cols, 1, cols);
    }
    for (var i = 0; i < cols; i++) {
      strand(i, cols, rows);
    }
    canvas.drawPath(
      _threads,
      _ink..color = color.withValues(alpha: light ? .13 : .19),
    );
  }

  @override
  bool shouldRepaint(_WovenField old) =>
      phase != old.phase || color != old.color || light != old.light;
}

// Two broad, folded translucent sheets drift across the margins. Each has
// a crisp, asymmetric leading edge with a translucent body fading away;
// no gaussian blur, shader animation, saveLayer, noise texture or particles.
class _SilkCurtains extends CustomPainter {
  _SilkCurtains(this.phase, this.colors, this.light) : super(repaint: phase);
  final ValueNotifier<double> phase;
  final List<Color> colors;
  final bool light;
  final _paint = Paint();
  final _sheet = Path(), _seam = Path();
  Size? _lastSize;
  late final _shaders = List<ui.Shader?>.filled(2, null);
  @override
  void paint(Canvas canvas, Size size) {
    final t = phase.value * math.pi * 2;
    final w = size.width, h = size.height;
    if (w == 0 || h == 0) return;
    if (_lastSize != size) {
      _lastSize = size;
      for (var i = 0; i < 2; i++) {
        final c = colors[i];
        _shaders[i] = LinearGradient(
          begin: i == 0 ? Alignment.topRight : Alignment.bottomLeft,
          end: i == 0 ? Alignment.bottomLeft : Alignment.topRight,
          colors: [
            c.withValues(alpha: 0),
            c.withValues(alpha: light ? .08 : .13),
            colors[(i + 1) % 3].withValues(alpha: light ? .16 : .23),
            c.withValues(alpha: 0),
          ],
          stops: const [0, .30, .65, 1],
        ).createShader(Offset.zero & size);
      }
    }
    for (var i = 0; i < 2; i++) {
      final a = math.sin(t + 2.8 * i), b = math.cos(t + 1.2 * i);
      canvas.save();
      if (i == 1) {
        canvas.translate(w, h);
        canvas.scale(-1, -1);
      }
      final x1 = w * (.76 + .18 * a), y1 = h * (.19 + .07 * b);
      final x2 = w * (.44 + .13 * b), y2 = h * (.43 + .06 * a);
      final endX = w * (.96 - .10 * a), endY = h * (.68 + .08 * b);
      _seam
        ..reset()
        ..moveTo(w * 1.10, -h * .05)
        ..cubicTo(x1, y1, x2, y2, endX, endY)
        ..quadraticBezierTo(w * 1.11, h * .74, w * 1.12, h * .96);
      _sheet
        ..reset()
        ..addPath(_seam, Offset.zero)
        ..lineTo(w * 1.25, h * 1.01)
        ..cubicTo(
          w * 1.25,
          h * .55,
          x2 + w * .28,
          y2 + h * .10,
          x2 + w * .17,
          y2 - h * .05,
        )
        ..quadraticBezierTo(w * (.90 + .13 * b), h * .13, w * 1.24, -h * .05)
        ..close();
      _paint
        ..style = PaintingStyle.fill
        ..color = Colors.white
        ..shader = _shaders[i];
      canvas.drawPath(_sheet, _paint);
      _paint
        ..shader = null
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = colors[i].withValues(alpha: light ? .12 : .21);
      canvas.drawPath(_seam, _paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SilkCurtains old) =>
      phase != old.phase || colors != old.colors || light != old.light;
}

// Tidal height lines, deliberately different in silhouette from both mesh
// and silk. The foreground remains readable: offset motion concentrates on
// the banks, with no opaque decoration behind content. Each bank is a single
// batched stroke; just two drawPath calls and a fixed count of cubic curves.
class _TidalContours extends CustomPainter {
  _TidalContours(this.phase, this.colors, this.light) : super(repaint: phase);
  final ValueNotifier<double> phase;
  final List<Color> colors;
  final bool light;
  final _paint = Paint()..style = PaintingStyle.stroke;
  final _lines = Path();
  @override
  void paint(Canvas canvas, Size s) {
    final t = phase.value * math.pi * 2;
    final w = s.width, h = s.height;
    for (var bank = 0; bank < 2; bank++) {
      canvas.save();
      if (bank == 1) {
        canvas.translate(w, h);
        canvas.scale(-1, -1);
      }
      _lines.reset();
      for (var i = 0; i < 8; i++) {
        final k = i / 7;
        final x = -.21 + .34 * k;
        final a = math.sin(t + bank * 2.35 + k * .95),
            b = math.cos(t + 2.35 * bank - k * .70);
        _lines
          ..moveTo(w * (x - .05), -h * .08)
          ..cubicTo(
            w * (x + .48 + .12 * a),
            h * (.09 + .035 * b),
            w * (x + .54 + .11 * b),
            h * (.24 + .055 * a),
            w * (x + .29 + .10 * a),
            h * (.38 + .04 * b),
          )
          ..cubicTo(
            w * (x - .10 - .06 * b),
            h * (.54 + .03 * a),
            w * (x - .03 + .08 * a),
            h * (.64 + .04 * b),
            w * (x + .24 + .06 * b),
            h * (.77 + .025 * a),
          )
          ..cubicTo(
            w * (x + .47 + .09 * b),
            h * .89,
            w * (x + .22 + .10 * a),
            h * .95,
            w * (x + .18),
            h * 1.05,
          );
      }
      _paint
        ..strokeWidth = bank == 0 ? 1.25 : .85
        ..color = colors[bank].withValues(
          alpha: light ? (bank == 0 ? .14 : .09) : (bank == 0 ? .23 : .12),
        );
      canvas.drawPath(_lines, _paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TidalContours old) =>
      phase != old.phase || colors != old.colors || light != old.light;
}

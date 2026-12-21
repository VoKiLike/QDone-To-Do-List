import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';
import 'package:qdone/core/theme/app_colors.dart';

class LiquidBackground extends StatelessWidget {
  const LiquidBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final ribbonColors = AppColors.ribbonColorsFor(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: AppColors.backgroundGradientFor(context),
            ),
            child: CustomPaint(
              painter: _AuroraRibbonPainter(
                isLight: isLight,
                colors: ribbonColors,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AmbientLayer(
                period: const Duration(seconds: 18),
                builder: (_, phase) => CustomPaint(
                  painter: _WovenField(phase, ribbonColors.first, isLight),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _AuroraRibbonPainter extends CustomPainter {
  const _AuroraRibbonPainter({required this.isLight, required this.colors});

  final bool isLight;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isLight ? 40 : 46
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: <Color>[
          colors[0].withValues(alpha: isLight ? 0.09 : 0.10),
          colors[1].withValues(alpha: isLight ? 0.12 : 0.12),
          colors[2].withValues(alpha: isLight ? 0.08 : 0.08),
        ],
      ).createShader(Offset.zero & size);

    final path = Path()
      ..moveTo(size.width * 0.92, -32)
      ..cubicTo(
        size.width * 0.78,
        size.height * 0.22,
        size.width * 0.24,
        size.height * 0.26,
        size.width * 0.38,
        size.height * 0.54,
      )
      ..cubicTo(
        size.width * 0.52,
        size.height * 0.78,
        size.width * 0.92,
        size.height * 0.80,
        size.width * 0.72,
        size.height + 36,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _AuroraRibbonPainter oldDelegate) {
    return oldDelegate.isLight != isLight || oldDelegate.colors != colors;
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

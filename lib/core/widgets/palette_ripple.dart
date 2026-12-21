import 'dart:math' as math;
import 'package:flutter/material.dart';

/// One palette commit at the crest, no bitmap snapshot or duplicate UI tree.
class PaletteRipple extends StatefulWidget {
  const PaletteRipple({super.key, required this.child});
  final Widget child;
  static void select(BuildContext context, Color water, VoidCallback apply) {
    final state = context.findAncestorStateOfType<_PaletteRippleState>();
    if (state == null || MediaQuery.disableAnimationsOf(context)) {
      apply();
      return;
    }
    final anchor = context.findRenderObject();
    final surface = state.context.findRenderObject();
    if (anchor is! RenderBox ||
        surface is! RenderBox ||
        !anchor.hasSize ||
        !surface.hasSize) {
      apply();
      return;
    }
    state.start(
      surface.globalToLocal(
        anchor.localToGlobal(anchor.size.center(Offset.zero)),
      ),
      water,
      apply,
    );
  }

  @override
  State<PaletteRipple> createState() => _PaletteRippleState();
}

class _PaletteRippleState extends State<PaletteRipple>
    with SingleTickerProviderStateMixin {
  late final _motion =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 400),
        )
        ..addListener(_checkCrest)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed && mounted) setState(() {});
        });
  VoidCallback? _apply;
  Offset _origin = Offset.zero;
  Color _water = Colors.black;
  void _checkCrest() {
    if (_motion.value >= .57) {
      final apply = _apply;
      _apply = null;
      apply?.call();
    }
  }

  void start(Offset origin, Color water, VoidCallback apply) {
    _origin = origin;
    _water = water;
    _apply = apply;
    _motion.forward(from: 0);
    setState(() {});
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (_motion.isAnimating)
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _WaterPainter(_motion, _origin, _water),
              ),
            ),
          ),
        ),
    ],
  );
}

class _WaterPainter extends CustomPainter {
  _WaterPainter(this.motion, this.origin, this.color) : super(repaint: motion);
  final Animation<double> motion;
  final Offset origin;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final v = motion.value;
    final radius = math.sqrt(
      math.pow(math.max(origin.dx, size.width - origin.dx), 2) +
          math.pow(math.max(origin.dy, size.height - origin.dy), 2),
    );
    final front = Curves.easeOutCubic.transform(
      (v / .57).clamp(0, 1).toDouble(),
    );
    final fade = ((1 - v) / .43).clamp(0, 1).toDouble();
    canvas.drawCircle(
      origin,
      radius * front,
      Paint()..color = color.withValues(alpha: fade),
    );
    final edge = ThemeData.estimateBrightnessForColor(color) == Brightness.light
        ? Colors.black
        : Colors.white;
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = edge.withValues(alpha: .24 * fade);
    canvas.drawCircle(origin, radius * front, ink);
    if (radius * front > 8) {
      canvas.drawCircle(
        origin,
        radius * front - 8,
        ink..color = edge.withValues(alpha: .10 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(_WaterPainter old) =>
      origin != old.origin || color != old.color || motion != old.motion;
}

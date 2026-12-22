import 'dart:math' as math;
import 'dart:ui' show ImageFilter, Shader;
import 'package:flutter/material.dart';

/// One sampled backdrop, one continuous edge. The alpha mask is painted
/// inside the BackdropFilter layer, so it fades the *blurred pixels* as well
/// as the tint; two adjacent σ bands leave a step over a patterned backdrop.
class QDoneFeatheredGlass extends StatelessWidget {
  const QDoneFeatheredGlass({
    super.key,
    required this.edge,
    required this.feather,
    required this.tint,
    this.sigma = 6,
    this.sampleBackdrop = true,
  });

  /// Physical edge that becomes transparent (not gradient direction).
  final AxisDirection edge;
  final double feather;
  final Color tint;
  final double sigma;
  final bool sampleBackdrop;
  static final _usualFilter = ImageFilter.blur(sigmaX: 6, sigmaY: 6);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.highContrastOf(context)) {
      return ColoredBox(color: tint.withValues(alpha: 1));
    }
    if (!sampleBackdrop || MediaQuery.disableAnimationsOf(context)) {
      // No offscreen surface. Paint only the translucent tint and the same
      // tapered edge; never use dstIn on the application's own canvas.
      return CustomPaint(
        painter: _FeatherCoat(tint, edge, feather, coatOnly: true),
      );
    }
    final filter = sigma == 6
        ? _usualFilter
        : ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    final coat = CustomPaint(painter: _FeatherCoat(tint, edge, feather));
    // Keep these *separate* tight samples. Combining distant top and bottom
    // strips into one backdrop input can force a screen-sized readback.
    return ClipRect(
      child: BackdropFilter(filter: filter, child: coat),
    );
  }
}

class _FeatherCoat extends CustomPainter {
  _FeatherCoat(this.tint, this.edge, this.feather, {this.coatOnly = false});
  final bool coatOnly;
  Rect? _shaderRect;
  Shader? _shader;
  late final _ink = Paint()..color = tint;
  late final _maskInk = Paint()
    ..blendMode = coatOnly ? BlendMode.srcOver : BlendMode.dstIn;
  final Color tint;
  final AxisDirection edge;
  final double feather;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (!coatOnly) canvas.drawRect(Offset.zero & size, _ink);
    final vertical = axisDirectionToAxis(edge) == Axis.vertical;
    final span = math.min(vertical ? size.height : size.width, feather);
    if (span <= 0) {
      if (coatOnly) canvas.drawRect(Offset.zero & size, _ink);
      return;
    }
    final (rect, begin, end) = switch (edge) {
      AxisDirection.up => (
        Rect.fromLTWH(0, 0, size.width, span),
        Alignment.bottomCenter,
        Alignment.topCenter,
      ),
      AxisDirection.down => (
        Rect.fromLTWH(0, size.height - span, size.width, span),
        Alignment.topCenter,
        Alignment.bottomCenter,
      ),
      AxisDirection.right => (
        Rect.fromLTWH(size.width - span, 0, span, size.height),
        Alignment.centerLeft,
        Alignment.centerRight,
      ),
      AxisDirection.left => (
        Rect.fromLTWH(0, 0, span, size.height),
        Alignment.centerRight,
        Alignment.centerLeft,
      ),
    };
    // Sample a smootherstep ramp. Zero slopes at both ends remove the
    // stripe caused by a piecewise-linear opacity drop with a sharp knee.
    const alpha = [1.0, .984, .898, .725, .50, .275, .102, .012, 0.0];
    if (coatOnly) {
      final solid = switch (edge) {
        AxisDirection.up => Rect.fromLTRB(0, span, size.width, size.height),
        AxisDirection.down => Rect.fromLTRB(0, 0, size.width, rect.top),
        AxisDirection.right => Rect.fromLTRB(0, 0, rect.left, size.height),
        AxisDirection.left => Rect.fromLTRB(span, 0, size.width, size.height),
      };
      canvas.drawRect(solid, _ink);
    }
    if (_shaderRect != rect) {
      _shaderRect = rect;
      _shader = LinearGradient(
        begin: begin,
        end: end,
        colors: coatOnly
            ? [for (final a in alpha) tint.withValues(alpha: tint.a * a)]
            : const [
                Color(0xffffffff),
                Color(0xfcffffff),
                Color(0xe5ffffff),
                Color(0xb9ffffff),
                Color(0x80ffffff),
                Color(0x46ffffff),
                Color(0x1affffff),
                Color(0x03ffffff),
                Color(0x00ffffff),
              ],
      ).createShader(rect);
    }
    canvas.drawRect(rect, _maskInk..shader = _shader);
  }

  @override
  bool shouldRepaint(_FeatherCoat old) =>
      old.coatOnly != coatOnly ||
      old.tint != tint ||
      old.edge != edge ||
      old.feather != feather;
}

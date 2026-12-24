import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The Specter is a glassy seed carried by irregular veils of vapour. No noise
/// texture, simulation, backdrop filter or offscreen layer. Logical box: 40².
class SpecterOrbInk {
  SpecterOrbInk(Color ink, Color accent) {
    final pearl = Color.lerp(ink, Colors.white, .85)!;
    final silk = Color.lerp(Color.lerp(accent, ink, .35)!, Colors.white, .55)!;
    final shadow = Color.lerp(ink, const Color(0xff171822), .82)!;
    _fabric = [pearl.toARGB32(), silk.toARGB32(), ink.toARGB32()];
    _mistColor = Color.lerp(
      Color.lerp(ink, accent, .45),
      const Color(0xffa4acc0),
      .48,
    )!.toARGB32();
    // Off-axis light, dark turn, and a narrow rim. Its shadow is coloured
    // even against the almost-white QBiX palette.
    _body = ui.Gradient.radial(
      Offset.zero,
      11,
      [
        pearl,
        silk,
        Color.lerp(ink, shadow, .38)!,
        shadow,
        Color.lerp(shadow, silk, .55)!.withValues(alpha: .44),
        ink.withValues(alpha: 0),
      ],
      const [0, .25, .48, .72, .87, 1],
    );
    _innerLight = ui.Gradient.radial(
      Offset.zero,
      7,
      [
        pearl.withValues(alpha: .67),
        pearl.withValues(alpha: .21),
        pearl.withValues(alpha: 0),
      ],
      const [0, .47, 1],
    );
  }

  static const _steps = 32, _lanes = 9, _folds = 4;
  static const _count = (_steps + 1) * _lanes * _folds;
  static const _tau = 2 * math.pi;
  static const _density = [0.0, .17, .27, .39, .58, .36, .25, .13, 0.0];
  static final _indices = _makeIndices();
  static final _tips = List<double>.generate(
    _steps + 1,
    (i) => math.sin(math.pi * i / _steps),
    growable: false,
  );
  final _xy = Float32List(_count * 2);
  final _behind = Int32List(_count), _ahead = Int32List(_count);
  final _paint = Paint();
  late final List<int> _fabric;
  late final ui.Shader _body, _innerLight;
  late final int _mistColor;

  // Sparse, phase-advected mist mesh. The finite support is transparent
  // before the border; its silhouette changes with the eddies instead
  // of drawing a circular glow around the luminous body.
  static const _mistSide = 29;
  static const _mistCount = _mistSide * _mistSide;
  static final _mistGeometry = Float32List(_mistCount * 2);
  static final _mistR = Float32List(_mistCount);
  static final _mistA = Float32List(_mistCount);
  static final _mistIndices = _makeMist();
  final _mistBack = Int32List(_mistCount), _mistFront = Int32List(_mistCount);

  static Uint16List _makeMist() {
    final triangles = Uint16List((_mistSide - 1) * (_mistSide - 1) * 6);
    var n = 0;
    for (var iy = 0; iy < _mistSide; iy++) {
      for (var ix = 0; ix < _mistSide; ix++) {
        final i = iy * _mistSide + ix;
        final x = 40 * ix / (_mistSide - 1) - 20;
        final y = 40 * iy / (_mistSide - 1) - 20;
        _mistGeometry[2 * i] = x;
        _mistGeometry[2 * i + 1] = y;
        _mistR[i] = math.sqrt(x * x + y * y);
        _mistA[i] = math.atan2(y, x);
        if (ix < _mistSide - 1 && iy < _mistSide - 1) {
          triangles[n++] = i;
          triangles[n++] = i + 1;
          triangles[n++] = i + _mistSide;
          triangles[n++] = i + 1;
          triangles[n++] = i + _mistSide + 1;
          triangles[n++] = i + _mistSide;
        }
      }
    }
    return triangles;
  }

  double _smooth(double v) {
    final a = v.clamp(0.0, 1.0);
    return a * a * (3 - 2 * a);
  }

  void _cloud(double time) {
    if (_mistIndices.isEmpty) return;
    final rgb = _mistColor & 0x00ffffff;
    final pearl = _fabric.first & 0x00ffffff;
    // Initialized once together, not regenerated per frame.
    for (var i = 0; i < _mistCount; i++) {
      final a = _mistA[i], r = _mistR[i];
      if (r >= 19 || r < 3) {
        _mistBack[i] = 0;
        _mistFront[i] = 0;
        continue;
      }
      final x = _mistGeometry[2 * i], y = _mistGeometry[2 * i + 1];
      final turbulence =
          .61 * math.sin(.36 * x + .28 * y + time + 2.2 * math.cos(a - time)) +
          .29 *
              math.sin(
                .61 * x - .45 * y - time + 1.4 * math.cos(3 * a + time),
              ) +
          .14 * math.sin(.96 * x + .77 * y + time * 2);
      final spiral = 3 * a + .51 * r - time + 1.7 * turbulence;
      final crest = .5 + .5 * math.cos(spiral);
      final radius =
          11.6 + 2.8 * math.sin(2 * a - time) + 1.4 * math.sin(5 * a + time);
      final outer = _smooth((19 - r) / 3.6);
      final support = _smooth(1 - (r - radius).abs() / 6.6);
      final clouds = _smooth((.48 + .38 * crest + .38 * turbulence));
      final presence = support * outer * clouds;
      final depth = .5 + .5 * math.sin(a + .8 * r / 11 + time + turbulence);
      final lighting = (_smooth((turbulence + .30) * 1.1));
      _mistBack[i] = ((presence * (1 - depth) * 128).round() << 24) | rgb;
      _mistFront[i] =
          ((presence * depth * (60 + 96 * lighting)).round() << 24) | pearl;
    }
  }

  void _drawMist(Canvas canvas, Int32List colors) {
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _mistGeometry,
      colors: colors,
      indices: _mistIndices,
    );
    canvas.drawVertices(
      mesh,
      BlendMode.modulate,
      _paint
        ..shader = null
        ..color = Colors.white,
    );
    mesh.dispose();
  }

  static Uint16List _makeIndices() {
    final result = Uint16List(_folds * _steps * (_lanes - 1) * 6);
    var n = 0;
    for (var f = 0; f < _folds; f++) {
      for (var i = 0; i < _steps; i++) {
        for (var j = 0; j < _lanes - 1; j++) {
          final a = (f * (_steps + 1) + i) * _lanes + j, b = a + _lanes;
          result[n++] = a;
          result[n++] = b;
          result[n++] = a + 1;
          result[n++] = b;
          result[n++] = b + 1;
          result[n++] = a + 1;
        }
      }
    }
    return result;
  }

  void _shape(double time) {
    var v = 0;
    for (var f = 0; f < _folds; f++) {
      final wind = time + f * 1.93;
      final pivot = .78 * math.sin(wind) + f * 1.63;
      // Tilt each sheet differently, like a twisting updraft rather than
      // concentric rings on a single orbital plane.
      final tilt = .32 + (f - 1) * .72 + .18 * math.sin(wind);
      final ca = math.cos(tilt), sa = math.sin(tilt);
      for (var i = 0; i <= _steps; i++) {
        final u = i / _steps, tip = _tips[i];
        // An open wake, with billows rising out of the plane of the seed.
        // Centre-line position and tangent share the same periodic parameters.
        final a = pivot + u * 2.72;
        final knot = 2.0 * a - wind, eddy = 3.0 * a + wind;
        final r = 10.2 + 3.25 * math.sin(knot) + 2.1 * math.cos(eddy) + 2.5 * u;
        final dr = 6.5 * math.cos(knot) - 6.3 * math.sin(eddy) + 2.5 / 2.72;
        final cs = math.cos(a), sn = math.sin(a);
        final z = math.sin(a + .38 * f + .58 * math.sin(wind));
        final drift = math.sin(1.7 * u * math.pi + wind);
        final x = cs * r + .95 * drift;
        final pitch = f == 1 ? .43 : .86;
        final y =
            sn * r * pitch - 5.0 * z + 1.35 * math.sin(eddy) - .65 * drift;
        final dx = dr * cs - r * sn,
            dy =
                (dr * sn + r * cs) * pitch -
                5.0 * math.cos(a + .38 * f + .58 * math.sin(wind)) +
                4.05 * math.cos(eddy);
        final length = math.max(.01, math.sqrt(dx * dx + dy * dy));
        final nx = -dy / length, ny = dx / length;
        final swelling = .5 + .5 * math.sin(knot + .76 * math.cos(eddy));
        final width = (1.7 + 4.5 * swelling) * tip;
        final front = (.5 + 2.3 * z).clamp(0.0, 1.0);
        for (var j = 0; j < _lanes; j++, v++) {
          final lane = (j - 4) / 4;
          final curl = lane * lane * math.sin(eddy + lane * 2.8);
          final radius = width * (lane * (1 + .26 * lane) + .36 * curl);
          final px = x + radius * nx - .67 * width * curl * ny;
          final py = y + radius * ny + .67 * width * curl * nx;
          _xy[2 * v] = ca * px - sa * py;
          _xy[2 * v + 1] = sa * px + ca * py;
          final fray = _smooth(
            .55 +
                .40 * math.sin(eddy * 2 + lane * 4 + wind) +
                .17 * math.cos(knot * 3 + lane * 6),
          );
          final lum =
              _density[j] * tip * (.42 + .58 * swelling) * (.28 + .72 * fray);
          final rgb =
              _fabric[j <= 2
                  ? 0
                  : j <= 4
                  ? 1
                  : 2] &
              0x00ffffff;
          _behind[v] = ((lum * (1 - front) * 122).round() << 24) | rgb;
          _ahead[v] = ((lum * front * 172).round() << 24) | rgb;
        }
      }
    }
  }

  void _veil(Canvas canvas, Int32List colors) {
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _xy,
      colors: colors,
      indices: _indices,
    );
    canvas.drawVertices(
      mesh,
      BlendMode.modulate,
      _paint
        ..shader = null
        ..color = Colors.white,
    );
    mesh.dispose();
  }

  void paint(Canvas canvas, double phase) {
    final time = phase * _tau;
    _shape(time);
    _cloud(time);
    _drawMist(canvas, _mistBack);
    _veil(canvas, _behind);
    canvas.save();
    canvas.translate(.65 * math.sin(time), .65 * math.cos(time));
    canvas.drawCircle(Offset.zero, 11, _paint..shader = _body);
    canvas.translate(-2.8 + 1.1 * math.sin(time), -3.4 + .9 * math.cos(time));
    canvas.drawCircle(Offset.zero, 6, _paint..shader = _innerLight);
    canvas.restore();
    _drawMist(canvas, _mistFront);
    _veil(canvas, _ahead);
  }
}

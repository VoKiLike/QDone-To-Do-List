import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The Specter is a glassy seed carried by three folds of vapour. No noise
/// texture, simulation, backdrop filter or offscreen layer. Logical box: 40².
class SpecterOrbInk {
  SpecterOrbInk(Color ink, Color accent) {
    final pearl = Color.lerp(ink, Colors.white, .85)!;
    final silk = Color.lerp(accent, Colors.white, .47)!;
    final shadow = Color.lerp(ink, const Color(0xff171822), .82)!;
    _fabric = [pearl.toARGB32(), silk.toARGB32(), ink.toARGB32()];
    _aura = ui.Gradient.radial(
      Offset.zero,
      18.5,
      [
        accent.withValues(alpha: .36),
        ink.withValues(alpha: .15),
        ink.withValues(alpha: 0),
      ],
      const [0, .56, 1],
    );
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

  static const _steps = 32, _lanes = 9, _folds = 3;
  static const _count = (_steps + 1) * _lanes * _folds;
  static const _tau = 2 * math.pi;
  static const _density = [0.0, .12, .44, .22, .72, .36, .12, .21, 0.0];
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
  late final ui.Shader _aura, _body, _innerLight;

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
      final pivot = .65 * math.sin(wind) + f * 2.08;
      // Tilt each sheet differently, like a twisting updraft rather than
      // concentric rings on a single orbital plane.
      final tilt = .32 + (f - 1) * .79 + .18 * math.sin(wind);
      final ca = math.cos(tilt), sa = math.sin(tilt);
      for (var i = 0; i <= _steps; i++) {
        final u = i / _steps, tip = _tips[i];
        // An open wake, with billows rising out of the plane of the seed.
        // Centre-line position and tangent share the same periodic parameters.
        final a = pivot + u * 4.43;
        final knot = 2.0 * a - wind, eddy = 3.0 * a + wind;
        final r =
            11.4 + 2.35 * math.sin(knot) + 1.55 * math.cos(eddy) + 1.9 * u;
        final dr = 4.7 * math.cos(knot) - 4.65 * math.sin(eddy) + 1.9 / 4.43;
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
          final lum = _density[j] * tip * (.58 + .42 * swelling);
          final rgb =
              _fabric[j <= 2
                  ? 0
                  : j <= 4
                  ? 1
                  : 2] &
              0x00ffffff;
          _behind[v] = ((lum * (1 - front) * 195).round() << 24) | rgb;
          _ahead[v] = ((lum * front * 254).round() << 24) | rgb;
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
    canvas.drawCircle(Offset.zero, 18.5, _paint..shader = _aura);
    _veil(canvas, _behind);
    canvas.save();
    canvas.translate(.65 * math.sin(time), .65 * math.cos(time));
    canvas.drawCircle(Offset.zero, 11, _paint..shader = _body);
    canvas.translate(-2.8 + 1.1 * math.sin(time), -3.4 + .9 * math.cos(time));
    canvas.drawCircle(Offset.zero, 6, _paint..shader = _innerLight);
    canvas.restore();
    _veil(canvas, _ahead);
  }
}

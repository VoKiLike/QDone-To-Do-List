import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/presentation/specter_orb_ink.dart';

Future<Uint8List> frame(SpecterOrbInk painter, double phase) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..translate(48, 48)
    ..scale(2);
  painter.paint(canvas, phase);
  final picture = recorder.endRecording();
  final image = await picture.toImage(96, 96);
  try {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return Uint8List.fromList(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  test(
    'Specter loops without a flash, with transparent margins and theme ink',
    () async {
      final dark = SpecterOrbInk(Colors.indigo, Colors.teal);
      final a = await frame(dark, 0),
          b = await frame(dark, .125),
          end = await frame(dark, 1),
          mono = await frame(SpecterOrbInk(Colors.black, Colors.grey), 0);
      int delta(List<int> x, List<int> y) {
        var total = 0;
        for (var i = 0; i < x.length; i++) {
          total += (x[i] - y[i]).abs();
        }
        return total;
      }

      expect(delta(a, b), greaterThan(25000));
      expect(delta(a, mono), greaterThan(25000));
      expect(delta(a, end), lessThan(1500));
      for (final image in [a, b, end, mono]) {
        expect(image[(48 * 96 + 48) * 4 + 3], greaterThan(245));
        for (final edge in [0, 95, 96 * 95, 96 * 96 - 1]) {
          expect(image[edge * 4 + 3], 0);
        }
      }
    },
  );
}

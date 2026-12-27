import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/presentation/specter_orb_ink.dart';

Future<Uint8List> frame(
  SpecterOrbInk painter,
  double phase, {
  String? previewPath,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..translate(48, 48)
    ..scale(2);
  painter.paint(canvas, phase);
  final picture = recorder.endRecording();
  final image = await picture.toImage(96, 96);
  try {
    if (previewPath != null) {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File(previewPath).writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    }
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

      final previewDir = Platform.environment['QDONE_MOTION_PREVIEWS'];
      if (previewDir != null) {
        Directory(previewDir).createSync(recursive: true);
        for (final i in [0, 1, 2, 3]) {
          await frame(
            dark,
            i / 4,
            previewPath: '$previewDir/specter-ink-dark-$i.png',
          );
          await frame(
            SpecterOrbInk(Colors.black, Colors.grey),
            i / 4,
            previewPath: '$previewDir/specter-ink-mono-$i.png',
          );
        }
      }
      // Edges have no solid plate and fade fully before the padding.
      for (final image in [a, b, end, mono]) {
        for (var i = 0; i < 96; i++) {
          for (final edge in [
            5 * 96 + i,
            90 * 96 + i,
            96 * i + 5,
            96 * i + 90,
          ]) {
            expect(image[edge * 4 + 3], lessThan(12));
          }
        }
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

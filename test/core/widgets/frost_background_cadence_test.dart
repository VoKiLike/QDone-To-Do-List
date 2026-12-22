import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';
import 'package:qdone/core/widgets/liquid_background.dart';

void main() {
  for (final hz in [60, 120, 140]) {
    for (final frost in [false, true]) {
      testWidgets(
        '$hz Hz; Frost=$frost: count decorative invalidations independently',
        (tester) async {
          late ValueNotifier<double> foreground;
          await tester.pumpWidget(
            MaterialApp(
              home: LiquidBackground(
                limitDecorativeMotion: frost,
                child: AmbientLayer(
                  builder: (_, phase) {
                    foreground = phase;
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
          final painter = tester
              .widget<CustomPaint>(find.byKey(const ValueKey('ambient-grid')))
              .painter!;
          var backgroundSamples = 0, foregroundSamples = 0;
          void bg() => backgroundSamples++;
          void fg() => foregroundSamples++;
          painter.addListener(bg);
          foreground.addListener(fg);
          var previous = 0;
          for (var i = 1; i <= hz; i++) {
            final next = (1000000 * i / hz).round();
            await tester.pump(Duration(microseconds: next - previous));
            previous = next;
          }
          expect(backgroundSamples, frost ? 30 : hz);
          expect(foregroundSamples, hz);
          painter.removeListener(bg);
          foreground.removeListener(fg);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}

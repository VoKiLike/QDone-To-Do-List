import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';

void main() {
  testWidgets(
    'ambient paint advances without rebuilding content; hidden, reduced and background motion stop',
    (tester) async {
      final active = ValueNotifier(true), reduced = ValueNotifier(false);
      late ValueNotifier<double> phase;
      var builds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: Listenable.merge([active, reduced]),
            builder: (context, _) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduced.value),
              child: TickerMode(
                enabled: active.value,
                child: AmbientLayer(
                  builder: (_, p) {
                    builds++;
                    phase = p;
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final firstBuilds = builds;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final frame = phase.value;
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        phase.value,
        greaterThan(frame),
        reason: 'No 67ms timer quantization',
      );
      await tester.pump(const Duration(milliseconds: 140));
      expect(phase.value, greaterThan(0));
      expect(
        builds,
        firstBuilds,
        reason: 'phase is for the painter, not for layout',
      );
      active.value = false;
      await tester.pump();
      var value = phase.value;
      await tester.pump(const Duration(seconds: 1));
      expect(phase.value, value);
      active.value = true;
      reduced.value = true;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(phase.value, value);
      reduced.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(phase.value, isNot(value));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      value = phase.value;
      await tester.pump(const Duration(seconds: 1));
      expect(phase.value, value);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(phase.value, isNot(value));
      await tester.pumpWidget(const SizedBox.shrink());
      active.dispose();
      reduced.dispose();
    },
  );
}

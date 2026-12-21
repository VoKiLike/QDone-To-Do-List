import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/widgets/qdone_close_button.dart';

void main() {
  testWidgets('Close highlights while held, cancels cleanly, and taps once', (
    tester,
  ) async {
    var taps = 0;
    var enabled = true;
    late StateSetter refresh;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: StatefulBuilder(
              builder: (context, setState) {
                refresh = setState;
                return QDoneCloseButton(
                  onPressed: enabled ? () => taps++ : null,
                );
              },
            ),
          ),
        ),
      ),
    );
    final button = find.byType(IconButton);
    final background = find
        .descendant(
          of: find.byType(QDoneCloseButton),
          matching: find.byType(AnimatedContainer),
        )
        .first;
    double glowAlpha() {
      final glow = tester.widget<AnimatedContainer>(background);
      return (glow.decoration! as BoxDecoration).boxShadow!.single.color.a;
    }

    expect(glowAlpha(), 0);
    final held = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 220));
    expect(glowAlpha(), greaterThan(0));
    expect(taps, 0);
    await held.cancel();
    await tester.pumpAndSettle();
    expect(glowAlpha(), 0);
    expect(taps, 0);
    await tester.tap(button);
    expect(taps, 1);

    final heldWhenDisabled = await tester.startGesture(
      tester.getCenter(button),
    );
    await tester.pump();
    expect(glowAlpha(), greaterThan(0));
    refresh(() => enabled = false);
    await tester.pumpAndSettle();
    expect(glowAlpha(), 0);
    expect(tester.takeException(), isNull);
    await heldWhenDisabled.cancel();
  });
}

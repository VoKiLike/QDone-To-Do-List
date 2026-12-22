import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/widgets/qdone_tap_feedback.dart';

void main() {
  testWidgets(
    'down gives immediate feedback, hold does not commit, release confirms once',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _TestApp(
          child: QDoneTapFeedback(
            onTap: () => taps++,
            builder: (context, tapped) => Container(
              key: const Key('surface'),
              width: 80,
              height: 48,
              color: tapped ? Colors.cyan : Colors.blue,
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('surface'))),
      );
      await tester.pump();
      expect(_surfaceColor(tester), Colors.cyan);
      await tester.pump(const Duration(milliseconds: 300));

      expect(taps, 0);
      expect(_surfaceColor(tester), Colors.cyan);

      await gesture.up();
      await tester.pump();

      expect(taps, 1);
      expect(_surfaceColor(tester), Colors.cyan);

      await tester.pump(const Duration(milliseconds: 199));
      expect(_surfaceColor(tester), Colors.cyan);

      await tester.pump(const Duration(milliseconds: 2));
      expect(_surfaceColor(tester), Colors.blue);
    },
  );

  testWidgets('rapid taps restart the feedback timer', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _TestApp(
        child: QDoneTapFeedback(
          onTap: () => taps++,
          builder: (context, tapped) => Container(
            key: const Key('surface'),
            width: 80,
            height: 48,
            color: tapped ? Colors.cyan : Colors.blue,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('surface')));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.byKey(const Key('surface')));
    await tester.pump(const Duration(milliseconds: 100));

    expect(taps, 2);
    expect(_surfaceColor(tester), Colors.cyan);

    await tester.pump(const Duration(milliseconds: 101));
    expect(_surfaceColor(tester), Colors.blue);
  });

  testWidgets('dragging a scrolling row cancels ink without executing', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _TestApp(
        child: ListView(
          children: [
            QDoneTapFeedback(
              onTap: () => taps++,
              builder: (_, held) => Container(
                key: const Key('surface'),
                height: 96,
                color: held ? Colors.cyan : Colors.blue,
              ),
            ),
            const SizedBox(height: 1400),
          ],
        ),
      ),
    );
    final p = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('surface'))),
    );
    await tester.pump();
    expect(_surfaceColor(tester), Colors.cyan);
    await p.moveBy(const Offset(0, -28));
    await tester.pump();
    expect(_surfaceColor(tester), Colors.blue);
    await p.up();
    await tester.pumpAndSettle();
    expect(taps, 0);
  });

  testWidgets('mouse hover and keyboard focus are visible without activation', (
    tester,
  ) async {
    var taps = 0;
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(
      _TestApp(
        child: QDoneTapFeedback(
          focusNode: node,
          hoverColor: Colors.orange,
          focusColor: Colors.blue,
          onTap: () => taps++,
          builder: (_, _) =>
              const SizedBox(width: 84, height: 48, child: Text('Today')),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('Today')));
    await tester.pump();
    final foreground = find.descendant(
      of: find.byType(QDoneTapFeedback),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.position == DecorationPosition.foreground &&
            w.decoration is ShapeDecoration,
      ),
    );
    ShapeDecoration decoration() =>
        tester.widget<DecoratedBox>(foreground).decoration as ShapeDecoration;
    expect(decoration().color, Colors.orange);
    expect(taps, 0);
    await mouse.removePointer();
    node.requestFocus();
    await tester.pump();
    expect((decoration().shape as OutlinedBorder).side.color, Colors.blue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 240));
    expect(taps, 1);
  });

  testWidgets('disabled feedback ignores taps', (tester) async {
    await tester.pumpWidget(
      _TestApp(
        child: QDoneTapFeedback(
          onTap: null,
          builder: (context, tapped) => Container(
            key: const Key('surface'),
            width: 80,
            height: 48,
            color: tapped ? Colors.cyan : Colors.blue,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('surface')));
    await tester.pump(const Duration(milliseconds: 250));

    expect(_surfaceColor(tester), Colors.blue);
  });

  testWidgets('material wrapper invokes only the outer callback', (
    tester,
  ) async {
    var outerTaps = 0;
    var innerTaps = 0;
    await tester.pumpWidget(
      _TestApp(
        child: QDoneMaterialTapFeedback(
          onTap: () => outerTaps++,
          semanticLabel: 'Action',
          child: FilledButton(
            onPressed: () => innerTaps++,
            child: const Text('Action'),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(QDoneMaterialTapFeedback));
    await tester.pump();

    expect(outerTaps, 1);
    expect(innerTaps, 0);
  });
}

Color? _surfaceColor(WidgetTester tester) {
  return tester.widget<Container>(find.byKey(const Key('surface'))).color;
}

class _TestApp extends StatelessWidget {
  const _TestApp({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );
  }
}

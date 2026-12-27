import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/widgets/qdone_route_masthead.dart';
import 'package:qdone/core/widgets/qdone_feathered_glass.dart';

void main() {
  testWidgets(
    'measured status/header remains pinned; one blur only on overlap; strip preserves actual pixels',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 28);
      addTearDown(tester.view.reset);
      final frame = GlobalKey(), row = GlobalKey();
      final list = ScrollController();
      addTearDown(list.dispose);
      int bodyBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: RepaintBoundary(
              key: frame,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const _StripeField(),
                  QDoneRouteMasthead(
                    header: SizedBox(key: row, height: 50),
                    body: (_, top) {
                      bodyBuilds++;
                      return ListView(
                        controller: list,
                        padding: EdgeInsets.only(top: top),
                        children: const [
                          SizedBox(height: 1500, child: _StripeField()),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final rect = tester.getRect(find.byKey(row));
      expect(rect.top, 32);
      final coat = find.byKey(const ValueKey('route-masthead-feather'));
      Finder filters() =>
          find.descendant(of: coat, matching: find.byType(BackdropFilter));
      expect(filters(), findsNothing);
      Future<List<int>> contrast() async {
        final result = await tester.runAsync(() async {
          final box =
              frame.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final img = await box.toImage();
          try {
            final bytes = (await img.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            // Each stripe is 4dp (light or dark), identical background above and below the list.
            return [
              for (var y = 0; y < 180; y++)
                (bytes.getUint8(4 * (y * img.width + 101)) -
                        bytes.getUint8(4 * (y * img.width + 105)))
                    .abs(),
            ];
          } finally {
            img.dispose();
          }
        });
        return result!;
      }

      final rest = await contrast();
      expect(
        rest[10],
        greaterThan(140),
        reason: 'tint coat cannot erase the underlying pixels',
      );
      final afterLayout = bodyBuilds;
      for (final offset in [100.0, 130.0, 180.0]) {
        list.jumpTo(offset);
        await tester.pump();
        await tester.pump();
        expect(tester.getRect(find.byKey(row)), rect);
        expect(filters(), findsOneWidget);
      }
      expect(
        bodyBuilds,
        afterLayout,
        reason: 'threshold affects glass, not rows',
      );
      final moved = await contrast();
      final edge = tester.getRect(coat).bottom.round();
      expect(moved[10], lessThan(15));
      expect(moved[edge], greaterThan(220));
      int maxStep = 0;
      for (var y = edge - 42; y < edge + 2; y++) {
        final step = (moved[y] - moved[y + 1]).abs();
        if (step > maxStep) maxStep = step;
      }
      expect(
        maxStep,
        lessThan(22),
        reason:
            'the real sampled backdrop tapers continuously; no second layer boundary',
      );
      list.jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(filters(), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'reduced motion uses tint only; accessible contrast is independent of underlying rows',
    (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pumpWidget(
        const MaterialApp(
          home: QDoneFeatheredGlass(
            edge: AxisDirection.down,
            feather: 40,
            tint: Colors.indigo,
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await t.pump();
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ColoredBox), findsWidgets);
    },
  );
}

class _StripeField extends StatelessWidget {
  const _StripeField();
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _StripePaint());
}

class _StripePaint extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final paint = Paint()..color = Colors.black;
    for (double x = 0; x < size.width; x += 8) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 4, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_StripePaint old) => false;
}

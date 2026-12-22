import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/modal_glass_surface.dart';
import 'package:qdone/core/widgets/neon_controls.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

void main() {
  test(
    'the asymmetrical shoulder matches hero dimensions and mirrors in RTL',
    () {
      const rect = Rect.fromLTWH(1.2, 1.2, 145.6, 59.6);
      final ltr = QDoneShape.path(rect, radius: 17, cut: 20);
      final rtl = QDoneShape.path(
        rect,
        radius: 17,
        cut: 20,
        textDirection: TextDirection.rtl,
      );
      for (final bounds in [ltr.getBounds(), rtl.getBounds()]) {
        expect(bounds.left, closeTo(rect.left, .001));
        expect(bounds.top, closeTo(rect.top, .001));
        expect(bounds.right, closeTo(rect.right, .001));
        expect(bounds.bottom, closeTo(rect.bottom, .001));
      }
      expect(
        QDoneShape.path(rect, angular: true).contains(rect.center),
        isTrue,
      );
      expect(ltr.contains(const Offset(141, 6)), isFalse);
      expect(ltr.contains(const Offset(12, 6)), isTrue);
      expect(rtl.contains(const Offset(141, 6)), isTrue);
      expect(rtl.contains(const Offset(12, 6)), isFalse);
      final small = QDoneShape.path(
        const Rect.fromLTWH(4, 4, 19, 14),
        radius: 24,
        cut: 31,
      );
      expect(small.getBounds(), const Rect.fromLTWH(4, 4, 19, 14));
      expect(small.contains(const Offset(10, 9)), isTrue);
    },
  );

  test(
    'the monochrome bevel has the same rounded shoulder as the original create key',
    () {
      // The independently painted first release of the main action. Compare the
      // shoulder's silhouette, not just the border type or its bounding box.
      const rect = Rect.fromLTWH(1.2, 1.2, 145.6, 59.6);
      final l = rect.left, t = rect.top, r = rect.right, b = rect.bottom;
      final original = Path()
        ..moveTo(18, t)
        ..lineTo(r - 20, t)
        ..quadraticBezierTo(r - 16, t, r - 13, 4)
        ..lineTo(r - 3.5, 13.4)
        ..quadraticBezierTo(r, 17, r, 21)
        ..lineTo(r, b - 17)
        ..quadraticBezierTo(r, b, r - 17, b)
        ..lineTo(18, b)
        ..quadraticBezierTo(l, b, l, b - 17)
        ..lineTo(l, 18)
        ..quadraticBezierTo(l, t, 18, t)
        ..close();
      for (final angular in [false, true]) {
        final current = QDoneShape.path(
          rect,
          radius: 17,
          cut: 20,
          angular: angular,
        );
        final mirror = QDoneShape.path(
          rect,
          radius: 17,
          cut: 20,
          angular: angular,
          textDirection: TextDirection.rtl,
        );
        var differences = 0;
        for (var y = .37; y < 22; y += .75) {
          for (var x = r - 22.17; x < r; x += .75) {
            final p = Offset(x, y);
            final want = original.contains(p);
            if (current.contains(p) != want ||
                mirror.contains(Offset(l + r - x, y)) != want) {
              differences++;
            }
          }
        }
        expect(differences, 0);
        // A hard 20dp chamfer omits this pixel (14.5 + 2.4 < 20).
        expect(current.contains(Offset(r - 14.5, t + 2.4)), isTrue);
      }
      final mono = QDoneShape.path(rect, radius: 17, cut: 20, angular: true);
      expect(mono.contains(Offset(l + 2, t + 2)), isTrue);
      expect(original.contains(Offset(l + 2, t + 2)), isFalse);
    },
  );

  test('borders stay inside their bounds and tiny controls never invert', () {
    for (final angular in [false, true]) {
      for (final rect in [
        const Rect.fromLTWH(10, -5, .5, 1.5),
        const Rect.fromLTWH(10, -5, 19, 14),
        const Rect.fromLTWH(10, -5, 800, 140),
      ]) {
        final shape = QDoneShape(
          radius: 24,
          cut: 50,
          angular: angular,
          side: const BorderSide(width: 2),
        );
        final outer = shape.getOuterPath(rect);
        expect(outer.getBounds(), rect);
        expect(outer.contains(rect.center), isTrue);
        final inner = shape.getInnerPath(rect);
        if (rect.shortestSide <= 4) {
          expect(inner.computeMetrics(), isEmpty);
        } else {
          expect(inner.getBounds(), rect.deflate(2));
          expect(inner.contains(rect.center), isTrue);
          for (final metric in inner.computeMetrics()) {
            for (var i = 0; i < 80; i++) {
              final pt = metric
                  .getTangentForOffset(metric.length * i / 80)!
                  .position;
              expect(outer.contains(pt), isTrue);
            }
          }
        }
      }
    }
  });

  testWidgets('classic and utility shapes retain their native outline', (
    tester,
  ) async {
    const childKey = ValueKey('context');
    for (final style in InterfaceStyle.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(style),
          home: const SizedBox(key: childKey),
        ),
      );
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byKey(childKey));
      const circle = BoxDecoration(shape: BoxShape.circle, color: Colors.blue);
      expect(QDoneShape.surface(ctx, circle), same(circle));
      const striped = BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white)),
      );
      expect(QDoneShape.surface(ctx, striped), same(striped));
      const bg = BoxDecoration(color: Colors.grey);
      if (style == InterfaceStyle.classic) {
        expect(QDoneShape.surface(ctx, bg), same(bg));
        expect(
          QDoneShape.adapt(ctx, monochrome: const BeveledRectangleBorder()),
          isA<RoundedRectangleBorder>(),
        );
      } else {
        expect(
          QDoneShape.adapt(ctx, monochrome: const CircleBorder()),
          isA<CircleBorder>(),
        );
      }
    }
  });

  testWidgets('monochrome modal rim uses the softened hero shoulder', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: ModalGlassSurface(child: SizedBox(width: 280, height: 88)),
        ),
      ),
    );
    final clipper =
        tester
                .widget<ClipPath>(
                  find.descendant(
                    of: find.byType(ModalGlassSurface),
                    matching: find.byType(ClipPath),
                  ),
                )
                .clipper
            as ShapeBorderClipper;
    expect(
      clipper.shape,
      isA<QDoneShape>().having(
        (s) => s.angular,
        'compact monochrome corners',
        true,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  for (final (name, theme, angular) in [
    ('QBiX', AppTheme.light(), true),
    ('Graphite', AppTheme.dark(), false),
    ('Indigo', AppTheme.indigo(), false),
    ('Turquoise', AppTheme.turquoise(), false),
  ]) {
    testWidgets('$name: hero shoulder on existing panels, buttons and chips', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var pressed = 0;
      final panel = find.byKey(const ValueKey('geometry-panel'));
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: GlassPanel(
              key: const ValueKey('geometry-panel'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NeonActionButton(
                    onPressed: () => pressed++,
                    label: const Text('Подтвердить'),
                  ),
                  ChoiceChip(
                    label: const Text('Продолжить'),
                    selected: true,
                    onSelected: (_) => pressed++,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final decoration = tester
          .widget<DecoratedBox>(
            find
                .descendant(of: panel, matching: find.byType(DecoratedBox))
                .first,
          )
          .decoration;
      expect(
        (decoration as ShapeDecoration).shape,
        isA<QDoneShape>().having((s) => s.angular, 'monochrome', angular),
      );
      final geometryContext = tester.element(panel);
      final gradient = QDoneShape.surface(
        geometryContext,
        const BoxDecoration(
          color: Color(0xFF010203),
          gradient: LinearGradient(
            colors: [Color(0xFF6495ED), Color(0xFF088F8F)],
          ),
        ),
      );
      expect(gradient, isA<ShapeDecoration>());
      if (gradient is ShapeDecoration) {
        expect(gradient.color, isNull);
        expect(gradient.gradient, isNotNull);
      }
      final context = tester.element(panel);
      expect(QDoneShape.isAngular(context), angular);
      expect(theme.chipTheme.shape, isA<QDoneShape>());
      expect((theme.chipTheme.shape as QDoneShape).angular, angular);
      await tester.tap(find.text('Подтвердить'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(pressed, 1);
      expect(tester.takeException(), isNull);
    });
  }
}

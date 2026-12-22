import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_shape.dart';
import 'package:qdone/core/widgets/glass_panel.dart';
import 'package:qdone/core/widgets/modal_glass_surface.dart';
import 'package:qdone/core/widgets/neon_controls.dart';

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

  testWidgets('monochrome modal rim uses a true chamfer', (tester) async {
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
    expect(clipper.shape, isA<BeveledRectangleBorder>());
    expect(tester.takeException(), isNull);
  });

  for (final (name, theme, angular) in [
    ('QBiX', AppTheme.light(), true),
    ('Graphite', AppTheme.dark(), false),
    ('Indigo', AppTheme.indigo(), false),
    ('Turquoise', AppTheme.turquoise(), false),
  ]) {
    testWidgets(
      '$name: legacy QBiX or rounded shoulder on existing interactive surfaces',
      (tester) async {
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
          angular ? isA<BeveledRectangleBorder>() : isA<QDoneShape>(),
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
        expect(
          gradient,
          angular ? isA<BoxDecoration>() : isA<ShapeDecoration>(),
        );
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
      },
    );
  }
}

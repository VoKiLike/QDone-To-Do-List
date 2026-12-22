import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/tasks/domain/entities/task_enums.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_controls.dart';

void main() {
  testWidgets(
    'priority rail has three color stops and a readable current value in every palette',
    (tester) async {
      for (final theme in [
        AppTheme.light(),
        AppTheme.dark(),
        AppTheme.indigo(),
        AppTheme.turquoise(),
      ]) {
        var value = TaskPriority.low;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, set) => TaskFormScale<TaskPriority>(
                  label: 'Приоритет',
                  value: value,
                  values: TaskPriority.values,
                  itemLabel: (v) => v.label,
                  onChanged: (v) => set(() => value = v),
                ),
              ),
            ),
          ),
        );
        final scale = find.byKey(const ValueKey('scale-Приоритет'));
        expect(find.text('Низкий'), findsOneWidget);
        final gradients = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .map((d) => d.gradient)
            .whereType<LinearGradient>();
        expect(gradients.any((g) => g.colors.toSet().length == 3), isTrue);
        final bounds = tester.getRect(scale);
        await tester.tapAt(bounds.center);
        await tester.pumpAndSettle();
        expect(value, TaskPriority.medium);
        expect(find.text('Средний'), findsOneWidget);
        await tester.tapAt(Offset(bounds.right - 20, bounds.center.dy));
        await tester.pumpAndSettle();
        expect(value, TaskPriority.high);
        expect(find.text('Высокий'), findsOneWidget);
      }
    },
  );
  testWidgets('monochrome rail paints a mirrored shoulder at the thumb scale', (
    tester,
  ) async {
    final frame = GlobalKey();
    Future<List<int>> topCorners(TextDirection direction) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Directionality(
              textDirection: direction,
              child: RepaintBoundary(
                key: frame,
                child: TaskFormScale<TaskPriority>(
                  label: 'Приоритет',
                  value: TaskPriority.medium,
                  values: TaskPriority.values,
                  itemLabel: (value) => value.label,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scale = find.byKey(const ValueKey('scale-Приоритет'));
      final center =
          tester.getCenter(scale) - tester.getTopLeft(find.byKey(frame));
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      // The untouched middle stop has a 16×20dp thumb. Only its trailing
      // shoulder drops away; sample identically positioned pixels in LTR/RTL.
      return (await tester.runAsync(() async {
        const dpr = 4;
        final image = await boundary.toImage(pixelRatio: dpr.toDouble());
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final y = (dpr * (center.dy - 8.5)).floor();
          int alpha(double dx) {
            final x = (dpr * (center.dx + dx)).floor();
            return data.getUint8(4 * (y * image.width + x) + 3);
          }

          return [alpha(-6.5), alpha(6.5)];
        } finally {
          image.dispose();
        }
      }))!;
    }

    final ltr = await topCorners(TextDirection.ltr);
    final rtl = await topCorners(TextDirection.rtl);
    expect(ltr[0], greaterThan(ltr[1] + 40));
    expect(rtl[1], greaterThan(rtl[0] + 40));
  });
}

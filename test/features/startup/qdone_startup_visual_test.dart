import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/widgets/qdone_brand_text.dart';
import 'package:qdone/features/startup/presentation/qdone_startup_visual.dart';

void main() {
  testWidgets('standard startup uses the active theme and branded logo', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.turquoise(),
        home: const QDoneStartupVisual(),
      ),
    );

    expect(
      find.byKey(const Key('qdone-startup-standard-logo')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('qdone-startup-custom-image')), findsNothing);

    final brand = tester.widget<QDoneBrandText>(find.byType(QDoneBrandText));
    expect(brand.color, QDoneThemeTokens.turquoise.foreground);
  });

  testWidgets('custom photo hides the logo and moves large brand to top left', (
    tester,
  ) async {
    final path = File('assets/images/qdone_startup_logo_white.png').absolute.path;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.indigo(),
        home: QDoneStartupVisual(
          customBackgroundPath: path,
          backgroundScale: const AlwaysStoppedAnimation<double>(1.06),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('qdone-startup-standard-logo')), findsNothing);
    expect(find.byKey(const Key('qdone-startup-custom-image')), findsOneWidget);
    expect(find.byKey(const Key('qdone-startup-custom-brand')), findsOneWidget);

    final brand = tester.widget<QDoneBrandText>(
      find.byKey(const Key('qdone-startup-custom-brand')),
    );
    expect(brand.fontSize, greaterThanOrEqualTo(48));
    expect(brand.color, Colors.white);

    final brandTopLeft = tester.getTopLeft(
      find.byKey(const Key('qdone-startup-custom-brand')),
    );
    expect(brandTopLeft.dx, lessThan(80));
    expect(brandTopLeft.dy, lessThan(100));
  });

  testWidgets('missing custom file falls back to standard startup', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const QDoneStartupVisual(
          customBackgroundPath: 'missing-qdone-background.jpg',
        ),
      ),
    );

    expect(
      find.byKey(const Key('qdone-startup-standard-logo')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('qdone-startup-custom-image')), findsNothing);
  });
}

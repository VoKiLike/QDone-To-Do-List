import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/widgets/ambient_phase.dart';
import 'package:qdone/core/widgets/liquid_background.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/domain/repositories/task_repository.dart';
import 'package:qdone/features/tasks/presentation/widgets/daily_pulse_card.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'QDoneText',
    )..addFont(rootBundle.load('assets/fonts/Onest-600.ttf'))).load();
  });
  testWidgets(
    'all three backgrounds are distinct at rest and in motion; reduced motion is still',
    (tester) async {
      final frames = <Uint8List>[];
      for (final style in AmbientBackgroundStyle.values) {
        final key = GlobalKey();
        await _pumpSurface(tester, key, style: style, reduced: false);
        expect(find.byKey(ValueKey('ambient-${style.name}')), findsOneWidget);
        final first = await _rgba(tester, key);
        frames.add(first);
        await tester.pump(const Duration(seconds: 3));
        final later = await _rgba(tester, key);
        final dir = Platform.environment['QDONE_MOTION_PREVIEWS'];
        if (dir != null) {
          await _save(tester, key, '$dir/background-${style.name}.png');
        }
        expect(
          _different(first, later),
          greaterThan(150),
          reason: '${style.name} moves',
        );
        await _pumpSurface(tester, key, style: style, reduced: true);
        final rest = await _rgba(tester, key);
        await tester.pump(const Duration(seconds: 3));
        expect(_different(rest, await _rgba(tester, key)), 0);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      for (var i = 0; i < frames.length; i++) {
        for (var j = i + 1; j < frames.length; j++) {
          expect(_different(frames[i], frames[j]), greaterThan(450));
        }
      }
    },
  );

  testWidgets(
    'classic and modern present one accessible plan with the same data but different paint',
    (tester) async {
      final summary = const TaskDailySummary(completed: 3, extraCompleted: 1);
      for (final style in InterfaceStyle.values) {
        final key = GlobalKey();
        await _pumpSurface(
          tester,
          key,
          style: AmbientBackgroundStyle.grid,
          interfaceStyle: style,
          reduced: true,
          summary: summary,
        );
        // Both styles fill the same 380dp host, minus its two 12dp gutters.
        expect(
          tester.getSize(find.byKey(const ValueKey('day-plan-hero'))).width,
          closeTo(356, .01),
        );
        expect(find.text('100%'), findsOneWidget);
        expect(find.text('+1 вне плана · 133% всего'), findsOneWidget);
        expect(
          find.byKey(
            ValueKey(
              style == InterfaceStyle.modern
                  ? 'day-route-ink'
                  : 'day-classic-ring',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        final dir = Platform.environment['QDONE_MOTION_PREVIEWS'];
        if (dir != null) {
          await _save(tester, key, '$dir/plan-${style.name}.png');
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets(
    'route relief stops even when its scrolled-away widget is kept alive',
    (tester) async {
      final scroll = ScrollController();
      late ValueNotifier<double> clock;
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            height: 200,
            child: ListView(
              controller: scroll,
              cacheExtent: 3000,
              children: [
                SizedBox(
                  height: 75,
                  child: AmbientLayer(
                    trackViewport: true,
                    builder: (_, v) {
                      clock = v;
                      return const SizedBox.expand();
                    },
                  ),
                ),
                const SizedBox(height: 2500),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 200));
      expect(clock.value, greaterThan(0));
      scroll.jumpTo(1100);
      await tester.pump();
      final offscreen = clock.value;
      await tester.pump(const Duration(seconds: 1));
      expect(clock.value, offscreen);
      scroll.jumpTo(0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 200));
      expect(clock.value, isNot(offscreen));
      await tester.pumpWidget(const SizedBox.shrink());
      scroll.dispose();
    },
  );
}

Future<void> _pumpSurface(
  WidgetTester tester,
  GlobalKey key, {
  required AmbientBackgroundStyle style,
  required bool reduced,
  InterfaceStyle interfaceStyle = InterfaceStyle.modern,
  TaskDailySummary? summary,
}) async {
  final theme = ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'QDoneText',
    extensions: [
      QDoneThemeTokens.indigo,
      QDoneAppearance(
        interfaceStyle: interfaceStyle,
        ambientBackgroundStyle: style,
      ),
    ],
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      themeAnimationDuration: Duration.zero,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: summary == null ? 240 : 380,
                height: summary == null ? 300 : 360,
                child: LiquidBackground(
                  child: summary == null
                      ? const SizedBox.expand()
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: DailyPulseCard(summary: summary),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

int _different(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]) count++;
  }
  return count;
}

Future<Uint8List> _rgba(
  WidgetTester tester,
  GlobalKey key,
) async => (await tester.runAsync(() async {
  final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await box.toImage();
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return Uint8List.fromList(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  } finally {
    image.dispose();
  }
}))!;

Future<void> _save(WidgetTester tester, GlobalKey key, String target) async {
  await tester.runAsync(() async {
    final box =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final f = File(target);
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

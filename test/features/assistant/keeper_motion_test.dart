import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/app/app_providers.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/widgets/interference_ribbons.dart';
import 'package:qdone/core/widgets/liquid_background.dart';
import 'package:qdone/features/assistant/presentation/keeper_thinking.dart';
import 'package:qdone/features/settings/data/settings_local_data_source.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'choose animation → persisted across new settings session; preview ends',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      Future<void> open() async {
        await t.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: const MaterialApp(
              home: Scaffold(body: KeeperMotionChooser()),
            ),
          ),
        );
        await t.pump();
      }

      await open();
      expect(
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'QBiX')).selected,
        true,
      );
      for (final m in [KeeperMotionStyle.specter, KeeperMotionStyle.dots]) {
        await t.tap(find.text(m.label));
        await t.pump();
        expect(find.byKey(ValueKey('keeper-motion-${m.name}')), findsOneWidget);
        await t.pump(const Duration(seconds: 3));
        await t.pump();
        expect(
          t
              .widget<KeeperThinkingIndicator>(
                find.byType(KeeperThinkingIndicator),
              )
              .animate,
          false,
        );
        expect(
          (await SettingsLocalDataSource(
            prefs,
          ).readSettings()).keeperMotionStyle,
          m,
        );
        await t.pumpWidget(const SizedBox.shrink());
        await open();
        expect(
          t
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, m.label))
              .selected,
          true,
        );
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('foreground tap also reaches ribbon; Reduce Motion stays still', (
    t,
  ) async {
    var count = 0;
    for (final reduced in [false, true]) {
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: const [
              QDoneAppearance(
                ambientBackgroundStyle: AmbientBackgroundStyle.ribbons,
              ),
            ],
          ),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: SizedBox(
                width: 240,
                height: 300,
                child: LiquidBackground(
                  limitDecorativeMotion: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      count++;
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      final surface = find.byKey(const ValueKey('ambient-ribbons'));
      final p =
          t.widget<CustomPaint>(surface).painter! as InterferenceRibbonPainter;
      expect(p.economical, true);
      await t.tapAt(t.getTopLeft(surface) + const Offset(16, 5));
      await t.pump();
      expect(p.touch.band, reduced ? -1 : 1);
      expect(count, reduced ? 2 : 1);
      await t.pumpWidget(const SizedBox.shrink());
    }
  });
  testWidgets('all indicators differ, move and respect Reduce Motion', (
    t,
  ) async {
    final frames = <List<int>>[];
    for (final style in KeeperMotionStyle.values) {
      final key = GlobalKey();
      Future<void> mount(bool reduced) async {
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: Center(
                  child: RepaintBoundary(
                    key: key,
                    child: KeeperThinkingIndicator(style: style, size: 96),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pump();
      }

      Future<Uint8List> pixels({String? save}) async =>
          (await t.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            try {
              if (save != null) {
                final png = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File(save).writeAsBytes(
                  png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
                );
              }
              final raw = await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              return Uint8List.fromList(
                raw!.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
              );
            } finally {
              image.dispose();
            }
          }))!;
      await mount(false);
      final start = await pixels();
      for (final other in frames) {
        expect(start, isNot(orderedEquals(other)));
      }
      frames.add(start);
      await t.pump(const Duration(milliseconds: 220));
      final dir = Platform.environment['QDONE_MOTION_PREVIEWS'];
      if (dir != null) Directory(dir).createSync(recursive: true);
      expect(
        await pixels(
          save: dir == null ? null : '$dir/keeper-${style.name}.png',
        ),
        isNot(orderedEquals(start)),
      );
      await mount(true);
      final still = await pixels();
      await t.pump(const Duration(milliseconds: 240));
      expect(await pixels(), orderedEquals(still));
      await t.pumpWidget(const SizedBox.shrink());
    }
  });
  test('unknown styles from future backups fall back safely', () {
    final s = UserSettings.fromJson({
      'keeperMotionStyle': 'missing',
      'ambientBackgroundStyle': 'missing',
    });
    expect(s.keeperMotionStyle, KeeperMotionStyle.qbix);
    expect(s.ambientBackgroundStyle, AmbientBackgroundStyle.grid);
  });
}

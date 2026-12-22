import 'dart:ui' as ui show ImageByteFormat, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/qdone_appearance.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';

const opener = ValueKey('qdone-sidebar-open');
const closer = ValueKey('qdone-sidebar-close');
const panel = ValueKey('qdone-sidebar-panel');

Widget _subject({
  required void Function(int) onSelect,
  required VoidCallback onNew,
  int current = 1,
  Widget child = const SizedBox.expand(),
  bool enabled = true,
  bool highContrast = false,
  ValueNotifier<bool>? reduced,
  double scale = 1,
  QDoneThemeTokens palette = QDoneThemeTokens.light,
  InterfaceStyle style = InterfaceStyle.modern,
}) => MaterialApp(
  theme: ThemeData(
    brightness: palette.isLight ? Brightness.light : Brightness.dark,
    extensions: [
      palette,
      QDoneAppearance(interfaceStyle: style),
    ],
  ),
  builder: (context, navigator) {
    final mq = MediaQuery.of(context);
    Widget media(bool r) => MediaQuery(
      data: mq.copyWith(
        disableAnimations: r,
        highContrast: highContrast,
        textScaler: TextScaler.linear(scale),
      ),
      child: navigator!,
    );
    return reduced == null
        ? media(false)
        : ValueListenableBuilder<bool>(
            valueListenable: reduced,
            builder: (_, r, _) => media(r),
          );
  },
  home: QDoneSidebarHost(
    enabled: enabled,
    currentIndex: current,
    onSelect: onSelect,
    onNewChat: onNew,
    child: Stack(
      fit: StackFit.expand,
      children: [
        child,
        const Align(
          alignment: Alignment.topLeft,
          child: Material(
            type: MaterialType.transparency,
            child: QDoneSidebarButton(),
          ),
        ),
      ],
    ),
  ),
);

void main() {
  for (final palette in [QDoneThemeTokens.indigo, QDoneThemeTokens.light]) {
    testWidgets(
      'open ${palette.id} drawer transmits and blurs the actual page',
      (tester) async {
        tester.view.physicalSize = const Size(400, 650);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final frame = GlobalKey();
        final glass = find.byKey(const ValueKey('qdone-sidebar-glass'));
        await tester.pumpWidget(
          RepaintBoundary(
            key: frame,
            child: _subject(
              onSelect: (_) {},
              onNew: () {},
              palette: palette,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 392, child: ColoredBox(color: Colors.white)),
                  Expanded(
                    child: Row(
                      key: ValueKey('probe-lower-half'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: ColoredBox(color: Colors.white)),
                        Expanded(
                          flex: 3,
                          child: ColoredBox(color: Colors.black),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(glass, findsNothing);
        await tester.tap(find.byKey(opener));
        await tester.pumpAndSettle();
        expect(tester.getRect(glass), tester.getRect(find.byKey(panel)));
        final boundary =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        // The unfiltered white-to-black hard edge at x=100 shifts 20dp with the
        // page when the drawer opens. Sample well inside the glass, below rows.
        final rim = tester.getRect(glass).right.round();
        final band = tester
            .getTopLeft(
              find.byKey(
                const ValueKey('probe-lower-half'),
                skipOffstage: false,
              ),
            )
            .dy
            .round();
        final red = (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            return [
              for (final (x, y) in [
                (65, 520),
                (117, 520),
                (123, 520),
                (175, 520),
                (rim - 1, band - 2),
                (rim + 1, band - 2),
                (rim - 1, band + 2),
                (rim + 1, band + 2),
              ])
                data.getUint8(4 * (y * image.width + x)),
            ];
          } finally {
            image.dispose();
          }
        }))!;
        final farStep = red[0] - red[3];
        expect(farStep, greaterThan(35), reason: 'page visible through tint');
        expect(
          red[1] - red[2],
          inInclusiveRange(1, farStep * .60),
          reason: 'the page edge is softened in the body, not just at the rim',
        );
        expect(
          (red[4] - red[5]).abs(),
          lessThan(9),
          reason: 'feather ends without a visible seam over light detail',
        );
        expect(
          (red[6] - red[7]).abs(),
          lessThan(9),
          reason: 'feather ends without a visible seam over dark detail',
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(glass, findsNothing);
      },
    );
  }

  for (final (palette, style) in [
    (QDoneThemeTokens.light, InterfaceStyle.modern),
    (QDoneThemeTokens.graphite, InterfaceStyle.modern),
    (QDoneThemeTokens.indigo, InterfaceStyle.modern),
    (QDoneThemeTokens.turquoise, InterfaceStyle.modern),
    (QDoneThemeTokens.classicLight, InterfaceStyle.classic),
  ]) {
    testWidgets(
      'selected row carries the glass and keeps ink legible: ${palette.id}/${style.name}',
      (tester) async {
        tester.view.physicalSize = const Size(400, 650);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final frame = GlobalKey();
        final choices = <int>[];
        await tester.pumpWidget(
          RepaintBoundary(
            key: frame,
            child: _subject(
              onSelect: choices.add,
              onNew: () {},
              palette: palette,
              style: style,
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: ColoredBox(color: Colors.white)),
                  Expanded(child: ColoredBox(color: Colors.black)),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(opener));
        await tester.pumpAndSettle();
        final row = find.byKey(const ValueKey('qdone-sidebar-key-Задачи'));
        final cta = find.byKey(const ValueKey('qdone-sidebar-key-Новый чат'));
        final other = find.byKey(const ValueKey('qdone-sidebar-key-Помощник'));
        // Compare the backgrounds on the last line of pixels below their labels,
        // not a swatch rendered outside the actual navigation entry point.
        final ys = [
          row,
          cta,
          other,
        ].map((f) => (tester.getRect(f).bottom - 7).round()).toList();
        final boundary =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final readings = (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            Color sample(int x, int y) {
              final i = 4 * (y * image.width + x);
              return Color.fromARGB(
                255,
                data.getUint8(i),
                data.getUint8(i + 1),
                data.getUint8(i + 2),
              );
            }

            // White/black split is at x=220 after the 20dp underlying-page shift.
            return [
              for (final y in ys)
                [
                  for (final x in [155, 217, 223, 285]) sample(x, y),
                ],
            ];
          } finally {
            image.dispose();
          }
        }))!;
        final plain = readings[2];
        for (final (i, findKey) in [(0, row), (1, cta)]) {
          final pixels = readings[i];
          final text = tester.widget<Text>(
            find.descendant(of: findKey, matching: find.byType(Text)),
          );
          final foreground = text.style!.color!.computeLuminance();
          final alphaStep = pixels.first.r - pixels.last.r;
          expect(
            alphaStep,
            greaterThan(.15),
            reason: 'content shows THROUGH key',
          );
          expect(
            pixels[1].r - pixels[2].r,
            inInclusiveRange(.001, alphaStep * .65),
            reason: 'the page detail is blurred beneath the key',
          );
          for (final j in [0, 3]) {
            final bg = pixels[j].computeLuminance();
            final contrast = foreground > bg
                ? (foreground + .05) / (bg + .05)
                : (bg + .05) / (foreground + .05);
            expect(contrast, greaterThanOrEqualTo(4.5));
            expect(
              (pixels[j].r - plain[j].r).abs(),
              lessThan(.16),
              reason: 'highlight stays quiet even at backdrop extremes',
            );
          }
        }
        expect(
          find.descendant(
            of: find.byKey(panel),
            matching: find.byType(BackdropFilter),
          ),
          findsOneWidget,
        );
        await tester.tap(other);
        await tester.pumpAndSettle();
        expect(choices, [2]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('high-contrast drawer chooses a solid surface with no blur', (
    tester,
  ) async {
    await tester.pumpWidget(
      _subject(onSelect: (_) {}, onNew: () {}, highContrast: true),
    );
    await tester.tap(find.byKey(opener));
    await tester.pumpAndSettle();
    expect(find.byKey(panel), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(panel),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    expect(find.text('Новый чат'), findsOneWidget);
  });

  testWidgets('four distinct accessible destinations and separate new chat', (
    tester,
  ) async {
    final choices = <int>[];
    var newChats = 0;
    await tester.pumpWidget(
      _subject(onSelect: choices.add, onNew: () => newChats++),
    );
    final labels = ['Календарь', 'Задачи', 'Помощник', 'Меню'];
    for (var i = 0; i < labels.length; i++) {
      await tester.tap(find.byKey(opener));
      await tester.pumpAndSettle();
      final target = find.descendant(
        of: find.byKey(panel),
        matching: find.bySemanticsLabel(labels[i]),
      );
      expect(
        tester.getSemantics(target).flagsCollection.isSelected,
        i == 1 ? ui.Tristate.isTrue : ui.Tristate.isFalse,
      );
      expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing);
    }
    await tester.tap(find.byKey(opener));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Новый чат'));
    await tester.pumpAndSettle();
    expect(choices, [0, 1, 2, 3]);
    expect(newChats, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back, outside, close key and swipe dismiss without navigation', (
    tester,
  ) async {
    var changes = 0;
    await tester.pumpWidget(
      _subject(onSelect: (_) => changes++, onNew: () => changes++),
    );
    for (var method = 0; method < 4; method++) {
      await tester.tap(find.byKey(opener));
      await tester.pumpAndSettle();
      final r = tester.getRect(find.byKey(panel));
      switch (method) {
        case 0:
          await tester.binding.handlePopRoute();
        case 1:
          await tester.tapAt(r.centerRight + const Offset(12, 0));
        case 2:
          await tester.tap(find.byKey(closer));
        case 3:
          await tester.dragFrom(
            r.centerRight - const Offset(10, 0),
            Offset(-r.width * .74, 0),
          );
      }
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing, reason: 'dismiss method $method');
    }
    expect(changes, 0);
  });

  testWidgets(
    'keeps content and horizontal gestures with sidebar closed or disabled',
    (tester) async {
      var taps = 0;
      final page = PageController();
      addTearDown(page.dispose);
      final child = PageView(
        controller: page,
        children: const [Text('Май'), Text('Июнь')],
      );
      Widget app(bool enabled) => _subject(
        enabled: enabled,
        onSelect: (_) => taps++,
        onNew: () => taps++,
        child: child,
      );
      await tester.pumpWidget(app(true));
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 900);
      await tester.pumpAndSettle();
      expect(page.page, 1);
      expect(find.byKey(panel), findsNothing);
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(find.byKey(opener), findsNothing);
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      expect(page.page, 1);
      expect(find.byKey(opener), findsOneWidget);
      expect(taps, 0);
    },
  );

  testWidgets(
    'start band tracks opening pull, cancels short pull and leaves system edge alone',
    (tester) async {
      tester.view.physicalSize = const Size(390, 720);
      tester.view.devicePixelRatio = 1;
      tester.view.systemGestureInsets = const FakeViewPadding(left: 20);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetSystemGestureInsets);
      var changes = 0;
      await tester.pumpWidget(
        _subject(onSelect: (_) => changes++, onNew: () => changes++),
      );
      final zone = find.byKey(const ValueKey('qdone-sidebar-swipe-zone'));
      final edge = tester.getRect(zone);
      expect(edge.left, greaterThan(20));
      expect(edge.width, lessThanOrEqualTo(40));
      await tester.dragFrom(const Offset(6, 250), const Offset(225, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing);
      final start = Offset(edge.center.dx, 250);
      final first = await tester.startGesture(start);
      await first.moveBy(const Offset(54, 2));
      await tester.pump();
      expect(find.text('Новый чат'), findsOneWidget);
      expect(
        find.byKey(panel),
        findsNothing,
        reason: 'gesture is preview, not a blocking popup yet',
      );
      await first.cancel();
      await tester.pumpAndSettle();
      expect(find.text('Новый чат'), findsNothing);
      final second = await tester.startGesture(start);
      await second.moveBy(const Offset(160, 1));
      await tester.pump();
      final near = tester.getTopLeft(find.text('Новый чат')).dx;
      await second.moveBy(const Offset(44, 1));
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('Новый чат')).dx - near,
        closeTo(44, .1),
      );
      await second.up();
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(panel)).dx, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(panel), findsNothing);
      expect(changes, 0);
    },
  );

  testWidgets(
    'edge taps and mostly vertical gestures still reach underlying list',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var taps = 0;
      await tester.pumpWidget(
        _subject(
          onSelect: (_) {},
          onNew: () {},
          child: ListView.builder(
            controller: scroll,
            itemExtent: 64,
            itemCount: 90,
            itemBuilder: (_, i) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: Text('Строка $i'),
            ),
          ),
        ),
      );
      final x = tester
          .getCenter(find.byKey(const ValueKey('qdone-sidebar-swipe-zone')))
          .dx;
      await tester.tapAt(Offset(x, 280));
      expect(taps, 1);
      await tester.dragFrom(Offset(x, 280), const Offset(12, -130));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(50));
      expect(find.byKey(panel), findsNothing);
    },
  );
  testWidgets(
    'keeps system back strip open on small screens; respects large type and reduced motion',
    (tester) async {
      tester.view.physicalSize = const Size(320, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await tester.pumpWidget(
        _subject(
          onSelect: (_) {},
          onNew: () {},
          scale: 2,
          reduced: reduced,
          palette: QDoneThemeTokens.turquoise,
          style: InterfaceStyle.classic,
        ),
      );
      await tester.tap(find.byKey(opener));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 35));
      final early = tester.getTopLeft(find.byKey(panel)).dx;
      expect(early, lessThan(0));
      reduced.value = true;
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(panel)).dx, 0);
      expect(tester.getSize(find.byKey(panel)).width, lessThanOrEqualTo(272));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.descendant(of: find.byKey(panel), matching: find.text('Меню')),
        100,
        scrollable: find.descendant(
          of: find.byKey(panel),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(opener));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(panel)).dx, 0);
    },
  );
}

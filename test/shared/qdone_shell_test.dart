import '../support/painted_transition.dart';
import 'dart:ui' as ui show Tristate, ImageByteFormat;
import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:qdone/shared/components/qdone_destinations.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/theme/qdone_theme_tokens.dart';
import 'package:qdone/core/widgets/qdone_feathered_glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/shared/components/qdone_shell.dart';
import 'package:qdone/shared/components/qdone_sidebar.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

GoRouter _router([
  DockStyle style = DockStyle.liquid,
  ValueListenable<DockStyle>? dynamicStyle,
  VoidCallback? onNewChat,
  Widget? backdrop,
]) => GoRouter(
  initialLocation: '/tasks',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => dynamicStyle == null
          ? QDoneShell(
              navigationShell: shell,
              dockStyle: style,
              onNewChat: onNewChat,
            )
          : ValueListenableBuilder<DockStyle>(
              valueListenable: dynamicStyle,
              builder: (_, value, _) => QDoneShell(
                navigationShell: shell,
                dockStyle: value,
                onNewChat: onNewChat,
              ),
            ),
      branches: [
        for (final name in ['calendar', 'tasks', 'assistant', 'menu'])
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/$name',
                builder: (_, _) =>
                    backdrop ?? Center(child: Text('page:$name')),
                routes: [
                  if (name == 'tasks')
                    GoRoute(
                      path: 'detail',
                      builder: (_, _) => const Center(
                        child: QDoneSidebarTitle(child: Text('task details')),
                      ),
                    ),
                ],
              ),
            ],
          ),
      ],
    ),
  ],
);

void main() {
  for (final style in DockStyle.values.where((s) => s != DockStyle.sidebar)) {
    testWidgets(
      'dock ${style.name} preserves gesture strip and accessible targets',
      (tester) async {
        final router = _router(style);
        addTearDown(router.dispose);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        tester.view.viewPadding = const FakeViewPadding(bottom: 24);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetViewPadding);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
          ),
        );
        await tester.pumpRouteFrames();
        final target = find.bySemanticsLabel('Календарь');
        final rect = tester.getRect(target);
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.bottom, lessThanOrEqualTo(616 + 1e-6));
        if (style == DockStyle.frost) {
          expect(find.text('Календарь'), findsNothing);
          expect(find.byTooltip('Календарь'), findsOneWidget);
          expect(
            tester.getSize(find.byKey(const ValueKey('frost-active-lens'))),
            const Size(38, 30),
          );
          expect(rect.width, greaterThan(42));
          final activeCentre = tester.getCenter(
            find.byKey(const ValueKey('frost-active-lens')),
          );
          expect(
            activeCentre.dx,
            closeTo(tester.getCenter(find.bySemanticsLabel('Задачи')).dx, 1),
          );
        }
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(
          scaffold.extendBody,
          style == DockStyle.liquid || style == DockStyle.frost,
        );
        for (final d in QDoneDestination.values) {
          expect(find.bySemanticsLabel(d.label), findsOneWidget);
        }
        await tester.tap(target);
        await tester.pumpRouteFrames();
        if (style == DockStyle.frost) {
          expect(
            tester
                .getCenter(find.byKey(const ValueKey('frost-active-lens')))
                .dx,
            closeTo(tester.getCenter(target).dx, 1),
          );
        }
        expect(router.state.uri.path, '/calendar');
        // Flutter paints each edge stop and touch target at the real cell centre.
        for (final d in [
          QDoneDestination.calendar,
          QDoneDestination.assistant,
          QDoneDestination.menu,
        ]) {
          final button = find.bySemanticsLabel(d.label);
          final size = tester.getSize(button);
          expect(size.height, greaterThanOrEqualTo(48));
          expect(size.width, greaterThanOrEqualTo(48));
          await tester.tap(button);
          await tester.pumpRouteFrames();
          expect(router.state.uri.path, d.location);
          expect(
            tester.getSemantics(button).flagsCollection.isSelected,
            ui.Tristate.isTrue,
          );
          if (style == DockStyle.liquid) {
            // The restored wave traverses in 600 ms, independently of page paint.
            await tester.pump(const Duration(milliseconds: 200));
            final renderClip = tester.widget<ClipPath>(
              find.byKey(const ValueKey('wave-dock-surface')),
            );
            final curve = renderClip.clipper!.getClip(const Size(320, 72));
            final bounds = curve.getBounds();
            expect(bounds.left, greaterThanOrEqualTo(-.01));
            expect(bounds.right, lessThanOrEqualTo(320.01));
            // Original symmetric two-cubic well, not Preview 9's circular seat.
            // End cells must fit the viewport and leave room below the 58dp orb.
            final ball = tester.getRect(find.byType(ClipOval).last);
            final top = tester
                .getRect(find.byKey(const ValueKey('wave-dock-surface')))
                .top;
            expect(ball.center.dy - top, closeTo(-4, .01));
            expect(
              curve.contains(Offset(ball.center.dx, 72 * .55 - .5)),
              isFalse,
            );
            expect(
              curve.contains(Offset(ball.center.dx, 72 * .55 + .5)),
              isTrue,
            );
            expect(
              curve.contains(Offset(ball.center.dx, ball.bottom - top)),
              isFalse,
            );
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Frost finishes its continuous 48dp shoulder above the buttons', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.reset);
    final frame = GlobalKey();
    final router = _router(
      DockStyle.frost,
      null,
      null,
      const CustomPaint(painter: _StripeBackdrop()),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpRouteFrames();
    final rim = tester
        .getRect(find.byKey(const ValueKey('frost-feathered-glass')))
        .top
        .round();
    final target = tester.getRect(find.bySemanticsLabel('Задачи'));
    expect(rim, 640 - 24 - 60 - 40); // actual top of painted glass.
    expect(target.top, rim + 48);
    expect(target.bottom, 640 - 24 - 2);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('frost-feathered-glass')),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
    final contrasts = (await tester.runAsync(() async {
      final image =
          await (frame.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      try {
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int red(int x, int y) => bytes.getUint8(4 * (image.width * y + x));
        return [
          for (var y = rim - 2; y <= rim + 50; y++)
            (red(2, y) - red(6, y)).abs(),
        ];
      } finally {
        image.dispose();
      }
    }))!;
    expect(contrasts.first, greaterThan(240));
    expect(contrasts.last, lessThan(10));
    for (var i = 1; i < contrasts.length; i++) {
      expect(
        contrasts[i] - contrasts[i - 1],
        inInclusiveRange(-22, 3),
        reason: 'visible sharpness discontinuity at row ${i - 2}: $contrasts',
      );
    }
    expect(contrasts[26], inInclusiveRange(80, 190));
  });

  testWidgets('Frost uses the actual palette in Classic and Modern', (
    tester,
  ) async {
    final router = _router(DockStyle.frost);
    addTearDown(router.dispose);
    final glass = find.byKey(const ValueKey('frost-feathered-glass'));
    for (final style in InterfaceStyle.values) {
      for (final theme in [
        AppTheme.light(style),
        AppTheme.dark(style),
        AppTheme.indigo(style),
        AppTheme.turquoise(style),
      ]) {
        await tester.pumpWidget(
          MaterialApp.router(
            theme: theme,
            themeAnimationDuration: Duration.zero,
            routerConfig: router,
          ),
        );
        await tester.pumpRouteFrames();
        final layer = tester.widget<QDoneFeatheredGlass>(glass);
        expect(
          layer.tint,
          theme.extension<QDoneThemeTokens>()!.navBar.withValues(alpha: .82),
        );
        expect(layer.sigma, 6);
        expect(layer.feather, 48);
        expect(
          tester.getTopLeft(find.bySemanticsLabel('Задачи')).dy -
              tester.getTopLeft(glass).dy,
          layer.feather,
        );
      }
    }
  });

  testWidgets('raised Frost lip leaves underlying page taps and drags live', (
    tester,
  ) async {
    var taps = 0;
    var travel = 0.0;
    final router = _router(
      DockStyle.frost,
      null,
      null,
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => taps++,
        onVerticalDragUpdate: (event) => travel += event.delta.dy,
        child: const SizedBox.expand(),
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpRouteFrames();
    final surface = tester.getRect(
      find.byKey(const ValueKey('frost-feathered-glass')),
    );
    final point = Offset(surface.center.dx, surface.top + 16);
    await tester.tapAt(point);
    await tester.dragFrom(point, const Offset(0, -72));
    await tester.pumpRouteFrames();
    expect(taps, 1);
    expect(travel, lessThan(-24));
    expect(router.state.uri.path, '/tasks');
    await tester.tap(find.bySemanticsLabel('Календарь'));
    await tester.pumpRouteFrames();
    expect(router.state.uri.path, '/calendar');
  });

  testWidgets('Frost keeps its controls fixed in accessible glass modes', (
    tester,
  ) async {
    final mode = ValueNotifier(0);
    addTearDown(mode.dispose);
    final router = _router(DockStyle.frost);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => ValueListenableBuilder<int>(
          valueListenable: mode,
          builder: (_, m, _) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: m == 1, highContrast: m == 2),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpRouteFrames();
    final panel = find.byKey(const ValueKey('frost-feathered-glass'));
    final button = find.bySemanticsLabel('Меню');
    final initial = tester.getRect(button);
    for (final m in [1, 2]) {
      mode.value = m;
      await tester.pumpRouteFrames();
      expect(
        find.descendant(of: panel, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(tester.getRect(button), initial);
      expect(initial.top - tester.getTopLeft(panel).dy, m == 1 ? 48 : 8);
    }
  });

  testWidgets(
    'rapid navigation follows every tap, even while the curve moves',
    (tester) async {
      final router = _router();
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
        ),
      );
      await tester.pumpRouteFrames();
      expect(find.text('page:tasks'), findsOneWidget);
      for (final (label, route) in [
        ('Календарь', 'calendar'),
        ('Меню', 'menu'),
        ('Помощник', 'assistant'),
        ('Задачи', 'tasks'),
      ]) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(router.state.uri.path, '/$route');
        expect(find.text('page:$route'), findsOneWidget);
        final flags = tester
            .getSemantics(find.bySemanticsLabel(label))
            .flagsCollection;
        expect(flags.isSelected, ui.Tristate.isTrue);
        expect(flags.isButton, isTrue);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpRouteFrames();
      expect(find.text('page:tasks'), findsOneWidget);
    },
  );

  testWidgets('Wave submerges and trades glyph before resurfacing at 600 ms', (
    t,
  ) async {
    final router = _router();
    addTearDown(router.dispose);
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    await t.pumpRouteFrames();
    Finder glyph(IconData icon) =>
        find.descendant(of: find.byType(ClipOval), matching: find.byIcon(icon));
    double alpha() => t
        .widget<Opacity>(find.byKey(const ValueKey('wave-orb-opacity')))
        .opacity;
    final start = t.getCenter(glyph(Icons.check_circle_rounded));
    await t.tap(find.text('Меню'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(alpha(), inExclusiveRange(0, 1));
    expect(
      t.getCenter(glyph(Icons.check_circle_rounded)).dy,
      greaterThan(start.dy + 3),
    );
    await t.pump(const Duration(milliseconds: 260));
    expect(glyph(Icons.tune_rounded), findsOneWidget);
    expect(alpha(), lessThan(1));
    await t.pump(const Duration(milliseconds: 280));
    expect(alpha(), closeTo(1, .001));
    expect(t.getCenter(glyph(Icons.tune_rounded)).dy, closeTo(start.dy, .01));
    expect(router.state.uri.path, '/menu');
  });

  testWidgets('side panel replaces dock without replacing an open branch', (
    tester,
  ) async {
    final mode = ValueNotifier(DockStyle.rail);
    addTearDown(mode.dispose);
    var requests = 0;
    final router = _router(mode.value, mode, () => requests++);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/tasks/detail');
    await tester.pumpRouteFrames();
    // A user can change navigation style without throwing away detail routes.
    mode.value = DockStyle.sidebar;
    await tester.pumpRouteFrames();
    expect(router.state.uri.path, '/tasks/detail');
    expect(find.text('task details'), findsOneWidget);
    expect(find.bySemanticsLabel('Календарь'), findsNothing);
    final open = find.byKey(const ValueKey('qdone-sidebar-open'));
    await tester.tap(open);
    await tester.pumpRouteFrames();
    await tester.tap(find.text('Новый чат'));
    await tester.pumpRouteFrames();
    expect(requests, 1);
    expect(router.state.uri.path, '/assistant');
    mode.value = DockStyle.frost;
    await tester.pumpRouteFrames();
    expect(router.state.uri.path, '/assistant');
    expect(open, findsNothing);
    await tester.tap(find.bySemanticsLabel('Задачи'));
    await tester.pumpRouteFrames();
    expect(find.text('task details'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chat composer hides bottom dock while the keyboard is visible', (
    tester,
  ) async {
    final router = _router(DockStyle.frost);
    addTearDown(router.dispose);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/assistant');
    await tester.pumpRouteFrames();
    expect(find.bySemanticsLabel('Помощник'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpRouteFrames();
    expect(find.bySemanticsLabel('Помощник'), findsNothing);
    expect(find.text('page:assistant'), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpRouteFrames();
    expect(find.bySemanticsLabel('Помощник'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'navigation appearance is backwards compatible and persists across backups',
    () {
      for (final style in DockStyle.values) {
        final restored = UserSettings.fromJson(
          UserSettings(dockStyle: style).toJson(),
        );
        expect(restored.dockStyle, style);
      }
      expect(UserSettings.fromJson({}).dockStyle, DockStyle.liquid);
      expect(
        UserSettings.fromJson({'dockStyle': 'future'}).dockStyle,
        DockStyle.liquid,
      );
    },
  );

  testWidgets('tapping the raised active icon reopens the branch root', (
    tester,
  ) async {
    final router = _router();
    addTearDown(router.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.go('/tasks/detail');
    await tester.pumpRouteFrames();
    expect(find.text('task details'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ClipOval),
        matching: find.byIcon(Icons.check_circle_rounded),
      ),
    );
    await tester.pumpRouteFrames();
    expect(router.state.uri.path, '/tasks');
    expect(find.text('page:tasks'), findsOneWidget);
  });

  testWidgets('reduced motion moves the floating button immediately', (
    tester,
  ) async {
    final router = _router();
    addTearDown(router.dispose);
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => ValueListenableBuilder<bool>(
          valueListenable: reduced,
          builder: (context, value, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: value),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpRouteFrames();
    Finder bubbleIcon(IconData icon) =>
        find.descendant(of: find.byType(ClipOval), matching: find.byIcon(icon));
    final initialX = tester
        .getCenter(bubbleIcon(Icons.check_circle_rounded))
        .dx;
    await tester.tap(find.text('Меню'));
    await tester.pump();
    reduced.value = true; // also takes effect during a running animation
    await tester.pump();
    expect(
      tester.getCenter(bubbleIcon(Icons.tune_rounded)).dx,
      greaterThan(initialX),
    );
    expect(
      tester.getCenter(bubbleIcon(Icons.tune_rounded)).dx,
      closeTo(tester.getCenter(find.text('Меню')).dx, 1),
    );
    await tester.tap(find.text('Календарь'));
    await tester.pump();
    expect(
      tester.getCenter(bubbleIcon(Icons.calendar_month_rounded)).dx,
      closeTo(tester.getCenter(find.text('Календарь')).dx, 1),
    );
    expect(find.text('page:calendar'), findsOneWidget);
  });
}

class _StripeBackdrop extends CustomPainter {
  const _StripeBackdrop();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(Colors.black, BlendMode.src);
    final white = Paint()..color = Colors.white;
    for (double x = 0; x < size.width; x += 8) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 4, size.height), white);
    }
  }

  @override
  bool shouldRepaint(_StripeBackdrop old) => false;
}

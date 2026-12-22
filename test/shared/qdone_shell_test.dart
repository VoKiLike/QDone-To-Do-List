import '../support/painted_transition.dart';
import 'dart:ui' as ui show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:qdone/shared/components/qdone_destinations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/shared/components/qdone_shell.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

GoRouter _router([
  DockStyle style = DockStyle.liquid,
  ValueListenable<DockStyle>? dynamicStyle,
  VoidCallback? onNewChat,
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
                builder: (_, _) => Center(child: Text('page:$name')),
                routes: [
                  if (name == 'tasks')
                    GoRoute(
                      path: 'detail',
                      builder: (_, _) =>
                          const Center(child: Text('task details')),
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
            const Size(42, 32),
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
            final renderClip = tester.widget<ClipPath>(
              find.byKey(const ValueKey('wave-dock-surface')),
            );
            final bounds = renderClip.clipper!
                .getClip(const Size(320, 72))
                .getBounds();
            expect(bounds.left, greaterThanOrEqualTo(-.01));
            expect(bounds.right, lessThanOrEqualTo(320.01));
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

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

import '../support/painted_transition.dart';
import 'dart:ui' as ui show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qdone/shared/components/qdone_shell.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';

GoRouter _router([DockStyle style = DockStyle.liquid]) => GoRouter(
  initialLocation: '/tasks',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) =>
          QDoneShell(navigationShell: shell, dockStyle: style),
      branches: [
        for (final name in ['calendar', 'tasks', 'menu'])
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
  for (final style in DockStyle.values) {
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
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpRouteFrames();
        final target = find.bySemanticsLabel('Календарь');
        final rect = tester.getRect(target);
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.bottom, lessThanOrEqualTo(616));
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

import 'dart:ui' as ui show Tristate;

import 'package:flutter/material.dart';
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
    child: child,
  ),
);

void main() {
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

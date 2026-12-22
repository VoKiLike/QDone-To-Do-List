import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/widgets/qdone_settings_feedback.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/presentation/pages/menu_page.dart';

void main() {
  testWidgets('all nine modern menu destinations have one responsive row', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: AppTheme.light(), home: const MenuPage()),
      ),
    );
    for (final title in const [
      'Кастомизация',
      'Локальный помощник',
      'Напоминания',
      'Календарь',
      'Виджет Android',
      'Библиотека знаний',
      'История выполненных',
      'Данные',
      'О приложении',
    ]) {
      final row = find.widgetWithText(QDoneSettingsEntry, title);
      await t.scrollUntilVisible(row, 85);
      await t.ensureVisible(row);
      expect(t.getSize(row).height, greaterThanOrEqualTo(48));
      final p = await t.startGesture(t.getCenter(row));
      await t.pump();
      final wash = find.descendant(
        of: row,
        matching: find.byType(AnimatedOpacity),
      );
      expect(t.widget<AnimatedOpacity>(wash).opacity, 1, reason: title);
      await p.cancel();
      await t.pumpAndSettle();
      expect(t.widget<AnimatedOpacity>(wash).opacity, 0);
    }
  });

  testWidgets(
    'customization palette inks retain resting theme, only active controls respond',
    (t) async {
      for (final theme in [
        AppTheme.light(),
        AppTheme.indigo(),
        AppTheme.light(InterfaceStyle.classic),
      ]) {
        late WidgetStateProperty<Color?> ink;
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Builder(
              builder: (c) {
                ink = qDoneChoiceInk(c);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        final idle = ink.resolve({});
        expect(idle, theme.chipTheme.backgroundColor);
        expect(
          ink.resolve({WidgetState.selected}),
          theme.chipTheme.selectedColor,
        );
        expect(
          ink.resolve({WidgetState.disabled, WidgetState.pressed}),
          theme.chipTheme.disabledColor,
        );
        final hover = ink.resolve({WidgetState.hovered});
        expect(hover, isNot(idle));
        expect(ink.resolve({WidgetState.pressed}), isNot(hover));
      }
    },
  );

  testWidgets(
    'native widget toggle paints over an opaque settings card and commits only on tap-up',
    (t) async {
      final key = GlobalKey();
      var changes = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ListView(
              children: [
                RepaintBoundary(
                  key: key,
                  child: ColoredBox(
                    color: Colors.white,
                    child: QDoneSettingsInkSurface(
                      child: SwitchListTile(
                        value: false,
                        onChanged: (_) => changes++,
                        title: const Text('Показывать просроченные'),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 1000),
              ],
            ),
          ),
        ),
      );
      final row = find.byType(SwitchListTile);
      final idle = await _middlePixel(t, key);
      final p = await t.startGesture(t.getCenter(row));
      await t.pump(const Duration(milliseconds: 160));
      await t.pump(const Duration(milliseconds: 100));
      expect(await _middlePixel(t, key), isNot(idle));
      expect(changes, 0);
      await p.cancel();
      await t.pumpAndSettle();
      expect(changes, 0);
      await t.tap(row);
      await t.pumpAndSettle();
      expect(changes, 1);
    },
  );

  for (final classic in [false, true]) {
    testWidgets(
      'painted press/hover, cancel, accessible activation: classic=$classic',
      (t) async {
        final key = GlobalKey();
        var times = 0;
        final theme = AppTheme.light(
          classic ? InterfaceStyle.classic : InterfaceStyle.modern,
        );
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: ListView(
                  children: [
                    RepaintBoundary(
                      key: key,
                      child: QDoneSettingsEntry(
                        leading: const Icon(Icons.widgets_outlined),
                        trailing: const Icon(Icons.chevron_right),
                        title: 'Виджет Android',
                        subtitle: 'Настройки',
                        onTap: () => times++,
                      ),
                    ),
                    const SizedBox(height: 1100),
                  ],
                ),
              ),
            ),
          ),
        );
        final row = find.byType(QDoneSettingsEntry);
        final pos = t.getCenter(row);

        final idle = await _middlePixel(t, key);
        final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(1, 500));
        await mouse.moveTo(pos);
        await t.pump();
        expect(await _middlePixel(t, key), isNot(idle));
        await mouse.removePointer();
        await t.pump();
        final p = await t.startGesture(pos);
        await t.pump();
        expect(await _middlePixel(t, key), isNot(idle));
        expect(times, 0);
        await p.moveBy(const Offset(0, -29));
        await p.up();
        await t.pumpAndSettle();
        expect(times, 0);
        await t.ensureVisible(row);
        final node = t.getSemantics(find.bySemanticsLabel('Виджет Android'));
        expect(
          node.getSemanticsData().hasAction(ui.SemanticsAction.tap),
          isTrue,
        );
        expect(node.getSemanticsData().hint, 'Настройки');
        final rect = t.getRect(row);
        await t.tapAt(rect.center);
        await t.pump();
        expect(times, 1);
        await t.pump(const Duration(milliseconds: 280));
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pump(const Duration(milliseconds: 280));
        expect(times, 2);
      },
    );
  }
}

Future<List<int>> _middlePixel(WidgetTester t, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await t.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final offset = (image.width * (image.height ~/ 2) + image.width ~/ 2) * 4;
      return List.generate(4, (i) => data.getUint8(offset + i));
    } finally {
      image.dispose();
    }
  }))!;
}

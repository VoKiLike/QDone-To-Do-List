import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/widgets/qdone_system_bars.dart';

void main() {
  testWidgets(
    'clock icons follow the QDone palette with no black status strip',
    (tester) async {
      for (final (theme, icons) in [
        (ThemeData.light(), Brightness.dark),
        (ThemeData.dark(), Brightness.light),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const QDoneSystemBars(child: SizedBox.expand()),
          ),
        );
        await tester.pumpAndSettle();
        final value = tester
            .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
              find.descendant(
                of: find.byType(QDoneSystemBars),
                matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              ),
            )
            .value;
        expect(value.statusBarColor, Colors.transparent);
        expect(value.statusBarIconBrightness, icons);
        expect(value.systemStatusBarContrastEnforced, isFalse);
        expect(value.systemNavigationBarContrastEnforced, isTrue);
      }
    },
  );
}

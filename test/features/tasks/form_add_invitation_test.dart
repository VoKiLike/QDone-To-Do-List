import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/widgets/qdone_action_key.dart';
import 'package:qdone/features/tasks/presentation/widgets/task_form_actions.dart';

void main() {
  testWidgets(
    'form affordance moves only the glyph once; action is live throughout',
    (t) async {
      const haptic = MethodChannel('qdone/haptics');
      var taps = 0, vibrations = 0;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(haptic, (_) async {
        vibrations++;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(haptic, null));
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.indigo(),
          home: Scaffold(
            body: Center(
              child: TaskFormAddAction(
                icon: Icons.playlist_add_rounded,
                label: 'Добавить подзадачу',
                onPressed: () => taps++,
              ),
            ),
          ),
        ),
      );
      final button = find.byType(QDoneActionKey);
      final glyph = find.byIcon(Icons.playlist_add_rounded);
      final rect = t.getRect(button), begin = t.getCenter(glyph);
      expect(rect.height, greaterThanOrEqualTo(48));
      await t.tap(button);
      await t.pump();
      expect((taps, vibrations), (1, 1));
      // First finish the entry cue and release timer, then the separate
      // 150 ms press-scale recovery that starts on this rendered frame.
      await t.pump(const Duration(milliseconds: 321));
      await t.pump(const Duration(milliseconds: 151));
      final end = t.getCenter(glyph);
      expect(end.dx, greaterThan(begin.dx));
      expect(t.getRect(button), rect);
      await t.pump(const Duration(seconds: 1));
      expect(t.getCenter(glyph), end);
      expect(t.binding.hasScheduledFrame, isFalse);
    },
  );
  testWidgets('reduced motion form add shows a static glyph', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: TaskFormAddAction(
              icon: Icons.add_alarm_rounded,
              label: 'Добавить второе напоминание',
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('qdone-key-invitation')), findsNothing);
    expect(find.text('Добавить второе напоминание'), findsOneWidget);
  });
}

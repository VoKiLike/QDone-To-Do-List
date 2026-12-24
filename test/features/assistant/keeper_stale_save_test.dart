import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/notifications/reminder_permission_gate.dart';
import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/keeper_card_actions.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/tasks/presentation/controllers/tasks_controller.dart';

class _Gate extends Fake implements ReminderPermissionGate {
  final answer = Completer<ReminderAccessResult>();
  var calls = 0;
  @override
  Future<ReminderAccessResult> check({bool explicit = false}) {
    calls++;
    return answer.future;
  }
}

void main() {
  testWidgets(
    'a dismissed or superseded card cannot mutate after Android permission check returns',
    (tester) async {
      final gate = _Gate();
      var current = true, mutations = 0;
      bool? result;
      final d = TaskSuggestion(
        title: 'Встреча',
        keeper: KeeperFields(
          source: 'Встреча',
          values: const {},
          dateKey: '2098-12-25',
          timeKey: '17:00',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reminderPermissionGateProvider.overrideWithValue(gate),
            tasksControllerProvider.overrideWith((ref) {
              mutations++;
              throw StateError('stale task mutation');
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  child: const Text('Save'),
                  onPressed: () async {
                    result = await KeeperCardActions.save(
                      context,
                      ref,
                      d,
                      const UserSettings(),
                      isCurrent: () => current,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(gate.calls, 1);
      expect(result, isNull);
      current = false;
      gate.answer.complete(
        const ReminderAccessResult(ReminderAccessStatus.ready),
      );
      await tester.pumpAndSettle();
      expect(result, false);
      expect(mutations, 0);
    },
  );
}

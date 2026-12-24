import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/core/widgets/qdone_feathered_glass.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';

import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:qdone/features/assistant/presentation/chat_surfaces.dart';

void main() {
  testWidgets(
    'scrolling a long note with IME open never drives the pinned header',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 900);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.indigo(),
          home: Scaffold(
            body: AssistantWorkspace(onReview: (_) async => false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final note = find.byKey(const ValueKey('assistant-note'));
      final editable = find.descendant(
        of: note,
        matching: find.byType(EditableText),
      );
      final title = find.text('Локальный помощник');
      final header = find.byKey(const ValueKey('route-masthead-feather'));
      bool glass() => tester.widget<QDoneFeatheredGlass>(header).sampleBackdrop;
      final pinned = tester.getRect(title);
      expect(glass(), false);
      await tester.tap(note);
      await tester.enterText(
        note,
        List.generate(18, (i) => 'Строка $i: купить фрукты').join('\n'),
      );
      await tester.pumpAndSettle();
      final scrolling = tester
          .state<ScrollableState>(
            find
                .descendant(of: editable, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      expect(scrolling.maxScrollExtent, greaterThan(80));
      scrolling.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.drag(editable, const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(
        scrolling.pixels,
        greaterThan(5),
        reason: 'inner scroll actually moved',
      );
      expect(glass(), false, reason: 'editing is not a timeline scroll');
      expect(tester.getRect(title), pinned);
      expect(title.hitTestable(), findsOneWidget);
      await tester.drag(editable, const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(glass(), false);
      expect(tester.getRect(title), pinned);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a scrolled thread stays under glass when its composer returns to the start',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 900);
      tester.view.viewInsets = const FakeViewPadding(bottom: 230);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: AssistantWorkspace(onReview: (_) async => false),
          ),
        ),
      );
      final note = find.byKey(const ValueKey('assistant-note'));
      for (var i = 0; i < 3; i++) {
        await tester.enterText(note, 'Заказ $i\n- чай\n- кофе');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('assistant-send')));
        await tester.pumpAndSettle();
      }
      final history = find.byKey(const ValueKey('assistant-history'));
      final rect = tester.getRect(history);
      final glass = find.byKey(const ValueKey('route-masthead-feather'));
      bool active() => tester.widget<QDoneFeatheredGlass>(glass).sampleBackdrop;
      expect(
        active(),
        true,
        reason: 'the reversed conversation really scrolls behind the header',
      );
      await tester.enterText(
        note,
        List.generate(30, (i) => 'Черновая строка $i').join('\n'),
      );
      await tester.pumpAndSettle();
      final editor = find
          .descendant(of: note, matching: find.byType(Scrollable))
          .first;
      final pos = tester.state<ScrollableState>(editor).position;
      pos.jumpTo(pos.maxScrollExtent);
      await tester.pumpAndSettle();
      pos.jumpTo(0);
      await tester.pumpAndSettle();
      expect(active(), true);
      expect(history.hitTestable(), findsOneWidget);
      expect(tester.getRect(history), rect);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('user can copy the exact original multiline message twice', (
    tester,
  ) async {
    final writes = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const input = 'Сверить список: сыр, хлеб\n- хлеб  и молоко\n- чай!';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: AssistantWorkspace(onReview: (_) async => false)),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('assistant-note')), input);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('assistant-send')));
    await tester.pumpAndSettle();
    final button = find.byTooltip('Скопировать сообщение');
    await tester.ensureVisible(button);
    expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(writes, [input]);
    expect(find.byTooltip('Скопировано'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(writes, [input, input]);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a historical card shows only its stored schedule, an active card asks for missing fields',
    (tester) async {
      Future<void> render({
        bool saved = false,
        bool discarded = false,
        bool current = true,
        DateTime? due,
        bool missingTitle = false,
      }) async {
        final draft = TaskSuggestion(
          title: missingTitle ? '' : 'За покупками',
          localDue: due,
          keeper: KeeperFields(
            source: 'завтра',
            values: {'DATE': 'завтра'},
            needsTitle: missingTitle,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ChatTurnTile(
                  turn: ChatTurn(
                    id: 'old1',
                    input: 'завтра в магазин',
                    draft: draft,
                    kind: ChatTurnKind.reply,
                    saved: saved,
                    discarded: discarded,
                  ),
                  latest: true,
                  current: current,
                  onEdit: null,
                  onReview: null,
                  onRestore: null,
                  now: DateTime(2045, 1, 1),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await render(saved: true, due: DateTime(2026, 12, 25, 17));
      expect(find.textContaining('17:00'), findsOneWidget);
      expect(find.textContaining('Нужно уточнить'), findsNothing);
      expect(find.text('Добавлено в план'), findsOneWidget);
      await render(discarded: true);
      expect(find.text('Срок не сохранился в истории'), findsOneWidget);
      expect(find.textContaining('Нужно уточнить'), findsNothing);
      await render(current: false);
      expect(find.text('Старая версия карточки'), findsOneWidget);
      expect(find.text('Срок не сохранился в истории'), findsOneWidget);
      expect(find.textContaining('Нужно уточнить'), findsNothing);
      await render(missingTitle: true);
      expect(find.text('Название не указано'), findsOneWidget);
      expect(find.textContaining('Нужно уточнить: название'), findsOneWidget);
      expect(find.text('Сохранить'), findsNothing);
      expect(find.text('Уточнить в форме'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

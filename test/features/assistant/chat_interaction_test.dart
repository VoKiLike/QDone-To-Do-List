import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/core/theme/app_theme.dart';
import 'package:qdone/features/assistant/data/local_chat_store.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/presentation/local_assistant_page.dart';

class _Delayed implements LocalConversationModel {
  final answer = Completer<LocalReply>();
  bool cancelled = false;
  @override
  String get displayName => 'Тестовый локальный адаптер';
  @override
  Future<LocalReply> reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
  }) {
    stop.onCancel(() => cancelled = true);
    return answer.future;
  }
}

void main() {
  final send = find.byKey(const ValueKey('assistant-send'));
  final note = find.byKey(const ValueKey('assistant-note'));
  testWidgets(
    'cancelling future inference releases token and ignores stale result in new conversation',
    (tester) async {
      final model = _Delayed();
      final store = LocalChatStore.memory();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: AssistantWorkspace(
              store: store,
              model: model,
              onReview: (_) async => false,
            ),
          ),
        ),
      );
      await tester.enterText(note, 'Привет');
      await tester.pump();
      await tester.tap(send);
      await tester.pump();
      expect(find.text('Готовлю ответ…'), findsOneWidget);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(model.cancelled, true);
      expect(find.text('Ответ остановлен.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('assistant-new-chat')));
      await tester.pumpAndSettle();
      model.answer.complete(LocalReply(text: 'Просроченный ответ'));
      await tester.pumpAndSettle();
      expect(find.text('Просроченный ответ'), findsNothing);
      expect(store.summaries, hasLength(1));
      expect(
        store.load(store.summaries.single.id)!.turns.single.kind,
        ChatTurnKind.stopped,
      );
    },
  );
  testWidgets(
    'draft edits remain local; multiple conversations can be restored and deletion needs confirmation',
    (tester) async {
      final store = LocalChatStore.memory();
      var saves = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AssistantWorkspace(
              store: store,
              onReview: (_) async {
                saves++;
                return false;
              },
            ),
          ),
        ),
      );
      await tester.enterText(note, 'Купить чай');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('assistant-edit')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('assistant-edit-title')),
        'Купить зелёный чай',
      );
      await tester.ensureVisible(find.text('Сохранить черновик'));
      await tester.tap(find.text('Сохранить черновик'));
      await tester.pumpAndSettle();
      expect(saves, 0);
      expect(find.text('Купить зелёный чай'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('assistant-new-chat')));
      await tester.pumpAndSettle();
      await tester.enterText(note, 'Привет');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.textContaining('Для беседы нужна'), findsOneWidget);
      expect(find.text('Черновик задачи'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('assistant-history')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Купить чай'));
      await tester.pumpAndSettle();
      expect(find.text('Купить зелёный чай'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('assistant-history')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Удалить диалог').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(store.summaries, hasLength(2));
    },
  );
  testWidgets(
    'narrow screen, accessible type and IME keep composer reachable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.indigo(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.7)),
            child: child!,
          ),
          home: Scaffold(
            body: AssistantWorkspace(onReview: (_) async => false),
          ),
        ),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.enterText(note, 'Позвонить завтра');
      await tester.pumpAndSettle();
      expect(send.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(send).dy, lessThan(381));
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}

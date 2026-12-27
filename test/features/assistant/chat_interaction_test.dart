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
  for (final reduceMotion in [false, true]) {
    testWidgets(
      'composer has a bare 48dp arrow; press and cancellation (reduce motion: $reduceMotion)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.indigo(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
            home: Scaffold(
              body: AssistantWorkspace(onReview: (_) async => false),
            ),
          ),
        );
        final native = find.descendant(
          of: send,
          matching: find.byType(IconButton),
        );
        final icon = find.descendant(
          of: send,
          matching: find.byIcon(Icons.arrow_upward_rounded),
        );
        final transform = find
            .ancestor(of: icon, matching: find.byType(Transform))
            .first;
        double scale() =>
            tester.widget<Transform>(transform).transform.entry(0, 0);
        final control = tester.widget<IconButton>(native);
        expect(control.onPressed, isNull);
        expect(control.tooltip, 'Отправить');
        expect(tester.getSize(native), const Size(48, 48));
        for (final states in <Set<WidgetState>>[
          {},
          {WidgetState.disabled},
          {WidgetState.pressed},
        ]) {
          expect(
            control.style!.backgroundColor!.resolve(states),
            Colors.transparent,
          );
          expect(
            control.style!.overlayColor!.resolve(states),
            Colors.transparent,
          );
          expect(control.style!.side!.resolve(states), BorderSide.none);
        }
        await tester.enterText(note, 'Купить чай');
        await tester.pumpAndSettle();
        expect(tester.widget<IconButton>(native).onPressed, isNotNull);
        final gesture = await tester.startGesture(tester.getCenter(send));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        await tester.pump(const Duration(milliseconds: 90));
        expect(scale(), reduceMotion ? equals(1.0) : lessThan(.99));
        expect(tester.getSize(native), const Size(48, 48));
        await gesture.cancel();
        await tester.pumpAndSettle();
        expect(scale(), 1);
        expect(find.text('Что у вас в планах?'), findsOneWidget);
        expect(tester.widget<TextField>(note).controller!.text, 'Купить чай');
        await tester.tapAt(tester.getTopLeft(send) + const Offset(4, 5));
        await tester.pumpAndSettle();
        expect(find.text('Черновик задачи'), findsOneWidget);
        expect(tester.widget<TextField>(note).controller!.text, isEmpty);
      },
    );
  }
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

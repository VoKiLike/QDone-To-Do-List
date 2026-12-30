import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/presentation/keeper_voice_spectrum.dart';
import 'voice_independent_fixture.dart';

class _BlockedReply implements LocalConversationModel {
  @override
  String get displayName => 'Модель для проверки';
  final entered = <String>[];
  final result = Completer<LocalReply>();
  @override
  Future<LocalReply> reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
  }) async {
    entered.add(input);
    return result.future;
  }
}

void main() {
  testWidgets(
    'A pending explicit task review is not interrupted by dictation',
    (t) async {
      final voice = FixtureVoice(), gate = Completer<bool>();
      var reviews = 0;
      await workspace(
        t,
        voice,
        review: () => ++reviews,
        reviewWait: () => gate.future,
      );
      await t.enterText(noted('assistant-note'), 'Подготовить отчёт');
      await frames(t);
      await press(t, 'assistant-send');
      await press(t, 'assistant-review');
      expect(reviews, 1);
      if (noted('assistant-mic').evaluate().isNotEmpty) {
        await t.tap(noted('assistant-mic'), warnIfMissed: false);
        await frames(t);
      }
      expect(voice.starts, isEmpty);
      gate.complete(false);
      await frames(t);
      expect(noted('assistant-review'), findsOneWidget);
      expect(voice.starts, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets(
    'A pending permission check must not start recording after leaving and returning to the same chat',
    (t) async {
      final voice = FixtureVoice()..permissionProbe = Completer<bool>();
      await workspace(t, voice, auto: true);
      await press(t, 'assistant-new-chat');
      expect(voice.starts, isEmpty);
      await workspace(t, voice, auto: true, visible: false);
      await workspace(t, voice, auto: true, visible: true);
      voice.permissionProbe!.complete(true);
      await frames(t);
      expect(voice.starts, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets(
    'If native exits before final text, or finalization times out, provisional text is not committed',
    (t) async {
      final voice = FixtureVoice();
      await workspace(t, voice);
      await t.enterText(noted('assistant-note'), 'старый текст');
      for (final timeout in [false, true]) {
        await press(t, 'assistant-mic');
        voice.recording();
        await frames(t);
        voice.transcript(partial: 'ненадёжный результат');
        await press(t, 'keeper-voice-finish');
        if (timeout) {
          await t.pump(const Duration(seconds: 31));
        } else {
          voice.event('state', {'state': 'idle'});
        }
        await frames(t);
        expect(composer(t).text, 'старый текст');
        expect(noted('assistant-review'), findsNothing);
        voice.transcript(committed: 'поздно', done: true);
        await frames(t);
        expect(composer(t).text, 'старый текст');
      }
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets(
    'Replacement partials do not accumulate; final inserts only into original selection; duplicate result is ignored',
    (t) async {
      final voice = FixtureVoice(), model = _BlockedReply();
      var writes = 0;
      await workspace(t, voice, model: model, review: () => ++writes);
      await t.enterText(noted('assistant-note'), 'до Старый хвост');
      final c = composer(t);
      c.selection = const TextSelection(baseOffset: 3, extentOffset: 9);
      await press(t, 'assistant-mic');
      voice.recording();
      await frames(t);
      voice.transcript(partial: 'поль');
      await frames(t);
      voice.transcript(partial: 'план');
      await frames(t);
      final rich = t.widget<Text>(noted('keeper-voice-transcript'));
      expect(rich.textSpan!.toPlainText(), 'план');
      expect(model.entered, isEmpty);
      expect(writes, 0);
      await press(t, 'keeper-voice-finish');
      expect(voice.stops, [voice.id]);
      voice.transcript(committed: 'план', done: true);
      await frames(t);
      expect(composer(t).text, 'до план хвост');
      expect(model.entered, isEmpty);
      expect(writes, 0);
      voice.transcript(committed: 'ошибочная повторная доставка', done: true);
      await frames(t);
      expect(composer(t).text, 'до план хвост');
      expect(noted('assistant-review'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets(
    'Cancellation retains exact typed text; late final of old session cannot overwrite next recording',
    (t) async {
      final voice = FixtureVoice();
      await workspace(t, voice);
      await t.enterText(noted('assistant-note'), 'план');
      await press(t, 'assistant-mic');
      voice.recording();
      await frames(t);
      final old = voice.id;
      voice.transcript(partial: 'лишний');
      await frames(t);
      await press(t, 'keeper-voice-cancel');
      expect(voice.cancels, contains(old));
      expect(composer(t).text, 'план');
      await press(t, 'assistant-mic');
      voice.recording();
      await frames(t);
      expect(voice.id, isNot(old));
      voice.transcript(committed: 'лишний', done: true, session: old);
      await frames(t);
      expect(find.byType(KeeperVoiceSpectrumPanel), findsOneWidget);
      expect(find.textContaining('лишний', findRichText: true), findsNothing);
      await press(t, 'keeper-voice-cancel');
      expect(composer(t).text, 'план');
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets(
    'New chat auto-voice is opt-in, no prompt at startup/new-chat without microphone permission',
    (t) async {
      final voice = FixtureVoice();
      await workspace(t, voice, auto: false);
      await press(t, 'assistant-new-chat');
      expect(voice.starts, isEmpty);
      voice.permission = false;
      await workspace(t, voice, auto: true);
      await press(t, 'assistant-new-chat');
      expect(voice.starts, isEmpty);
      voice.permission = true;
      await workspace(t, voice, auto: true);
      expect(voice.starts, isEmpty);
      await press(t, 'assistant-new-chat');
      expect(voice.starts.length, 1);
      expect(voice.starts.single.$2, isFalse);
      await workspace(t, voice, auto: true, visible: false);
      expect(voice.cancels, contains(voice.id));
      await workspace(t, voice, auto: true, visible: true);
      expect(voice.starts.length, 1);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets(
    'Unsupported runtime leaves manual composer available; denial and silent session never send a draft',
    (t) async {
      final absent = FixtureVoice()..available = false;
      await workspace(t, absent);
      expect(noted('assistant-mic'), findsNothing);
      await t.enterText(noted('assistant-note'), 'текст');
      expect(composer(t).text, 'текст');
      await t.pumpWidget(const SizedBox.shrink());
      await absent.stream.close();
      final denied = FixtureVoice()
        ..startError = PlatformException(code: 'permission_denied');
      await workspace(t, denied);
      await t.enterText(noted('assistant-note'), 'мой текст');
      await press(t, 'assistant-mic');
      expect(find.byType(KeeperVoiceSpectrumPanel), findsNothing);
      expect(composer(t).text, 'мой текст');
      expect(noted('assistant-review'), findsNothing);
      denied.startError = null;
      await press(t, 'assistant-mic');
      denied.recording();
      await frames(t);
      await press(t, 'keeper-voice-finish');
      denied.transcript(done: true);
      await frames(t);
      expect(composer(t).text, 'мой текст');
      expect(noted('assistant-review'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await denied.stream.close();
    },
  );
  testWidgets(
    'Background from recording cancels capture, preserves manual draft, resume never reopens mic',
    (t) async {
      final voice = FixtureVoice();
      await workspace(t, voice, auto: true);
      await t.enterText(noted('assistant-note'), 'до паузы');
      await press(t, 'assistant-mic');
      voice.recording();
      await frames(t);
      final old = voice.id;
      voice.transcript(partial: 'не отправлять');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await frames(t);
      expect(voice.cancels, contains(old));
      voice.transcript(committed: 'чужой текст', done: true, session: old);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await frames(t);
      expect(composer(t).text, 'до паузы');
      expect(voice.starts.length, 1);
      expect(noted('assistant-review'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets('Pending KEEPER turn cannot start a second microphone session', (
    t,
  ) async {
    final voice = FixtureVoice(), model = _BlockedReply();
    await workspace(t, voice, model: model);
    await t.enterText(noted('assistant-note'), 'Что такое заметка?');
    await frames(t);
    await press(t, 'assistant-send');
    expect(model.entered.length, 1);
    if (noted('assistant-mic').evaluate().isNotEmpty) {
      await t.tap(noted('assistant-mic'), warnIfMissed: false);
      await frames(t);
    }
    expect(voice.starts, isEmpty);
    model.result.complete(LocalReply(text: 'Ответ'));
    await frames(t, 5);
    expect(noted('assistant-mic'), findsOneWidget);
    expect(voice.starts, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
    await voice.stream.close();
  });
}

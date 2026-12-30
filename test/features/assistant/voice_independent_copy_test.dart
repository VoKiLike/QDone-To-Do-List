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
    'A slow clipboard acknowledgment never marks newer partial text copied',
    (t) async {
      final voice = FixtureVoice();
      final copied = <String>[];
      final acknowledgment = Completer<Object?>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
          return acknowledgment.future;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await workspace(t, voice);
      await press(t, 'assistant-mic');
      voice.recording();
      await frames(t);
      voice.transcript(partial: 'первая версия');
      await frames(t);
      await t.tap(noted('keeper-voice-copy'));
      await t.pump();
      expect(copied, ['первая версия']);
      voice.transcript(partial: 'новая версия');
      await frames(t);
      acknowledgment.complete(null);
      await frames(t);
      expect(find.byTooltip('Скопировать текст диктовки'), findsOneWidget);
      expect(find.byTooltip('Скопировано'), findsNothing);
      await press(t, 'keeper-voice-cancel');
      expect(composer(t).text, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );

  testWidgets(
    'Voice transcript copy is explicit, snapshots latest partial, never submits or changes the composer',
    (t) async {
      final voice = FixtureVoice(), model = _BlockedReply();
      var writes = 0;
      final copied = <String>[];
      var denied = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (denied) throw PlatformException(code: 'clipboard_unavailable');
          final args = call.arguments as Map;
          copied.add(args['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await workspace(t, voice, model: model, review: () => ++writes);
      await t.enterText(noted('assistant-note'), 'мой исходный текст');
      await press(t, 'assistant-mic');
      voice.recording();
      await frames(t);
      expect(copied, isEmpty);
      voice.transcript(committed: 'Подготовить отчёт', partial: 'на сегодня');
      await frames(t);
      await press(t, 'keeper-voice-copy');
      expect(copied, ['Подготовить отчёт на сегодня']);
      expect(find.byTooltip('Скопировано'), findsOneWidget);
      expect(find.byType(KeeperVoiceSpectrumPanel), findsOneWidget);
      expect(model.entered, isEmpty);
      expect(voice.stops, isEmpty);
      expect(writes, 0);
      voice.transcript(committed: 'Подготовить отчёт', partial: 'на завтра');
      await frames(t);
      expect(find.byTooltip('Скопировать текст диктовки'), findsOneWidget);
      expect(find.byTooltip('Скопировано'), findsNothing);
      await press(t, 'keeper-voice-copy');
      expect(copied, [
        'Подготовить отчёт на сегодня',
        'Подготовить отчёт на завтра',
      ]);
      expect(model.entered, isEmpty);
      expect(voice.cancels, isEmpty);
      denied = true;
      await press(t, 'keeper-voice-copy');
      expect(copied.length, 2);
      expect(find.byType(KeeperVoiceSpectrumPanel), findsOneWidget);
      expect(voice.stops, isEmpty);
      expect(writes, 0);
      expect(
        find.text('Не удалось скопировать текст диктовки'),
        findsOneWidget,
      );
      await t.pump(const Duration(seconds: 5));
      await frames(t);
      await press(t, 'keeper-voice-cancel');
      expect(composer(t).text, 'мой исходный текст');
      expect(model.entered, isEmpty);
      expect(writes, 0);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
  testWidgets(
    'Voice copy requires transcript; ending dictation still leaves text for manual submission',
    (t) async {
      final voice = FixtureVoice(), model = _BlockedReply();
      final copied = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await workspace(t, voice, model: model);
      await press(t, 'assistant-mic');
      voice.recording();
      await frames(t);
      expect(noted('keeper-voice-copy'), findsNothing);
      expect(
        copied,
        isEmpty,
        reason:
            'Do not overwrite clipboard with a placeholder or empty transcript',
      );
      voice.transcript(committed: 'Купить хлеб');
      await frames(t);
      await press(t, 'keeper-voice-copy');
      expect(copied, ['Купить хлеб']);
      await press(t, 'keeper-voice-finish');
      expect(voice.stops.length, 1);
      voice.transcript(committed: 'Купить хлеб завтра', done: true);
      await frames(t);
      expect(composer(t).text, 'Купить хлеб завтра');
      expect(model.entered, isEmpty);
      expect(copied, ['Купить хлеб']);
      expect(noted('assistant-review'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await voice.stream.close();
    },
  );
}

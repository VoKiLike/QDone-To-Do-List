import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'voice_independent_fixture.dart';

class _HistoryModel implements LocalConversationModel {
  final inputs = <String>[];
  @override
  String get displayName => 'Кипер Lite';
  @override
  Future<LocalReply> reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
  }) async {
    inputs.add(input);
    return LocalReply(text: 'Ответ предыдущего диалога');
  }
}

void main() {
  testWidgets('Dedicated voice studio hides but retains current conversation', (
    t,
  ) async {
    final voice = FixtureVoice(), model = _HistoryModel();
    await workspace(t, voice, model: model);
    await t.enterText(noted('assistant-note'), 'Подготовить отчёт');
    await frames(t);
    await press(t, 'assistant-send');
    await frames(t, 12);
    expect(model.inputs, ['Подготовить отчёт']);
    expect(find.text('Ответ предыдущего диалога'), findsOneWidget);
    final history = t.element(find.byType(ListView));
    await t.enterText(noted('assistant-note'), 'Сохранить мой текст');
    final controller = composer(t);
    controller.selection = const TextSelection.collapsed(offset: 9);
    final before = controller.value;
    await press(t, 'assistant-mic');
    voice.recording();
    voice.transcript(partial: 'пробная диктовка');
    await frames(t);
    expect(find.text('Ответ предыдущего диалога'), findsNothing);
    expect(noted('assistant-note'), findsNothing);
    expect(
      find.byType(ListView, skipOffstage: false).evaluate(),
      contains(history),
    );
    expect(model.inputs, ['Подготовить отчёт']);
    await press(t, 'keeper-voice-cancel');
    expect(t.element(find.byType(ListView)), same(history));
    expect(find.text('Ответ предыдущего диалога'), findsOneWidget);
    expect(composer(t).text, before.text);
    expect(composer(t).selection, before.selection);
    expect(model.inputs, ['Подготовить отчёт']);
    await t.pumpWidget(const SizedBox.shrink());
    await voice.stream.close();
  });
}

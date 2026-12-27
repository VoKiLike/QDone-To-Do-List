import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/local_chat_store.dart';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'thread, edited fields and saved markers survive a fresh store; deletion is scoped',
    () async {
      SharedPreferences.setMockInitialValues({'unrelated': 'untouched'});
      final prefs = await SharedPreferences.getInstance();
      final s = LocalChatStore(prefs);
      final a = ChatThread.empty().append(
        ChatTurn(
          id: 'x',
          input: 'Подготовить урок',
          kind: ChatTurnKind.reply,
          saved: true,
          draft: TaskSuggestion(
            title: 'Урок',
            localDue: DateTime(2026, 1, 1, 10),
            checklist: ['Тема'],
          ),
        ),
      );
      final b = ChatThread.empty().append(
        const ChatTurn(id: 'z', input: 'Другая запись'),
      );
      await Future.wait([s.save(a), s.save(b), s.select(a.id)]);
      final restored = LocalChatStore(prefs);
      expect(restored.summaries.map((i) => i.id), containsAll([a.id, b.id]));
      final turn = restored.load(restored.active)!.turns.single;
      expect(turn.draft!.title, 'Урок');
      expect(turn.draft!.checklist, ['Тема']);
      expect(turn.saved, isTrue);
      expect(turn.draft!.localDue, DateTime(2026, 1, 1, 10));
      expect(restored.load(b.id)!.turns.single.kind, ChatTurnKind.stopped);
      await restored.delete(a.id);
      expect(restored.active, isEmpty);
      expect(restored.load(a.id), isNull);
      expect(restored.load(b.id), isNotNull);
      expect(prefs.getString('unrelated'), 'untouched');
    },
  );
  test('does not silently overwrite corrupted or full transcripts', () async {
    const key = 'qdone.assistant.v1.thread.corrupt';
    SharedPreferences.setMockInitialValues({key: 'bad JSON'});
    final prefs = await SharedPreferences.getInstance();
    final s = LocalChatStore(prefs);
    expect(() => s.load('corrupt'), throwsFormatException);
    expect(prefs.getString(key), 'bad JSON');
    for (var i = 1; i < LocalChatStore.maxThreads; i++) {
      await s.save(
        ChatThread.empty().append(ChatTurn(id: 'm', input: 'Note $i')),
      );
    }
    await expectLater(
      s.save(
        ChatThread.empty().append(const ChatTurn(id: 'new', input: 'one more')),
      ),
      throwsStateError,
    );
    expect(s.summaries, hasLength(LocalChatStore.maxThreads));
    expect(prefs.getString(key), 'bad JSON');
  });
}

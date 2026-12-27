import 'package:qdone/features/assistant/domain/keeper_fields.dart';
import 'package:qdone/features/assistant/domain/local_draft_engine.dart';
import 'package:uuid/uuid.dart';

/// Implement only with a real, initialized *on-device* runtime. This API has
/// no task repository, network client or tools with side effects. Between
/// inference batches the backend should check [stop] and release its session.
abstract interface class LocalConversationModel {
  String get displayName;
  Future<LocalReply> reply({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
  });
}

/// A native adapter can opt into this capability. Profile data is provided in
/// a separate bounded field, never mixed into history or persisted in a turn.
abstract interface class ProfileAwareLocalModel
    implements LocalConversationModel {
  Future<LocalReply> replyWithProfile({
    required List<ChatTurn> history,
    required String input,
    required DateTime localNow,
    required ChatStopToken stop,
    required String? profileData,
  });
}

final class ChatStopToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];
  bool get isCancelled => _cancelled;
  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in _listeners) {
      listener();
    }
    _listeners.clear();
  }
}

final class LocalReply {
  LocalReply({String text = '', this.draft}) : text = text.trim() {
    if ((this.text.isEmpty && draft == null) || this.text.length > 5000) {
      throw const FormatException('Не удалось прочитать ответ помощника.');
    }
  }
  final String text;
  final TaskSuggestion? draft;
}

enum ChatTurnKind { pending, reply, stopped, failed }

final class ChatTurn {
  const ChatTurn({
    required this.id,
    required this.input,
    this.kind = ChatTurnKind.pending,
    this.answer = '',
    this.draft,
    this.saved = false,
    this.discarded = false,
    this.batchId,
    this.batchIndex,
    this.batchCount,
    this.batchCreationId,
    this.readOnlyQuery = false,
  });
  final String id;
  final String input;
  final ChatTurnKind kind;
  final String answer;
  final TaskSuggestion? draft;
  final bool saved;
  final bool discarded;
  final String? batchId;
  final int? batchIndex, batchCount;
  final bool readOnlyQuery;
  final String? batchCreationId;

  ChatTurn update({
    required ChatTurnKind kind,
    String? answer,
    TaskSuggestion? draft,
    bool? saved,
    bool? discarded,
    bool? readOnlyQuery,
  }) => ChatTurn(
    id: id,
    input: input,
    kind: kind,
    answer: answer ?? this.answer,
    draft: draft ?? this.draft,
    saved: saved ?? this.saved,
    discarded: discarded ?? this.discarded,
    batchId: batchId,
    batchIndex: batchIndex,
    batchCount: batchCount,
    batchCreationId: batchCreationId,
    readOnlyQuery: readOnlyQuery ?? this.readOnlyQuery,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'input': input,
    'kind': kind.name,
    'answer': answer,
    'saved': saved,
    'discarded': discarded,
    if (batchId != null) 'batchId': batchId,
    if (batchIndex != null) 'batchIndex': batchIndex,
    if (batchCount != null) 'batchCount': batchCount,
    if (batchCreationId != null) 'batchCreationId': batchCreationId,
    if (readOnlyQuery) 'readOnlyQuery': true,
    if (draft case final d?)
      'draft': {
        'title': d.title,
        if (d.keeper != null) 'keeper': d.keeper!.toJson(),
        'notes': d.notes,
        'due': d.localDue?.toIso8601String(),
        'steps': d.checklist,
      },
  };

  factory ChatTurn.fromJson(Map<String, dynamic> value) {
    final rawDraft = value['draft'] as Map<String, dynamic>?;
    final batchId = value['batchId'] as String?;
    final index = value['batchIndex'] as int?;
    final count = value['batchCount'] as int?;
    final creationId = value['batchCreationId'] as String?;
    bool uuid(String? id) =>
        id != null &&
        RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$').hasMatch(id);
    if (batchId == null
        ? (index != null || count != null || creationId != null)
        : (!uuid(batchId) ||
              count == null ||
              count < 2 ||
              count > 5 ||
              (index == null
                  ? (creationId != null || rawDraft != null)
                  : (index < 1 || index > count || !uuid(creationId))))) {
      throw const FormatException('Некорректная группа карточек.');
    }
    final storedKind = ChatTurnKind.values.byName(value['kind'] as String);
    // App/process death never resumes an old inference or saves a draft.
    return ChatTurn(
      id: value['id'] as String,
      input: value['input'] as String,
      kind: storedKind == ChatTurnKind.pending
          ? ChatTurnKind.stopped
          : storedKind,
      answer: value['answer'] as String,
      saved: value['saved'] as bool,
      discarded: value['discarded'] as bool? ?? false,
      batchId: batchId,
      batchIndex: index,
      batchCount: count,
      batchCreationId: creationId,
      readOnlyQuery: value['readOnlyQuery'] as bool? ?? false,
      draft: rawDraft == null
          ? null
          : TaskSuggestion(
              title: rawDraft['title'] as String,
              keeper: rawDraft['keeper'] == null
                  ? null
                  : KeeperFields.fromJson(
                      rawDraft['keeper'] as Map<String, dynamic>,
                    ),
              notes: rawDraft['notes'] as String,
              localDue: rawDraft['due'] == null
                  ? null
                  : DateTime.parse(rawDraft['due'] as String),
              checklist: (rawDraft['steps'] as List).cast<String>(),
            ),
    );
  }
}

final class ChatThread {
  ChatThread({required this.id, required Iterable<ChatTurn> turns})
    : turns = List.unmodifiable(turns);
  factory ChatThread.empty() =>
      ChatThread(id: const Uuid().v4(), turns: const []);
  final String id;
  final List<ChatTurn> turns;
  String get title {
    if (turns.isEmpty) return 'Новый чат';
    final first = turns.first.input.split('\n').first;
    return first.runes.length > 52
        ? '${String.fromCharCodes(first.runes.take(51))}…'
        : first;
  }

  /// Different tasks can coexist in one conversation. Only the newest turn
  /// carrying a given draft id/revision can act, including after app restart.
  bool isCurrent(ChatTurn turn) {
    final wanted = turn.draft?.keeper;
    if (wanted == null) return !turn.saved && !turn.discarded;
    for (final current in turns.reversed) {
      final same = turn.batchCreationId != null
          ? current.batchCreationId == turn.batchCreationId
          : current.batchCreationId == null &&
                current.draft?.keeper?.id == wanted.id;
      if (!same) continue;
      return current.id == turn.id &&
          current.draft?.keeper?.id == wanted.id &&
          current.draft?.keeper?.revision == wanted.revision &&
          !current.saved &&
          !current.discarded;
    }
    return false;
  }

  /// Latest batch remains addressable while its individual drafts are open.
  String? get latestBatchId =>
      turns.reversed.where((t) => t.batchId != null).firstOrNull?.batchId;

  ChatTurn? batchMember(String batchId, int index) {
    for (final turn in turns.reversed) {
      if (turn.batchId == batchId &&
          turn.batchIndex == index &&
          turn.draft?.keeper != null) {
        return isCurrent(turn) && !turn.saved && !turn.discarded ? turn : null;
      }
    }
    return null;
  }

  bool get requiresBatchTarget {
    // Read-only queries and failed/stopped attempts must not select a member.
    for (final t in turns.reversed) {
      if (t.readOnlyQuery || t.kind != ChatTurnKind.reply) continue;
      if (t.batchId != null) {
        final batch = t.batchId!;
        return turns.any(
          (member) =>
              member.batchId == batch &&
              member.batchIndex != null &&
              batchMember(batch, member.batchIndex!) != null,
        );
      }
      if (t.draft != null) return false;
    }
    return false;
  }

  ChatThread append(ChatTurn turn) =>
      ChatThread(id: id, turns: [...turns, turn]);
  ChatThread replace(ChatTurn turn) => ChatThread(
    id: id,
    turns: [
      for (final old in turns)
        if (old.id == turn.id) turn else old,
    ],
  );
}

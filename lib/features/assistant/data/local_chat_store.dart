import 'dart:convert';
import 'package:qdone/features/assistant/domain/local_chat.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local Preview transcripts, separate from tasks, task backups and alarms.
/// One bounded body per chat; the index only reads small title metadata.
/// Never serialize or decode every conversation during chat/scroll/build.
class LocalChatStore {
  LocalChatStore(this._prefs);
  LocalChatStore.memory() : _prefs = null;
  final SharedPreferences? _prefs;
  final Map<String, String> _memory = {};
  static const _prefix = 'qdone.assistant.v1.';
  static const _body = '${_prefix}thread.';
  static const _label = '${_prefix}title.';
  static const maxThreads = 32;
  static const maxTurns = 48;
  Future<void> _tail = Future.value();

  String? _read(String key) =>
      _prefs == null ? _memory[key] : _prefs.getString(key);
  Set<String> get _keys => _prefs?.getKeys() ?? _memory.keys.toSet();
  bool contains(String id) => _keys.contains('$_body$id');
  String? get active => _read('${_prefix}active');
  List<({String id, String label})> get summaries {
    final keys = _keys
        .where((k) => k.startsWith(_body))
        .map((k) => k.substring(_body.length))
        .toList();
    String meta(String id) => _read('$_label$id') ?? '';
    keys.sort((a, b) => meta(b).compareTo(meta(a)));
    return [
      for (final id in keys)
        (
          id: id,
          label: meta(id).contains('|')
              ? meta(id).substring(meta(id).indexOf('|') + 1)
              : 'Сохранённый диалог',
        ),
    ];
  }

  ChatThread? load(String? id) {
    if (id == null || id.isEmpty) return null;
    final raw = _read('$_body$id');
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw) as List;
      return ChatThread(
        id: id,
        turns: value.map((v) => ChatTurn.fromJson(v as Map<String, dynamic>)),
      );
    } catch (_) {
      throw const FormatException(
        'Этот диалог не удалось прочитать. Его данные сохранены без изменений.',
      );
    }
  }

  Future<void> _ordered(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.catchError((Object _) {});
    return next;
  }

  Future<void> _put(String key, String value) async {
    final prefs = _prefs;
    if (prefs == null) {
      _memory[key] = value;
    } else if (!await prefs.setString(key, value)) {
      throw StateError('Не удалось записать историю.');
    }
  }

  Future<void> _remove(String key) async {
    final prefs = _prefs;
    if (prefs == null) {
      _memory.remove(key);
    } else if (!await prefs.remove(key)) {
      throw StateError('Не удалось удалить диалог.');
    }
  }

  Future<void> select(String? id) =>
      _ordered(() => _put('${_prefix}active', id ?? ''));
  Future<void> save(ChatThread thread) => _ordered(() async {
    if (thread.turns.isEmpty) return;
    if (thread.turns.length > maxTurns ||
        (!contains(thread.id) && summaries.length >= maxThreads)) {
      throw StateError('Лимит локальной истории.');
    }
    await _put(
      '$_body${thread.id}',
      jsonEncode(thread.turns.map((t) => t.toJson()).toList()),
    );
    await _put(
      '$_label${thread.id}',
      '${DateTime.now().microsecondsSinceEpoch}|${thread.title}',
    );
  });

  Future<void> delete(String id) => _ordered(() async {
    await _remove('$_body$id');
    await _remove('$_label$id');
    if (active == id) await _put('${_prefix}active', '');
  });
}

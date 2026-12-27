import 'dart:convert';

/// Explicitly supplied, revocable data: no inferred facts, tasks or chat logs.
final class LocalAssistantProfile {
  const LocalAssistantProfile._(this.name, this.preferences, this.facts);
  static const empty = LocalAssistantProfile._('', '', '');
  static const nameLimit = 48, preferencesLimit = 140, factsLimit = 240;
  final String name, preferences, facts;
  bool get isEmpty => name.isEmpty && preferences.isEmpty && facts.isEmpty;

  factory LocalAssistantProfile({
    String name = '',
    String preferences = '',
    String facts = '',
  }) {
    String field(String s, int max) {
      final clean = s.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();
      if (clean.runes.length > max) {
        throw const FormatException('Текст профиля слишком длинный.');
      }
      return clean;
    }

    return LocalAssistantProfile._(
      field(name, nameLimit),
      field(preferences, preferencesLimit),
      field(facts, factsLimit),
    );
  }

  Map<String, String> toMap() => {
    'name': name,
    'preferences': preferences,
    'facts': facts,
  };

  factory LocalAssistantProfile.fromMap(Map<Object?, Object?>? m) {
    if (m == null) return empty;
    if (['name', 'preferences', 'facts'].any((k) => m[k] is! String)) {
      throw const FormatException('Профиль не удалось прочитать.');
    }
    return LocalAssistantProfile(
      name: m['name']! as String,
      preferences: m['preferences']! as String,
      facts: m['facts']! as String,
    );
  }

  /// A bounded data field, NOT a system message or assistant turn. The adapter
  /// must tokenize as plain text, never with recognition of special tokens.
  String? get inferenceData => isEmpty
      ? null
      : jsonEncode(
          toMap(),
        ).replaceAll('<', r'\u003c').replaceAll('>', r'\u003e');
}

/// Candidate only. Do not fetch it until a real validated runtime is available.
abstract final class LocalModelCandidate {
  static const id = 'Vikhrmodels/Vikhr-Qwen-2.5-0.5B-instruct-GGUF';
  static const revision = 'a2bc2797ec4dd39dd99f20a92f7a05a71c8122bf';
  static const filename = 'Vikhr-Qwen-2.5-0.5B-instruct-Q4_K_M.gguf';
  static const bytes = 397543680;
  static const sha256 =
      '8f45f00da2bcd70205461639e978db7c8245e205c8604cfe2ab7f5430506bf32';
  static const license = 'Apache-2.0';
}

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/assistant/data/voice_input.dart';
import 'package:qdone/features/settings/domain/user_settings.dart';
import 'package:qdone/features/settings/domain/qdone_backup.dart';

void main() {
  test('bounds untrusted platform telemetry and preserves text snapshot', () {
    final event = VoiceInputEvent.fromMap({
      'id': 42,
      'type': 'text',
      'committed': 'не купить',
      'partial': 'молоко',
      'final': true,
      'level': double.nan,
      'bands': [-9, 2, double.infinity, 'x'],
      'wave': [-2, 2, 0.3],
    });
    expect(event.id, 42);
    expect(event.committed, 'не купить');
    expect(event.partial, 'молоко');
    expect(event.isFinal, isTrue);
    expect(event.level, 0);
    expect(event.bands, [0, 1, 0]);
    expect(event.wave, [-1, 1, 0.3]);
  });
  test('device-local opt-in survives preferences but cannot be imported', () {
    expect(UserSettings.fromJson({}).autoStartVoice, isFalse);
    final enabled = const UserSettings().copyWith(autoStartVoice: true);
    expect(UserSettings.fromJson(enabled.toJson()).autoStartVoice, isTrue);
    final exported =
        jsonDecode(QDoneBackup.encode(settings: enabled, tasks: [])) as Map;
    expect(exported['settings'], isNot(contains('autoStartVoice')));
    final imported = QDoneBackup.decode(
      jsonEncode({
        'app': 'QDone',
        'schemaVersion': 4,
        'tasks': [],
        'settings': {'autoStartVoice': true},
      }),
    );
    expect(imported.settingsFor(const UserSettings()).autoStartVoice, isFalse);
    final disabled = QDoneBackup.decode(
      jsonEncode({
        'app': 'QDone',
        'schemaVersion': 4,
        'tasks': [],
        'settings': {'autoStartVoice': false},
      }),
    );
    expect(disabled.settingsFor(enabled).autoStartVoice, isTrue);
  });
}

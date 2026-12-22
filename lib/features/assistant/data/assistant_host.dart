import 'package:flutter/services.dart';
import 'package:qdone/features/assistant/domain/local_profile.dart';

abstract interface class AssistantHost {
  Future<LocalAssistantProfile> readProfile();
  Future<void> saveProfile(LocalAssistantProfile value);
  Future<void> deleteProfile();
  Future<AssistantHardware> hardware();
}

/// No HTTP dependency. Android stores the opt-in profile under noBackupFilesDir.
/// It is not in SharedPreferences, Drift, chat history or the task exporter.
class AndroidAssistantHost implements AssistantHost {
  const AndroidAssistantHost();
  static const _channel = MethodChannel('qdone/assistant_private');
  @override
  Future<LocalAssistantProfile> readProfile() async =>
      LocalAssistantProfile.fromMap(
        await _channel.invokeMapMethod<Object?, Object?>('readProfile'),
      );
  @override
  Future<void> saveProfile(LocalAssistantProfile value) async {
    if (value.isEmpty) return deleteProfile();
    await _channel.invokeMethod<void>('saveProfile', value.toMap());
  }

  @override
  Future<void> deleteProfile() => _channel.invokeMethod<void>('deleteProfile');
  @override
  Future<AssistantHardware> hardware() async => AssistantHardware(
    await _channel.invokeMapMethod<String, Object?>('hardware') ?? {},
  );
}

class AssistantHardware {
  const AssistantHardware(this.values);
  final Map<String, Object?> values;
  String? get description {
    final total = values['ramTotal'],
        available = values['ramAvailable'],
        disk = values['diskAvailable'],
        arch = values['processAbi'];
    if (total is! int || available is! int || disk is! int || arch is! String) {
      return null;
    }
    String gib(int n) =>
        (n / 1073741824).toStringAsFixed(1).replaceFirst('.', ',');
    return '$arch · ОЗУ: ${gib(available)} из ${gib(total)} ГиБ доступно системе. '
        'Свободно на диске: ${gib(disk)} ГиБ.';
  }
}

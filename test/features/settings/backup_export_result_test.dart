import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qdone/features/settings/data/backup_file_service.dart';

class _BackupFile extends BackupFileService {
  _BackupFile({this.system = true});
  final bool system;
  String? saved;

  @override
  bool get supportsSystemFileDialogs => system;

  @override
  Future<String> saveBackupJson(String content, {String? fileName}) async {
    saved = content;
    return '/private/qdone_exports/$fileName';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('qdone/files');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final now = DateTime(2026, 12, 27, 16, 5, 9);
  const raw = '{"app":"QDone","schemaVersion":4,"tasks":[]}';

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('SAF saved in chosen location; also keep local rollback', () async {
    final service = _BackupFile();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(service.saved, raw);
      expect(call.method, 'exportBackup');
      expect(call.arguments['fileName'], 'qdone-backup-20261227-160509.json');
      expect(call.arguments['content'], raw);
      return true;
    });
    final result = await service.exportBackupJson(raw, now: now);
    expect(result.externalSaved, true);
    expect(result.requiresExternalCopy, false);
    expect(result.localPath, startsWith('/private/'));
  });

  test('SAF cancelled or unavailable is not portable export success', () async {
    final service = _BackupFile();
    for (final failure in [false, null, 'exception']) {
      messenger.setMockMethodCallHandler(channel, (_) async {
        if (failure == 'exception') {
          throw PlatformException(code: 'save_failed');
        }
        return failure;
      });
      final result = await service.exportBackupJson(raw, now: now);
      expect(service.saved, raw);
      expect(result.externalSaved, false);
      expect(result.requiresExternalCopy, true);
    }
  });

  test('desktop local backup path remains supported', () async {
    final service = _BackupFile(system: false);
    messenger.setMockMethodCallHandler(channel, (_) async {
      fail('A non-Android export must not call SAF');
    });
    final result = await service.exportBackupJson(raw, now: now);
    expect(result.localPath, startsWith('/private/'));
    expect(result.requiresExternalCopy, false);
    expect(result.offeredSystemDialog, false);
  });
}

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class BackupExportResult {
  const BackupExportResult({
    required this.localPath,
    required this.fileName,
    required this.offeredSystemDialog,
    required this.externalSaved,
  });

  final String localPath;
  final String fileName;
  final bool offeredSystemDialog;
  final bool externalSaved;

  // A private Android copy is deleted with the old app; do not present it
  // as a successful portable export when the SAF operation was canceled.
  bool get requiresExternalCopy => offeredSystemDialog && !externalSaved;
}

class BackupFileService {
  const BackupFileService();

  static const _channel = MethodChannel('qdone/files');

  bool get supportsSystemFileDialogs => Platform.isAndroid;

  Future<String?> pickBackupJson() async {
    if (!supportsSystemFileDialogs) {
      return null;
    }
    return _channel.invokeMethod<String>('importBackup');
  }

  Future<String?> importBackupJson() => pickBackupJson();

  Future<BackupExportResult> exportBackupJson(
    String content, {
    DateTime? now,
  }) async {
    final fileName = _backupFileName(now ?? DateTime.now());
    final localPath = await saveBackupJson(content, fileName: fileName);
    final offeredSystemDialog = supportsSystemFileDialogs;
    var externalSaved = false;
    if (offeredSystemDialog) {
      try {
        externalSaved =
            await _channel.invokeMethod<bool>('exportBackup', <String, Object>{
              'fileName': fileName,
              'content': content,
            }) ??
            false;
      } catch (_) {
        // Keep the private rollback copy, but do not claim portable success.
      }
    }
    return BackupExportResult(
      localPath: localPath,
      fileName: fileName,
      offeredSystemDialog: offeredSystemDialog,
      externalSaved: externalSaved,
    );
  }

  Future<String> saveBackupJson(String content, {String? fileName}) async {
    final directory = await getApplicationDocumentsDirectory();
    final exportDirectory = Directory(
      '${directory.path}${Platform.pathSeparator}qdone_exports',
    );
    await exportDirectory.create(recursive: true);
    final file = File(
      '${exportDirectory.path}${Platform.pathSeparator}'
      '${fileName ?? _backupFileName(DateTime.now())}',
    );
    // Read-back or process recovery must never see a partially written .json.
    final tmp = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(file.path);
    return file.path;
  }

  Future<String?> readLatestLocalBackupJson() async {
    final latest = await latestLocalBackupPath();
    if (latest == null) {
      return null;
    }
    return File(latest).readAsString();
  }

  Future<String?> latestLocalBackupPath() async {
    final directory = await getApplicationDocumentsDirectory();
    final exportDirectory = Directory(
      '${directory.path}${Platform.pathSeparator}qdone_exports',
    );
    if (!await exportDirectory.exists()) {
      return null;
    }
    final files = await exportDirectory
        .list()
        .where((entity) => entity is File && entity.path.endsWith('.json'))
        .cast<File>()
        .toList();
    if (files.isEmpty) {
      return null;
    }
    files.sort((a, b) {
      final aModified = a.lastModifiedSync();
      final bModified = b.lastModifiedSync();
      return bModified.compareTo(aModified);
    });
    return files.first.path;
  }

  String _backupFileName(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return 'qdone-backup-'
        '${value.year}${two(value.month)}${two(value.day)}-'
        '${two(value.hour)}${two(value.minute)}${two(value.second)}.json';
  }
}

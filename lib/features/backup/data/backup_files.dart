import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Where backups go: the system's save and open dialogs (Files / Drive on
/// the phone, Explorer on Windows). Behind an interface so tests need none.
abstract interface class BackupFiles {
  /// Asks where to save; false if the user cancelled.
  Future<bool> save(String fileName, Uint8List bytes);

  /// Asks for a file; null if the user cancelled.
  Future<Uint8List?> pick();
}

class PickerBackupFiles implements BackupFiles {
  const PickerBackupFiles();

  @override
  Future<bool> save(String fileName, Uint8List bytes) async =>
      await FilePicker.saveFile(
        dialogTitle: 'Save backup',
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/json',
      ) !=
      null;

  @override
  Future<Uint8List?> pick() async {
    final file = await FilePicker.pickFile(dialogTitle: 'Choose a backup');
    return file?.readAsBytes();
  }
}

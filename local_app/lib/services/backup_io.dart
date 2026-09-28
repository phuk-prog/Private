import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

abstract interface class BackupIo {
  const BackupIo();

  Future<Directory> temporaryDirectory();
  Future<Directory> applicationSupportDirectory();
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
  });
  Future<String?> pickRestoreFile();
}

class SystemBackupIo implements BackupIo {
  const SystemBackupIo();

  @override
  Future<Directory> temporaryDirectory() => getTemporaryDirectory();

  @override
  Future<Directory> applicationSupportDirectory() =>
      getApplicationSupportDirectory();

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
  }) => FilePicker.saveFile(fileName: fileName, bytes: bytes);

  @override
  Future<String?> pickRestoreFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['sqlite', 'db'],
    );
    return file?.path;
  }
}

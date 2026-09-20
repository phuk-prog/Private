import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'database.dart';

class BackupService {
  static Future<Uri?> exportDatabase(LocalDatabase store) async {
    final source = File(store.path);
    final bytes = await source.readAsBytes();
    final now = DateTime.now();
    final name = 'money-calendar-backup-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.sqlite';
    return FilePicker.saveFile(fileName: name, bytes: Uint8List.fromList(bytes));
  }

  static Future<String?> chooseRestoreFile() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['sqlite', 'db']);
    return file?.path;
  }
}

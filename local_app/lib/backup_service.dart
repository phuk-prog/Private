import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app_metadata.dart';
import 'database.dart';

class BackupPreview {
  final DateTime modified;
  final int recurring;
  final int balances;
  final int debts;
  final int repayments;
  final int bankingAccounts;

  const BackupPreview({
    required this.modified,
    required this.recurring,
    required this.balances,
    required this.debts,
    required this.repayments,
    required this.bankingAccounts,
  });
}

class SafetyBackupEntry {
  final String path;
  final DateTime modified;
  final String reason;
  final int sizeBytes;
  final bool verified;
  final String? verificationError;

  const SafetyBackupEntry({
    required this.path,
    required this.modified,
    required this.reason,
    required this.sizeBytes,
    required this.verified,
    this.verificationError,
  });
}

class BackupService {
  static const int maxRestoreBytes = 250 * 1024 * 1024;

  static Future<String> _verifyCreatedBackup(
    LocalDatabase store,
    File file, {
    String? passphrase,
  }) async {
    store.verifyCreatedBackup(file.path,passphrase:passphrase);
    final digest=await sha256.bind(file.openRead()).first;
    final checksum=digest.toString();
    if(checksum.length!=64){
      throw StateError('Backup checksum generation failed.');
    }
    return checksum;
  }

  static Future<File> _portableCopy(
    LocalDatabase store,
    String passphrase, {
    String? name,
  }) async {
    final temp = await getTemporaryDirectory();
    final file = File(
      '${temp.path}${Platform.pathSeparator}${name ?? 'money-calendar-recovery.sqlite'}',
    );
    if (await file.exists()) await file.delete();
    await store.exportPortableCopy(file.path, passphrase);
    await _verifyCreatedBackup(store,file,passphrase:passphrase);
    return file;
  }

  static Future<Uri?> exportRecoveryBackup(
    LocalDatabase store,
    String passphrase,
  ) async {
    final source = await _portableCopy(
      store,
      passphrase,
      name: 'money-calendar-recovery.sqlite',
    );
    try {
      if (await source.length() > maxRestoreBytes) {
        throw const FormatException(
          'Recovery Backup is too large to export safely in one file.',
        );
      }
      final bytes = await source.readAsBytes();
      final now = DateTime.now();
      final name =
          'money-calendar-recovery-${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')}.sqlite';
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: Uint8List.fromList(bytes),
      );
      if (uri != null) store.setLastBackupAt(now);
      return uri;
    } finally {
      try {
        if (await source.exists()) await source.delete();
      } catch (_) {}
    }
  }

  @Deprecated('Use exportRecoveryBackup')
  static Future<Uri?> exportPortableDatabase(
    LocalDatabase store,
    String passphrase,
  ) =>
      exportRecoveryBackup(store, passphrase);

  static Future<String?> chooseRestoreFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['sqlite', 'db'],
    );
    return file?.path;
  }

  static BackupPreview inspectBackup(
    LocalDatabase store,
    String path, {
    String? passphrase,
  }) {
    final file = File(path);
    if (!file.existsSync()) {
      throw const FormatException('Backup file does not exist.');
    }
    if (file.lengthSync() > maxRestoreBytes) {
      throw const FormatException('Backup file is too large to inspect safely.');
    }
    final counts = store.inspectBackupCounts(path, passphrase: passphrase);
    return BackupPreview(
      modified: file.lastModifiedSync(),
      recurring: counts['recurring'] ?? 0,
      balances: counts['balances'] ?? 0,
      debts: counts['debts'] ?? 0,
      repayments: counts['repayments'] ?? 0,
      bankingAccounts: counts['banking_accounts'] ?? 0,
    );
  }

  static Future<Directory> _safetyDirectory() async {
    final dir = await getApplicationSupportDirectory();
    final safety = Directory(
      '${dir.path}${Platform.pathSeparator}safety_backups',
    );
    await safety.create(recursive: true);
    return safety;
  }

  static String _safetyReason(File file) {
    final name=file.uri.pathSegments.last;
    final match=RegExp(
      r'^money-calendar-(.+)-[0-9]{8}-[0-9]{6}\.sqlite    LocalDatabase store, {
    String reason = 'manual-safety',
  }) async {
    final backupDir = await _safetyDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2,'0')}${now.day.toString().padLeft(2,'0')}-${now.hour.toString().padLeft(2,'0')}${now.minute.toString().padLeft(2,'0')}${now.second.toString().padLeft(2,'0')}';
    final target = File(
      '${backupDir.path}${Platform.pathSeparator}money-calendar-${reason}-${stamp}.sqlite',
    );
    await store.exportEncryptedCopy(target.path);
    final checksum=await _verifyCreatedBackup(store,target);
    await File('${target.path}.sha256').writeAsString(
      '$checksum  ${target.uri.pathSegments.last}\n',
      flush:true,
    );
    if (reason == 'auto') {
      await _retainLatest(backupDir, 2, prefix: 'money-calendar-auto-');
      store.setLastAutomaticBackupAt(now);
    }
    return target;
  }

  static Future<void> createAutomaticBackupIfDue(LocalDatabase store) async {
    final days = store.automaticBackupDays;
    if (days <= 0) return;
    final last = store.lastAutomaticBackupAt;
    final now = DateTime.now();
    if (last != null && now.difference(last).inDays < days) return;
    await createSafetyBackup(store, reason: 'auto');
  }

  static Future<void> _retainLatest(
    Directory dir,
    int count, {
    String? prefix,
  }) async {
    final files = await dir
        .list()
        .where((entry) =>
            entry is File &&
            entry.path.endsWith('.sqlite') &&
            (prefix == null ||
                entry.uri.pathSegments.last.startsWith(prefix)))
        .cast<File>()
        .toList();

    final withTimes = await Future.wait(
      files.map((file) async => (file: file, modified: await file.lastModified())),
    );
    withTimes.sort((a, b) => b.modified.compareTo(a.modified));
    for (final item in withTimes.skip(count)) {
      try {
        await item.file.delete();
      } catch (_) {}
      try {
        final checksum=File('${item.file.path}.sha256');
        if(await checksum.exists())await checksum.delete();
      } catch (_) {}
    }
  }

  static Future<Uri?> exportStartupDiagnosticReport({
    required String phase,
    String? failureType,
  }) async {
    final now=DateTime.now();
    final path=await LocalDatabase.defaultPath();
    final database=File(path);
    final exists=await database.exists();
    final size=exists?await database.length():0;
    final b=StringBuffer()
      ..writeln('Money Calendar startup diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Startup phase: $phase')
      ..writeln('Failure type: ${failureType ?? 'unknown'}')
      ..writeln('Database file present: $exists')
      ..writeln('Database size bytes: $size')
      ..writeln()
      ..writeln(
        'This report deliberately excludes database contents, financial '
        'values, account names, transaction names, PIN data, backup '
        'passphrases and encryption keys.',
      );
    final bytes=Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName:'money-calendar-startup-diagnostics.txt',
      bytes:bytes,
    );
  }

  static Future<Uri?> exportDiagnosticReport(LocalDatabase store) async {
    final now = DateTime.now();
    final integrity = store.verifyIntegrity();
    final b = StringBuffer()
      ..writeln('Money Calendar diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Database schema: ${store.schemaVersion}')
      ..writeln('Database size bytes: ${store.databaseSizeBytes}')
      ..writeln('Database integrity: $integrity')
      ..writeln('PIN enabled: ${store.pinEnabled}')
      ..writeln('Screen privacy: ${store.screenPrivacyEnabled}')
      ..writeln('Theme mode: ${store.themeMode}')
      ..writeln('Brightness level: ${store.brightnessLevel}')
      ..writeln('Text size: ${store.textSize}')
      ..writeln('Layout density: ${store.layoutDensity}')
      ..writeln('Accent colour: ${store.accentColor}')
      ..writeln('High contrast: ${store.highContrast}')
      ..writeln('Reduce animation: ${store.reduceAnimation}')
      ..writeln('Update channel: ${store.updateChannel}')
      ..writeln('Automatic safety backup days: ${store.automaticBackupDays}')
      ..writeln(
        'Last automatic safety backup: ${store.lastAutomaticBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last recovery backup: ${store.lastBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last successful startup: ${store.lastSuccessfulStartup?.toIso8601String() ?? 'unknown'}',
      )
      ..writeln()
      ..writeln(
        'This report deliberately excludes financial amounts, account names, '
        'transaction names, PIN data and encryption keys.',
      );
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-diagnostics.txt',
      bytes: bytes,
    );
  }

  static Future<Uri?> exportCsvReport(LocalDatabase store) async {
    String esc(Object? value) {
      final x = (value ?? '').toString().replaceAll('"', '""');
      return '"$x"';
    }

    final b = StringBuffer();
    b.writeln('section,date,name,amount,details');
    for (final anchor in store.anchors()) {
      b.writeln([
        'balance',
        anchor.date.toIso8601String().split('T').first,
        '',
        anchor.totalCents / 100,
        anchor.note ?? '',
      ].map(esc).join(','));
    }
    for (final recurring in store.recurringPayments()) {
      b.writeln([
        'recurring',
        recurring.startDate?.toIso8601String().split('T').first ?? '',
        recurring.name,
        recurring.amountCents / 100,
        recurring.frequency,
      ].map(esc).join(','));
    }
    for (final debt in store.debts()) {
      b.writeln([
        'debt',
        debt.paymentStartDate.toIso8601String().split('T').first,
        debt.name,
        debt.originalBalanceCents / 100,
        'default ${debt.defaultPaymentCents / 100} ${debt.paymentFrequency}',
      ].map(esc).join(','));
    }
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-report.csv',
      bytes: bytes,
    );
  }
}
,
    ).firstMatch(name);
    return match?.group(1)??'unknown';
  }

  static Future<SafetyBackupEntry> _inspectSafetyBackupEntry(
    LocalDatabase store,
    File file,
  ) async {
    String? error;
    var verified=false;
    try{
      final checksumFile=File('${file.path}.sha256');
      if(!await checksumFile.exists()){
        throw const FormatException('Checksum file is missing.');
      }
      final checksumText=(await checksumFile.readAsString()).trim();
      final expected=checksumText.split(RegExp(r'\s+')).first.toLowerCase();
      if(!RegExp(r'^[0-9a-f]{64}    LocalDatabase store, {
    String reason = 'manual-safety',
  }) async {
    final backupDir = await _safetyDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2,'0')}${now.day.toString().padLeft(2,'0')}-${now.hour.toString().padLeft(2,'0')}${now.minute.toString().padLeft(2,'0')}${now.second.toString().padLeft(2,'0')}';
    final target = File(
      '${backupDir.path}${Platform.pathSeparator}money-calendar-${reason}-${stamp}.sqlite',
    );
    await store.exportEncryptedCopy(target.path);
    final checksum=await _verifyCreatedBackup(store,target);
    await File('${target.path}.sha256').writeAsString(
      '$checksum  ${target.uri.pathSegments.last}\n',
      flush:true,
    );
    if (reason == 'auto') {
      await _retainLatest(backupDir, 2, prefix: 'money-calendar-auto-');
      store.setLastAutomaticBackupAt(now);
    }
    return target;
  }

  static Future<void> createAutomaticBackupIfDue(LocalDatabase store) async {
    final days = store.automaticBackupDays;
    if (days <= 0) return;
    final last = store.lastAutomaticBackupAt;
    final now = DateTime.now();
    if (last != null && now.difference(last).inDays < days) return;
    await createSafetyBackup(store, reason: 'auto');
  }

  static Future<void> _retainLatest(
    Directory dir,
    int count, {
    String? prefix,
  }) async {
    final files = await dir
        .list()
        .where((entry) =>
            entry is File &&
            entry.path.endsWith('.sqlite') &&
            (prefix == null ||
                entry.uri.pathSegments.last.startsWith(prefix)))
        .cast<File>()
        .toList();

    final withTimes = await Future.wait(
      files.map((file) async => (file: file, modified: await file.lastModified())),
    );
    withTimes.sort((a, b) => b.modified.compareTo(a.modified));
    for (final item in withTimes.skip(count)) {
      try {
        await item.file.delete();
      } catch (_) {}
      try {
        final checksum=File('${item.file.path}.sha256');
        if(await checksum.exists())await checksum.delete();
      } catch (_) {}
    }
  }

  static Future<Uri?> exportStartupDiagnosticReport({
    required String phase,
    String? failureType,
  }) async {
    final now=DateTime.now();
    final path=await LocalDatabase.defaultPath();
    final database=File(path);
    final exists=await database.exists();
    final size=exists?await database.length():0;
    final b=StringBuffer()
      ..writeln('Money Calendar startup diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Startup phase: $phase')
      ..writeln('Failure type: ${failureType ?? 'unknown'}')
      ..writeln('Database file present: $exists')
      ..writeln('Database size bytes: $size')
      ..writeln()
      ..writeln(
        'This report deliberately excludes database contents, financial '
        'values, account names, transaction names, PIN data, backup '
        'passphrases and encryption keys.',
      );
    final bytes=Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName:'money-calendar-startup-diagnostics.txt',
      bytes:bytes,
    );
  }

  static Future<Uri?> exportDiagnosticReport(LocalDatabase store) async {
    final now = DateTime.now();
    final integrity = store.verifyIntegrity();
    final b = StringBuffer()
      ..writeln('Money Calendar diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Database schema: ${store.schemaVersion}')
      ..writeln('Database size bytes: ${store.databaseSizeBytes}')
      ..writeln('Database integrity: $integrity')
      ..writeln('PIN enabled: ${store.pinEnabled}')
      ..writeln('Screen privacy: ${store.screenPrivacyEnabled}')
      ..writeln('Theme mode: ${store.themeMode}')
      ..writeln('Brightness level: ${store.brightnessLevel}')
      ..writeln('Text size: ${store.textSize}')
      ..writeln('Layout density: ${store.layoutDensity}')
      ..writeln('Accent colour: ${store.accentColor}')
      ..writeln('High contrast: ${store.highContrast}')
      ..writeln('Reduce animation: ${store.reduceAnimation}')
      ..writeln('Update channel: ${store.updateChannel}')
      ..writeln('Automatic safety backup days: ${store.automaticBackupDays}')
      ..writeln(
        'Last automatic safety backup: ${store.lastAutomaticBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last recovery backup: ${store.lastBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last successful startup: ${store.lastSuccessfulStartup?.toIso8601String() ?? 'unknown'}',
      )
      ..writeln()
      ..writeln(
        'This report deliberately excludes financial amounts, account names, '
        'transaction names, PIN data and encryption keys.',
      );
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-diagnostics.txt',
      bytes: bytes,
    );
  }

  static Future<Uri?> exportCsvReport(LocalDatabase store) async {
    String esc(Object? value) {
      final x = (value ?? '').toString().replaceAll('"', '""');
      return '"$x"';
    }

    final b = StringBuffer();
    b.writeln('section,date,name,amount,details');
    for (final anchor in store.anchors()) {
      b.writeln([
        'balance',
        anchor.date.toIso8601String().split('T').first,
        '',
        anchor.totalCents / 100,
        anchor.note ?? '',
      ].map(esc).join(','));
    }
    for (final recurring in store.recurringPayments()) {
      b.writeln([
        'recurring',
        recurring.startDate?.toIso8601String().split('T').first ?? '',
        recurring.name,
        recurring.amountCents / 100,
        recurring.frequency,
      ].map(esc).join(','));
    }
    for (final debt in store.debts()) {
      b.writeln([
        'debt',
        debt.paymentStartDate.toIso8601String().split('T').first,
        debt.name,
        debt.originalBalanceCents / 100,
        'default ${debt.defaultPaymentCents / 100} ${debt.paymentFrequency}',
      ].map(esc).join(','));
    }
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-report.csv',
      bytes: bytes,
    );
  }
}
).hasMatch(expected)){
        throw const FormatException('Checksum file is invalid.');
      }
      final actual=(await sha256.bind(file.openRead()).first).toString();
      if(actual!=expected){
        throw const FormatException('Backup checksum does not match.');
      }
      store.verifyCreatedBackup(file.path);
      verified=true;
    }catch(e){
      error=e.toString();
    }
    return SafetyBackupEntry(
      path:file.path,
      modified:await file.lastModified(),
      reason:_safetyReason(file),
      sizeBytes:await file.length(),
      verified:verified,
      verificationError:error,
    );
  }

  static Future<List<SafetyBackupEntry>> listSafetyBackups(
    LocalDatabase store,
  ) async {
    final dir=await _safetyDirectory();
    final files=await dir
        .list()
        .where((entry)=>entry is File&&entry.path.endsWith('.sqlite'))
        .cast<File>()
        .toList();
    final entries=<SafetyBackupEntry>[];
    for(final file in files){
      entries.add(await _inspectSafetyBackupEntry(store,file));
    }
    entries.sort((a,b)=>b.modified.compareTo(a.modified));
    return entries;
  }

  static Future<SafetyBackupEntry> verifySafetyBackup(
    LocalDatabase store,
    SafetyBackupEntry entry,
  ) async {
    final file=File(entry.path);
    if(!await file.exists()){
      return SafetyBackupEntry(
        path:entry.path,
        modified:entry.modified,
        reason:entry.reason,
        sizeBytes:entry.sizeBytes,
        verified:false,
        verificationError:'Backup file is missing.',
      );
    }
    return _inspectSafetyBackupEntry(store,file);
  }

  static Future<void> deleteSafetyBackup(SafetyBackupEntry entry) async {
    final dir=await _safetyDirectory();
    final root='${dir.absolute.path}${Platform.pathSeparator}';
    final file=File(entry.path).absolute;
    if(!file.path.startsWith(root)){
      throw const FormatException('Safety Backup path is outside app storage.');
    }
    if(await file.exists())await file.delete();
    final checksum=File('${file.path}.sha256');
    if(await checksum.exists())await checksum.delete();
  }

  static Future<File> createSafetyBackup(
    LocalDatabase store, {
    String reason = 'manual-safety',
  }) async {
    final backupDir = await _safetyDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2,'0')}${now.day.toString().padLeft(2,'0')}-${now.hour.toString().padLeft(2,'0')}${now.minute.toString().padLeft(2,'0')}${now.second.toString().padLeft(2,'0')}';
    final target = File(
      '${backupDir.path}${Platform.pathSeparator}money-calendar-${reason}-${stamp}.sqlite',
    );
    await store.exportEncryptedCopy(target.path);
    final checksum=await _verifyCreatedBackup(store,target);
    await File('${target.path}.sha256').writeAsString(
      '$checksum  ${target.uri.pathSegments.last}\n',
      flush:true,
    );
    if (reason == 'auto') {
      await _retainLatest(backupDir, 2, prefix: 'money-calendar-auto-');
      store.setLastAutomaticBackupAt(now);
    }
    return target;
  }

  static Future<void> createAutomaticBackupIfDue(LocalDatabase store) async {
    final days = store.automaticBackupDays;
    if (days <= 0) return;
    final last = store.lastAutomaticBackupAt;
    final now = DateTime.now();
    if (last != null && now.difference(last).inDays < days) return;
    await createSafetyBackup(store, reason: 'auto');
  }

  static Future<void> _retainLatest(
    Directory dir,
    int count, {
    String? prefix,
  }) async {
    final files = await dir
        .list()
        .where((entry) =>
            entry is File &&
            entry.path.endsWith('.sqlite') &&
            (prefix == null ||
                entry.uri.pathSegments.last.startsWith(prefix)))
        .cast<File>()
        .toList();

    final withTimes = await Future.wait(
      files.map((file) async => (file: file, modified: await file.lastModified())),
    );
    withTimes.sort((a, b) => b.modified.compareTo(a.modified));
    for (final item in withTimes.skip(count)) {
      try {
        await item.file.delete();
      } catch (_) {}
      try {
        final checksum=File('${item.file.path}.sha256');
        if(await checksum.exists())await checksum.delete();
      } catch (_) {}
    }
  }

  static Future<Uri?> exportStartupDiagnosticReport({
    required String phase,
    String? failureType,
  }) async {
    final now=DateTime.now();
    final path=await LocalDatabase.defaultPath();
    final database=File(path);
    final exists=await database.exists();
    final size=exists?await database.length():0;
    final b=StringBuffer()
      ..writeln('Money Calendar startup diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Startup phase: $phase')
      ..writeln('Failure type: ${failureType ?? 'unknown'}')
      ..writeln('Database file present: $exists')
      ..writeln('Database size bytes: $size')
      ..writeln()
      ..writeln(
        'This report deliberately excludes database contents, financial '
        'values, account names, transaction names, PIN data, backup '
        'passphrases and encryption keys.',
      );
    final bytes=Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName:'money-calendar-startup-diagnostics.txt',
      bytes:bytes,
    );
  }

  static Future<Uri?> exportDiagnosticReport(LocalDatabase store) async {
    final now = DateTime.now();
    final integrity = store.verifyIntegrity();
    final b = StringBuffer()
      ..writeln('Money Calendar diagnostic report')
      ..writeln('Generated: ${now.toIso8601String()}')
      ..writeln('App: $appDisplayVersion')
      ..writeln('Platform: ${Platform.operatingSystem}')
      ..writeln('Database schema: ${store.schemaVersion}')
      ..writeln('Database size bytes: ${store.databaseSizeBytes}')
      ..writeln('Database integrity: $integrity')
      ..writeln('PIN enabled: ${store.pinEnabled}')
      ..writeln('Screen privacy: ${store.screenPrivacyEnabled}')
      ..writeln('Theme mode: ${store.themeMode}')
      ..writeln('Brightness level: ${store.brightnessLevel}')
      ..writeln('Text size: ${store.textSize}')
      ..writeln('Layout density: ${store.layoutDensity}')
      ..writeln('Accent colour: ${store.accentColor}')
      ..writeln('High contrast: ${store.highContrast}')
      ..writeln('Reduce animation: ${store.reduceAnimation}')
      ..writeln('Update channel: ${store.updateChannel}')
      ..writeln('Automatic safety backup days: ${store.automaticBackupDays}')
      ..writeln(
        'Last automatic safety backup: ${store.lastAutomaticBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last recovery backup: ${store.lastBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last successful startup: ${store.lastSuccessfulStartup?.toIso8601String() ?? 'unknown'}',
      )
      ..writeln()
      ..writeln(
        'This report deliberately excludes financial amounts, account names, '
        'transaction names, PIN data and encryption keys.',
      );
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-diagnostics.txt',
      bytes: bytes,
    );
  }

  static Future<Uri?> exportCsvReport(LocalDatabase store) async {
    String esc(Object? value) {
      final x = (value ?? '').toString().replaceAll('"', '""');
      return '"$x"';
    }

    final b = StringBuffer();
    b.writeln('section,date,name,amount,details');
    for (final anchor in store.anchors()) {
      b.writeln([
        'balance',
        anchor.date.toIso8601String().split('T').first,
        '',
        anchor.totalCents / 100,
        anchor.note ?? '',
      ].map(esc).join(','));
    }
    for (final recurring in store.recurringPayments()) {
      b.writeln([
        'recurring',
        recurring.startDate?.toIso8601String().split('T').first ?? '',
        recurring.name,
        recurring.amountCents / 100,
        recurring.frequency,
      ].map(esc).join(','));
    }
    for (final debt in store.debts()) {
      b.writeln([
        'debt',
        debt.paymentStartDate.toIso8601String().split('T').first,
        debt.name,
        debt.originalBalanceCents / 100,
        'default ${debt.defaultPaymentCents / 100} ${debt.paymentFrequency}',
      ].map(esc).join(','));
    }
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return FilePicker.saveFile(
      fileName: 'money-calendar-report.csv',
      bytes: bytes,
    );
  }
}

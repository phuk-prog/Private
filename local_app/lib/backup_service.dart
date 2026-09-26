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

class BackupVerificationResult {
  final DateTime verifiedAt;
  final int schemaVersion;
  final int sizeBytes;
  final String checksumSha256;

  const BackupVerificationResult({
    required this.verifiedAt,
    required this.schemaVersion,
    required this.sizeBytes,
    required this.checksumSha256,
  });
}

class BackupService {
  static const int maxRestoreBytes = 250 * 1024 * 1024;
  static const int maxSafetyBackups = 12;
  static const int maxAutomaticSafetyBackups = 2;

  static Future<BackupVerificationResult> verifyBackupFile(
    LocalDatabase store,
    File file, {
    String? passphrase,
  }) async {
    if(!await file.exists()){
      throw const FormatException('Backup file does not exist.');
    }
    final size=await file.length();
    if(size<=0){
      throw const FormatException('Backup file is empty.');
    }
    final details=store.verifyBackupDatabase(
      file.path,
      passphrase:passphrase,
    );
    final digest=await sha256.bind(file.openRead()).first;
    return BackupVerificationResult(
      verifiedAt:DateTime.now(),
      schemaVersion:details['schema_version'] as int,
      sizeBytes:size,
      checksumSha256:digest.toString(),
    );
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
      BackupVerificationResult verification;
      try{
        verification=await verifyBackupFile(
          store,
          source,
          passphrase:passphrase,
        );
      }catch(_){
        store.setRecoveryBackupVerification(healthy:false);
        rethrow;
      }
      final bytes = await source.readAsBytes();
      final now = DateTime.now();
      final name =
          'money-calendar-recovery-${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')}.sqlite';
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: Uint8List.fromList(bytes),
      );
      if (uri != null) {
        store.setLastBackupAt(now);
        store.setRecoveryBackupVerification(
          healthy:true,
          verifiedAt:verification.verifiedAt,
          checksumSha256:verification.checksumSha256,
        );
      }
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
    store.verifyBackupDatabase(path,passphrase:passphrase);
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
    BackupVerificationResult verification;
    try{
      verification=await verifyBackupFile(store,target);
    }catch(_){
      store.setSafetyBackupVerification(healthy:false);
      try{
        if(await target.exists())await target.delete();
      }catch(_){}
      rethrow;
    }
    if (reason == 'auto') {
      await _retainLatest(
        backupDir,
        maxAutomaticSafetyBackups,
        prefix: 'money-calendar-auto-',
      );
      store.setLastAutomaticBackupAt(now);
    }
    await _retainLatest(backupDir,maxSafetyBackups);
    store.setSafetyBackupVerification(
      healthy:true,
      verifiedAt:verification.verifiedAt,
      checksumSha256:verification.checksumSha256,
    );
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
    }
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
      ..writeln('Safety backup health: ${store.safetyBackupHealth}')
      ..writeln(
        'Last verified safety backup: '
        '${store.lastVerifiedSafetyBackupAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln('Recovery backup health: ${store.recoveryBackupHealth}')
      ..writeln(
        'Last verified recovery backup: '
        '${store.lastVerifiedRecoveryBackupAt?.toIso8601String() ?? 'never'}',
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

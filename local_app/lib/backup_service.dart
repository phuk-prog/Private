import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'app/app_metadata.dart';
import 'database.dart';
import 'services/backup_io.dart';

class BackupPreview {
  final DateTime modified;
  final int schemaVersion;
  final int recurring;
  final int preservedOccurrences;
  final int oneOffs;
  final int balances;
  final int accounts;
  final int accountEntries;
  final int reconciliations;
  final int debts;
  final int repayments;
  final int debtPaymentChanges;
  final int debtBalanceCorrections;
  final int holidays;
  final int bankingAccounts;

  const BackupPreview({
    required this.modified,
    required this.schemaVersion,
    required this.recurring,
    required this.preservedOccurrences,
    required this.oneOffs,
    required this.balances,
    required this.accounts,
    required this.accountEntries,
    required this.reconciliations,
    required this.debts,
    required this.repayments,
    required this.debtPaymentChanges,
    required this.debtBalanceCorrections,
    required this.holidays,
    required this.bankingAccounts,
  });
}

class BackupService {
  static const int maxRestoreBytes = 250 * 1024 * 1024;

  static Future<String> _verifyCreatedBackup(
    LocalDatabase store,
    File file, {
    String? passphrase,
  }) async {
    store.verifyCreatedBackup(file.path, passphrase: passphrase);
    final digest = await sha256.bind(file.openRead()).first;
    final checksum = digest.toString();
    if (checksum.length != 64) {
      throw StateError('Backup checksum generation failed.');
    }
    return checksum;
  }

  static Future<File> _portableCopy(
    LocalDatabase store,
    String passphrase, {
    String? name,
    BackupIo io = const SystemBackupIo(),
  }) async {
    final temp = await io.temporaryDirectory();
    final file = File(
      '${temp.path}${Platform.pathSeparator}${name ?? 'money-calendar-recovery.sqlite'}',
    );
    if (await file.exists()) await file.delete();
    await store.exportPortableCopy(file.path, passphrase);
    await _verifyCreatedBackup(store, file, passphrase: passphrase);
    return file;
  }

  static Future<Uri?> exportRecoveryBackup(
    LocalDatabase store,
    String passphrase, {
    BackupIo io = const SystemBackupIo(),
  }) async {
    final source = await _portableCopy(
      store,
      passphrase,
      name: 'money-calendar-recovery.sqlite',
      io: io,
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
          'money-calendar-recovery-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.sqlite';
      final uri = await io.saveFile(
        fileName: name,
        // File.readAsBytes already returns Uint8List. Reuse it rather than
        // allocating a second full encrypted-backup buffer.
        bytes: bytes,
      );
      if (uri != null) store.setLastBackupAt(now);
      return uri;
    } finally {
      try {
        if (await source.exists()) await source.delete();
      } catch (_) {}
    }
  }

  /// Creates a verified, client-side encrypted Recovery Backup staging file.
  /// Intended for provider-neutral online transports; callers must delete the
  /// returned temporary file after upload.
  static Future<File> createEncryptedRecoveryStaging(
    LocalDatabase store,
    String passphrase, {
    String? name,
    BackupIo io = const SystemBackupIo(),
  }) => _portableCopy(
    store,
    passphrase,
    name: name ?? 'money-calendar-online-recovery.sqlite',
    io: io,
  );

  @Deprecated('Use exportRecoveryBackup')
  static Future<Uri?> exportPortableDatabase(
    LocalDatabase store,
    String passphrase,
  ) => exportRecoveryBackup(store, passphrase);

  static Future<String?> chooseRestoreFile({
    BackupIo io = const SystemBackupIo(),
  }) => io.pickRestoreFile();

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
      throw const FormatException(
        'Backup file is too large to inspect safely.',
      );
    }
    final counts = store.inspectBackupCounts(path, passphrase: passphrase);
    return BackupPreview(
      modified: file.lastModifiedSync(),
      schemaVersion: counts['schema_version'] ?? 0,
      recurring: counts['recurring'] ?? 0,
      preservedOccurrences: counts['payment_occurrences'] ?? 0,
      oneOffs: counts['one_offs'] ?? 0,
      balances: counts['balances'] ?? 0,
      accounts: counts['accounts'] ?? 0,
      accountEntries: counts['account_entries'] ?? 0,
      reconciliations: counts['reconciliations'] ?? 0,
      debts: counts['debts'] ?? 0,
      repayments: counts['repayments'] ?? 0,
      debtPaymentChanges: counts['debt_payment_changes'] ?? 0,
      debtBalanceCorrections: counts['debt_balance_anchors'] ?? 0,
      holidays: counts['holidays'] ?? 0,
      bankingAccounts: counts['banking_accounts'] ?? 0,
    );
  }

  static Future<Directory> _safetyDirectory(BackupIo io) async {
    final dir = await io.applicationSupportDirectory();
    final safety = Directory(
      '${dir.path}${Platform.pathSeparator}safety_backups',
    );
    await safety.create(recursive: true);
    return safety;
  }

  static Future<File> createSafetyBackup(
    LocalDatabase store, {
    String reason = 'manual-safety',
    BackupIo io = const SystemBackupIo(),
  }) async {
    final backupDir = await _safetyDirectory(io);
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final target = File(
      '${backupDir.path}${Platform.pathSeparator}money-calendar-${reason}-${stamp}.sqlite',
    );
    await store.exportEncryptedCopy(target.path);
    final checksum = await _verifyCreatedBackup(store, target);
    await File('${target.path}.sha256').writeAsString(
      '$checksum  ${target.uri.pathSegments.last}\n',
      flush: true,
    );
    if (reason == 'auto') {
      await _retainLatest(backupDir, 2, prefix: 'money-calendar-auto-');
      store.setLastAutomaticBackupAt(now);
    } else if (reason.startsWith('before-')) {
      // Pre-destructive rollback points are intentionally separate from
      // user-created/manual Safety Backups and passphrase Recovery Backups.
      // Keep a deeper local rollback window without allowing stale copies to
      // grow without bound.
      await _retainLatest(backupDir, 10, prefix: 'money-calendar-before-');
    }
    return target;
  }

  static Future<void> createAutomaticBackupIfDue(
    LocalDatabase store, {
    BackupIo io = const SystemBackupIo(),
  }) async {
    final days = store.automaticBackupDays;
    if (days <= 0) return;
    final last = store.lastAutomaticBackupAt;
    final now = DateTime.now();
    if (last != null && now.difference(last).inDays < days) return;
    final integrity = store.verifyIntegrity();
    if (integrity != 'ok') {
      throw StateError(
        'Automatic Safety Backup skipped: database integrity failed ($integrity).',
      );
    }
    await createSafetyBackup(store, reason: 'auto', io: io);
  }

  static Future<void> _retainLatest(
    Directory dir,
    int count, {
    String? prefix,
  }) async {
    final files = await dir
        .list()
        .where(
          (entry) =>
              entry is File &&
              entry.path.endsWith('.sqlite') &&
              (prefix == null ||
                  entry.uri.pathSegments.last.startsWith(prefix)),
        )
        .cast<File>()
        .toList();

    final withTimes = await Future.wait(
      files.map(
        (file) async => (file: file, modified: await file.lastModified()),
      ),
    );
    withTimes.sort((a, b) => b.modified.compareTo(a.modified));
    for (final item in withTimes.skip(count)) {
      try {
        await item.file.delete();
      } catch (_) {}
      try {
        final checksum = File('${item.file.path}.sha256');
        if (await checksum.exists()) await checksum.delete();
      } catch (_) {}
    }
  }

  static Future<Uri?> exportStartupDiagnosticReport({
    required String phase,
    String? failureType,
    String? databasePath,
    BackupIo io = const SystemBackupIo(),
  }) async {
    final now = DateTime.now();
    final path = databasePath ?? await LocalDatabase.defaultPath();
    final database = File(path);
    final exists = await database.exists();
    final size = exists ? await database.length() : 0;
    final b = StringBuffer()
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
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return io.saveFile(
      fileName: 'money-calendar-startup-diagnostics.txt',
      bytes: bytes,
    );
  }

  static Future<Uri?> exportDiagnosticReport(
    LocalDatabase store, {
    BackupIo io = const SystemBackupIo(),
  }) async {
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
    return io.saveFile(
      fileName: 'money-calendar-diagnostics.txt',
      bytes: bytes,
    );
  }

  static Future<Uri?> exportCsvReport(
    LocalDatabase store, {
    BackupIo io = const SystemBackupIo(),
  }) async {
    String esc(Object? value) {
      final x = (value ?? '').toString().replaceAll('"', '""');
      return '"$x"';
    }

    final b = StringBuffer();
    b.writeln('section,date,name,amount,details');
    for (final anchor in store.anchors()) {
      b.writeln(
        [
          'balance',
          anchor.date.toIso8601String().split('T').first,
          '',
          anchor.totalCents / 100,
          anchor.note ?? '',
        ].map(esc).join(','),
      );
    }
    for (final recurring in store.recurringPayments()) {
      b.writeln(
        [
          'recurring',
          recurring.startDate?.toIso8601String().split('T').first ?? '',
          recurring.name,
          recurring.amountCents / 100,
          recurring.frequency,
        ].map(esc).join(','),
      );
    }
    for (final debt in store.debts()) {
      b.writeln(
        [
          'debt',
          debt.paymentStartDate.toIso8601String().split('T').first,
          debt.name,
          debt.originalBalanceCents / 100,
          'default ${debt.defaultPaymentCents / 100} ${debt.paymentFrequency}',
        ].map(esc).join(','),
      );
    }
    final bytes = Uint8List.fromList(utf8.encode(b.toString()));
    return io.saveFile(fileName: 'money-calendar-report.csv', bytes: bytes);
  }
}

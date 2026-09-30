import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/backup_service.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/services/backup_io.dart';

class _FakeBackupIo implements BackupIo {
  _FakeBackupIo(this.root);

  final Directory root;
  String? restorePath;
  String? lastFileName;
  Uint8List? lastBytes;

  @override
  Future<Directory> temporaryDirectory() async => root;

  @override
  Future<Directory> applicationSupportDirectory() async => root;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    lastFileName = fileName;
    lastBytes = Uint8List.fromList(bytes);
    final file = File(root.path + Platform.pathSeparator + fileName);
    await file.writeAsBytes(bytes, flush: true);
    return file.uri;
  }

  @override
  Future<String?> pickRestoreFile() async => restorePath;
}

void main() {
  late Directory dir;
  late LocalDatabase store;
  late _FakeBackupIo io;
  const key =
      '1111111111111111111111111111111111111111111111111111111111111111';

  File file(String name) => File(dir.path + Platform.pathSeparator + name);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('money_calendar_backup_service_');
    io = _FakeBackupIo(dir);
    store = await LocalDatabase.openAtPath(
      file('live.sqlite').path,
      encryptionHexKey: key,
    );
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('backup inspection reports protected data counts', () async {
    store.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 28), totalCents: 123456),
    );
    store.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        frequency: 'monthly',
        dueDay: 28,
      ),
    );
    store.insertHoliday(DateTime(2026, 12, 25), 'Christmas Day');
    final debtId = store.insertDebt(
      'Loan',
      500000,
      70000,
      paymentStartDate: DateTime(2026, 10, 31),
    );
    store.insertRepayment(
      debtId,
      DateTime(2026, 10, 31),
      70000,
      status: 'recorded',
    );

    final backup = file('inspect.sqlite');
    await store.exportEncryptedCopy(backup.path);
    final preview = BackupService.inspectBackup(store, backup.path);

    expect(preview.schemaVersion, store.schemaVersion);
    expect(preview.recurring, 1);
    expect(preview.balances, 1);
    expect(preview.debts, 1);
    expect(preview.repayments, 1);
    expect(preview.holidays, 1);
    expect(preview.modified, isA<DateTime>());
  });

  test('backup inspection fails closed for missing and oversized files', () {
    expect(
      () => BackupService.inspectBackup(store, file('missing.sqlite').path),
      throwsA(isA<FormatException>()),
    );

    final oversized = file('oversized.sqlite');
    final handle = oversized.openSync(mode: FileMode.write);
    handle.truncateSync(BackupService.maxRestoreBytes + 1);
    handle.closeSync();
    expect(
      () => BackupService.inspectBackup(store, oversized.path),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'recovery export verifies, saves, timestamps, and removes staging copy',
    () async {
      final uri = await BackupService.exportRecoveryBackup(
        store,
        'correct horse battery staple',
        io: io,
      );

      expect(uri, isNotNull);
      expect(io.lastFileName, startsWith('money-calendar-recovery-'));
      expect(io.lastFileName, endsWith('.sqlite'));
      expect(io.lastBytes, isNotNull);
      expect(io.lastBytes, isNotEmpty);
      expect(store.lastBackupAt, isNotNull);
      expect(file('money-calendar-recovery.sqlite').existsSync(), isFalse);
    },
  );

  test('restore picker delegates without reading financial data', () async {
    io.restorePath = file('selected.sqlite').path;
    expect(await BackupService.chooseRestoreFile(io: io), io.restorePath);
    io.restorePath = null;
    expect(await BackupService.chooseRestoreFile(io: io), isNull);
  });

  test(
    'automatic safety backup is checksummed and keeps generational copies',
    () async {
      final safety = Directory(
        dir.path + Platform.pathSeparator + 'safety_backups',
      )..createSync(recursive: true);
      for (var i = 0; i < 2; i++) {
        final old = File(
          safety.path +
              Platform.pathSeparator +
              'money-calendar-auto-old-' +
              i.toString() +
              '.sqlite',
        )..writeAsStringSync('old');
        File(old.path + '.sha256').writeAsStringSync('old');
        old.setLastModifiedSync(DateTime(2000, 1, i + 1));
      }

      final created = await BackupService.createSafetyBackup(
        store,
        reason: 'auto',
        io: io,
      );

      expect(created.existsSync(), isTrue);
      expect(File(created.path + '.sha256').existsSync(), isTrue);
      expect(store.lastAutomaticBackupAt, isNotNull);
      final autoFiles = safety
          .listSync()
          .whereType<File>()
          .where(
            (entry) =>
                entry.path.endsWith('.sqlite') &&
                entry.uri.pathSegments.last.startsWith('money-calendar-auto-'),
          )
          .toList();
      expect(autoFiles, hasLength(3));
    },
  );

  test(
    'pre-destructive safety backups retain a bounded rollback window',
    () async {
      final safety = Directory(
        dir.path + Platform.pathSeparator + 'safety_backups',
      )..createSync(recursive: true);
      for (var i = 0; i < 11; i++) {
        final old = File(
          safety.path +
              Platform.pathSeparator +
              'money-calendar-before-old-' +
              i.toString().padLeft(2, '0') +
              '.sqlite',
        )..writeAsStringSync('old');
        old.setLastModifiedSync(DateTime(2000, 1, i + 1));
      }

      await BackupService.createSafetyBackup(
        store,
        reason: 'before-reset',
        io: io,
      );

      final beforeFiles = safety
          .listSync()
          .whereType<File>()
          .where(
            (entry) =>
                entry.path.endsWith('.sqlite') &&
                entry.uri.pathSegments.last.startsWith(
                  'money-calendar-before-',
                ),
          )
          .toList();
      expect(beforeFiles, hasLength(10));
    },
  );

  test('automatic backup obeys disabled and not-due states', () async {
    store.setAutomaticBackupDays(0);
    await BackupService.createAutomaticBackupIfDue(store, io: io);
    expect(store.lastAutomaticBackupAt, isNull);

    store.setAutomaticBackupDays(1);
    await BackupService.createAutomaticBackupIfDue(store, io: io);
    final first = store.lastAutomaticBackupAt;
    expect(first, isNotNull);
    await BackupService.createAutomaticBackupIfDue(store, io: io);
    expect(store.lastAutomaticBackupAt, first);
  });

  test(
    'diagnostic exports omit private records and CSV escapes values',
    () async {
      store.addAnchor(
        BalanceAnchor(
          date: DateTime(2026, 9, 28),
          totalCents: 12345,
          note: 'quoted "note"',
        ),
      );
      store.addRecurring(
        RecurringPayment(
          name: 'Rent, monthly',
          amountCents: -70000,
          frequency: 'monthly',
          dueDay: 1,
        ),
      );
      store.insertDebt(
        'Loan',
        500000,
        70000,
        paymentStartDate: DateTime(2026, 10, 31),
      );

      await BackupService.exportStartupDiagnosticReport(
        phase: 'synthetic-startup',
        failureType: 'SyntheticFailure',
        databasePath: store.path,
        io: io,
      );
      var report = utf8.decode(io.lastBytes!);
      expect(report, contains('Startup phase: synthetic-startup'));
      expect(report, contains('Failure type: SyntheticFailure'));
      expect(report, contains('deliberately excludes database contents'));

      await BackupService.exportDiagnosticReport(store, io: io);
      report = utf8.decode(io.lastBytes!);
      expect(report, contains('Database integrity: ok'));
      expect(report, contains('deliberately excludes financial amounts'));

      await BackupService.exportCsvReport(store, io: io);
      final csv = utf8.decode(io.lastBytes!);
      expect(csv, contains('section,date,name,amount,details'));
      expect(csv, contains('"balance"'));
      expect(csv, contains('"Rent, monthly"'));
      expect(csv, contains('"quoted ""note"""'));
      expect(csv, contains('"debt"'));
    },
  );
  test(
    'Safety Backup inventory verifies, restores, and deletes managed copies',
    () async {
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 111100),
      );
      final created = await BackupService.createSafetyBackup(
        store,
        reason: 'manual-safety',
        io: io,
      );
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 2), totalCents: 222200),
      );

      var entries = await BackupService.listSafetyBackups(store, io: io);
      final entry = entries.singleWhere((item) => item.path == created.path);
      expect(entry.verified, true);
      expect(entry.reason, 'manual-safety');
      expect(entry.checksum, hasLength(64));

      await BackupService.restoreSafetyBackup(store, entry, io: io);
      expect(store.anchors().length, 1);
      expect(store.anchors().single.totalCents, 111100);

      entries = await BackupService.listSafetyBackups(store, io: io);
      final restoredEntry = entries.singleWhere(
        (item) => item.path == created.path,
      );
      await BackupService.deleteSafetyBackup(restoredEntry, io: io);
      expect(File(created.path).existsSync(), false);
      expect(File('${created.path}.sha256').existsSync(), false);
    },
  );

  test(
    'automatic Safety Backup retention keeps bounded daily weekly monthly generations',
    () async {
      final safety = Directory(
        dir.path + Platform.pathSeparator + 'safety_backups',
      )..createSync(recursive: true);
      for (var i = 0; i < 40; i++) {
        final old = File(
          safety.path +
              Platform.pathSeparator +
              'money-calendar-auto-seed-' +
              i.toString().padLeft(2, '0') +
              '.sqlite',
        )..writeAsStringSync('seed');
        old.setLastModifiedSync(
          DateTime(2026, 9, 30).subtract(Duration(days: i)),
        );
      }

      await BackupService.createSafetyBackup(store, reason: 'auto', io: io);
      final autoFiles = safety
          .listSync()
          .whereType<File>()
          .where(
            (entry) =>
                entry.path.endsWith('.sqlite') &&
                entry.uri.pathSegments.last.startsWith('money-calendar-auto-'),
          )
          .toList();
      expect(autoFiles.length, lessThanOrEqualTo(17));
      expect(autoFiles.length, greaterThanOrEqualTo(7));
    },
  );
}

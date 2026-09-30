import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/backup_service.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/services/backup_io.dart';

class _TestBackupIo implements BackupIo {
  const _TestBackupIo(this.root);

  final Directory root;

  @override
  Future<Directory> temporaryDirectory() async {
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}tmp',
    );
    await directory.create(recursive: true);
    return directory;
  }

  @override
  Future<Directory> applicationSupportDirectory() async {
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}support',
    );
    await directory.create(recursive: true);
    return directory;
  }

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final file = File(
      '${root.path}${Platform.pathSeparator}$fileName',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.uri;
  }

  @override
  Future<String?> pickRestoreFile() async => null;
}

void main() {
  late Directory dir;
  late LocalDatabase store;
  late _TestBackupIo io;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('money_calendar_backup_test_');
    io = _TestBackupIo(dir);
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}live.sqlite',
    );
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test(
    'Safety Backup is checksum-verified and restores synthetic finance data',
    () async {
      store.addAnchor(
        BalanceAnchor(
          date: DateTime(2026, 9, 30),
          totalCents: 123456,
          note: 'Safety test',
        ),
      );
      store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 10, 1),
          name: 'Synthetic payment',
          amountCents: -2500,
        ),
      );

      final backup = await BackupService.createSafetyBackup(
        store,
        reason: 'manual-safety',
        io: io,
      );
      final entries = await BackupService.listSafetyBackups(store, io: io);

      expect(entries, hasLength(1));
      expect(entries.single.path, backup.path);
      expect(entries.single.verified, isTrue);
      expect(entries.single.checksum, hasLength(64));

      store.clearFinancialData();
      expect(store.anchors(), isEmpty);
      expect(store.oneOffs(), isEmpty);

      await BackupService.restoreSafetyBackup(
        store,
        entries.single,
        io: io,
      );

      expect(store.anchors(), hasLength(1));
      expect(store.anchors().single.totalCents, 123456);
      expect(store.oneOffs(), hasLength(1));
      expect(store.oneOffs().single.amountCents, -2500);
      expect(store.verifyIntegrity(), 'ok');
    },
  );

  test(
    'tampered Safety Backup is never marked verified or restorable',
    () async {
      store.addAnchor(
        BalanceAnchor(
          date: DateTime(2026, 9, 30),
          totalCents: 50000,
        ),
      );

      await BackupService.createSafetyBackup(
        store,
        reason: 'manual-safety',
        io: io,
      );
      final initial = await BackupService.listSafetyBackups(store, io: io);
      final backup = File(initial.single.path);
      final bytes = await backup.readAsBytes();
      bytes[bytes.length - 1] ^= 0x01;
      await backup.writeAsBytes(bytes, flush: true);

      final entries = await BackupService.listSafetyBackups(store, io: io);
      expect(entries.single.verified, isFalse);
      expect(
        () => BackupService.restoreSafetyBackup(
          store,
          entries.single,
          io: io,
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'Safety Backup restore can preserve current appearance and accessibility settings',
    () async {
      store.setThemeMode('light');
      store.setTextSize('large');
      store.setHighContrast(true);
      store.addAnchor(
        BalanceAnchor(
          date: DateTime(2026, 9, 30),
          totalCents: 70000,
        ),
      );

      final backup = await BackupService.createSafetyBackup(
        store,
        reason: 'manual-safety',
        io: io,
      );

      store.setThemeMode('dark');
      store.setTextSize('normal');
      store.setHighContrast(false);
      store.addAnchor(
        BalanceAnchor(
          date: DateTime(2026, 10, 1),
          totalCents: 90000,
        ),
      );

      final entry = (await BackupService.listSafetyBackups(store, io: io))
          .singleWhere((item) => item.path == backup.path);
      await BackupService.restoreSafetyBackup(
        store,
        entry,
        restorePreferences: false,
        io: io,
      );

      expect(store.themeMode, 'dark');
      expect(store.textSize, 'normal');
      expect(store.highContrast, false);
      expect(store.anchors().single.totalCents, 70000);
      expect(store.verifyIntegrity(), 'ok');
    },
  );
}

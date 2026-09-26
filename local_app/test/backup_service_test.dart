import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/backup_service.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir=Directory.systemTemp.createTempSync('money_calendar_backup_test_');
  });

  tearDown(() {
    if(dir.existsSync())dir.deleteSync(recursive:true);
  });

  test('Recovery Backup verification reopens, validates and checksums the file', () async {
    final store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}live.sqlite',
    );
    addTearDown(store.close);
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,26),totalCents:123400),
    );

    final backup=File(
      '${dir.path}${Platform.pathSeparator}recovery.sqlite',
    );
    await store.exportPortableCopy(
      backup.path,
      'correct horse battery staple',
    );

    final result=await BackupService.verifyBackupFile(
      store,
      backup,
      passphrase:'correct horse battery staple',
    );

    expect(result.schemaVersion,5);
    expect(result.sizeBytes,greaterThan(0));
    expect(result.checksumSha256,hasLength(64));
    expect(
      RegExp(r'^[0-9a-f]{64}$').hasMatch(result.checksumSha256),
      isTrue,
    );
  });

  test('Recovery Backup verification rejects the wrong passphrase', () async {
    final store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}live.sqlite',
    );
    addTearDown(store.close);
    final backup=File(
      '${dir.path}${Platform.pathSeparator}recovery.sqlite',
    );
    await store.exportPortableCopy(
      backup.path,
      'correct horse battery staple',
    );

    await expectLater(
      BackupService.verifyBackupFile(
        store,
        backup,
        passphrase:'incorrect passphrase',
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('Safety Backup verification uses the installation encryption key', () async {
    final key=List.filled(64,'7').join();
    final store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}live-encrypted.sqlite',
      encryptionHexKey:key,
    );
    addTearDown(store.close);
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,26),totalCents:99000),
    );

    final backup=File(
      '${dir.path}${Platform.pathSeparator}safety.sqlite',
    );
    await store.exportEncryptedCopy(backup.path);

    final result=await BackupService.verifyBackupFile(store,backup);
    expect(result.schemaVersion,5);
    expect(result.checksumSha256,hasLength(64));
  });

  test('backup verification rejects a corrupted file', () async {
    final store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}live.sqlite',
    );
    addTearDown(store.close);
    final bad=File(
      '${dir.path}${Platform.pathSeparator}bad.sqlite',
    );
    await bad.writeAsBytes(List<int>.generate(128,(i)=>i%251));

    await expectLater(
      BackupService.verifyBackupFile(store,bad),
      throwsA(anything),
    );
  });
}

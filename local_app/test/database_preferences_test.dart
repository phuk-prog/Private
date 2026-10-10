import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';

const _testEncryptionHexKey =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

void main() {
  late Directory dir;
  late LocalDatabase store;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('money_calendar_test_');
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}test.sqlite',
    );
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('fresh database has settings defaults', () {
    expect(store.currencyCode, 'GBP');
    expect(store.currencySymbol, '£');
    expect(store.dateFormat, 'DD/MM/YYYY');
    expect(store.region, 'england_wales');
    expect(store.layoutStyle, 0);
    expect(store.backupReminderDays, 30);
    expect(store.automaticBackupDays, 0);
    expect(store.onboardingComplete, false);
    expect(store.bankBalanceCorrectionThresholdCents, 1);
    expect(store.schemaVersion, currentDatabaseSchemaVersion);

    final tables = store.db
        .select("SELECT name FROM sqlite_master WHERE type='table'")
        .map((r) => r['name'].toString())
        .toSet();
    expect(
      tables,
      containsAll(<String>{
        'bank_pending_transactions',
        'bank_connection_states',
        'bank_sync_batches',
      }),
    );
  });

  test(
    'currency can be chosen before money exists but cannot relabel stored money',
    () {
      store.setCurrencyCode('EUR');
      expect(store.currencyCode, 'EUR');
      expect(store.currencySymbol, '€');

      store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 26),
          name: 'Existing amount',
          amountCents: -1000,
        ),
      );

      expect(() => store.setCurrencyCode('USD'), throwsA(isA<StateError>()));
      expect(store.currencyCode, 'EUR');
      expect(store.currencySymbol, '€');
    },
  );

  test('backup reminder and automatic safety backup are independent', () {
    store.setBackupReminderDays(60);
    expect(store.backupReminderDays, 60);
    store.setBackupReminderDays(0);
    expect(store.backupReminderDays, 0);

    expect(store.automaticBackupDays, 0);
    store.setAutomaticBackupDays(14);
    expect(store.automaticBackupDays, 14);
    store.setAutomaticBackupDays(0);
    expect(store.automaticBackupDays, 0);
  });

  test('appearance and accessibility preferences persist', () {
    expect(store.themeMode, 'dark');
    expect(store.brightnessLevel, 1);
    expect(store.textSize, 'normal');
    expect(store.layoutDensity, 'comfortable');
    expect(store.accentColor, 'teal');
    expect(store.highContrast, false);
    expect(store.reduceAnimation, false);
    expect(store.updateChannel, 'stable');

    store.setThemeMode('light');
    store.setBrightnessLevel(3);
    store.setTextSize('large');
    store.setLayoutDensity('compact');
    store.setAccentColor('blue');
    store.setHighContrast(true);
    store.setReduceAnimation(true);
    store.setUpdateChannel('test');

    expect(store.themeMode, 'light');
    expect(store.brightnessLevel, 3);
    expect(store.textSize, 'large');
    expect(store.layoutDensity, 'compact');
    expect(store.accentColor, 'blue');
    expect(store.highContrast, true);
    expect(store.reduceAnimation, true);
    expect(store.updateChannel, 'test');
  });

  test('screen privacy defaults on for new installs and can be disabled', () {
    expect(store.screenPrivacyEnabled, true);
    store.setScreenPrivacyEnabled(false);
    expect(store.screenPrivacyEnabled, false);
  });

  test('PIN verifier is not restored from another database', () async {
    store.setPinEnabled();
    final otherPath = '${dir.path}${Platform.pathSeparator}other.sqlite';
    final other = await LocalDatabase.openAtPath(otherPath);
    other.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 50000),
    );
    other.close();
    store.restoreFromBackup(otherPath);
    expect(store.pinEnabled, true);
    expect(store.anchors().single.totalCents, 50000);
  });

  test('finance-only restore preserves local non-secret preferences', () async {
    final sourcePath =
        '${dir.path}${Platform.pathSeparator}finance-only-source.sqlite';
    final source = await LocalDatabase.openAtPath(
      sourcePath,
      encryptionHexKey: _testEncryptionHexKey,
    );
    source.db.execute(
      "UPDATE settings SET theme_mode='dark',currency_code='EUR',currency_symbol='€' WHERE id=1",
    );
    source.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 345600),
    );
    final backup =
        '${dir.path}${Platform.pathSeparator}finance-only-backup.sqlite';
    await source.exportEncryptedCopy(backup);
    source.close();

    final targetPath =
        '${dir.path}${Platform.pathSeparator}finance-only-target.sqlite';
    final target = await LocalDatabase.openAtPath(
      targetPath,
      encryptionHexKey: _testEncryptionHexKey,
    );
    try {
      target.db.execute(
        "UPDATE settings SET theme_mode='light',currency_code='GBP',currency_symbol='£' WHERE id=1",
      );
      target.restoreFromBackup(backup, restorePreferences: false);

      final settings = target.db
          .select(
            'SELECT theme_mode,currency_code,currency_symbol FROM settings WHERE id=1',
          )
          .single;
      expect(settings['theme_mode'], 'light');
      expect(settings['currency_code'], 'GBP');
      expect(settings['currency_symbol'], '£');
      expect(target.anchors().single.totalCents, 345600);
    } finally {
      target.close();
    }
  });
}

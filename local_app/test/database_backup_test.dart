import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:sqlite3/sqlite3.dart';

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

  test(
    'new Recovery Backups require at least 15 passphrase characters',
    () async {
      final portable =
          '${dir.path}${Platform.pathSeparator}short-passphrase.sqlite';
      await expectLater(
        store.exportPortableCopy(portable, '12345678901234'),
        throwsA(isA<FormatException>()),
      );
      expect(File(portable).existsSync(), false);
    },
  );

  test('legacy markerless Recovery Backup remains readable', () async {
    store.close();
    final encryptedPath =
        '${dir.path}${Platform.pathSeparator}legacy-live.sqlite';
    final key = List.filled(64, '9').join();
    store = await LocalDatabase.openAtPath(
      encryptedPath,
      encryptionHexKey: key,
    );
    store.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 19), totalCents: 777700),
    );
    final legacy = '${dir.path}${Platform.pathSeparator}legacy-recovery.sqlite';
    const passphrase = 'correct horse battery staple';
    await store.exportPortableCopy(legacy, passphrase);

    final raw = sqlite3.open(legacy, mode: OpenMode.readWrite);
    raw.execute("PRAGMA cipher='chacha20'");
    raw.execute('PRAGMA legacy=0');
    raw.execute('PRAGMA kdf_iter=64007');
    raw.execute('PRAGMA plaintext_header_size=0');
    raw.execute("PRAGMA key='$passphrase'");
    raw.execute('DROP TABLE recovery_backup_metadata');
    final metadata = raw.select(
      "SELECT name FROM sqlite_master "
      "WHERE type='table' AND name='recovery_backup_metadata'",
    );
    expect(metadata, isEmpty);
    raw.close();

    final preview = store.inspectBackupCounts(legacy, passphrase: passphrase);
    expect(preview['balances'], 1);

    store.clearFinancialData();
    store.restoreFromBackup(legacy, passphrase: passphrase);
    expect(store.anchors().single.totalCents, 777700);
  });

  test(
    'encrypted database and passphrase transfer hide SQLite headers and remain recoverable',
    () async {
      store.close();
      final encryptedPath =
          '${dir.path}${Platform.pathSeparator}encrypted.sqlite';
      final key = List.filled(64, '1').join();
      store = await LocalDatabase.openAtPath(
        encryptedPath,
        encryptionHexKey: key,
      );
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 21), totalCents: 123400),
      );
      store.close();

      final header = File(encryptedPath).readAsBytesSync().take(16).toList();
      final plainHeader = 'SQLite format 3'.codeUnits;
      expect(header.take(plainHeader.length).toList(), isNot(plainHeader));

      store = await LocalDatabase.openAtPath(
        encryptedPath,
        encryptionHexKey: key,
      );
      final portable = '${dir.path}${Platform.pathSeparator}portable.sqlite';
      await store.exportPortableCopy(portable, 'correct horse battery staple');
      final portableHeader = File(portable).readAsBytesSync().take(16).toList();
      expect(
        portableHeader.take(plainHeader.length).toList(),
        isNot(plainHeader),
      );

      final profileDb = sqlite3.open(portable, mode: OpenMode.readOnly);
      profileDb.execute("PRAGMA cipher='chacha20'");
      profileDb.execute('PRAGMA legacy=0');
      profileDb.execute('PRAGMA kdf_iter=64007');
      profileDb.execute('PRAGMA plaintext_header_size=0');
      profileDb.execute("PRAGMA key='correct horse battery staple'");
      final profile = profileDb
          .select(
            'SELECT profile_version,cipher,kdf_iter,legacy_mode,'
            'plaintext_header_size,manifest_version,app_version,build_code,'
            'package_id,schema_version,excludes_pin_verifier,'
            'excludes_live_banking '
            'FROM recovery_backup_metadata WHERE id=1',
          )
          .single;
      expect(profile['profile_version'], 1);
      expect(profile['cipher'], 'chacha20');
      expect(profile['kdf_iter'], 64007);
      expect(profile['legacy_mode'], 0);
      expect(profile['plaintext_header_size'], 0);
      expect(profile['manifest_version'], 1);
      expect(profile['app_version'], appDisplayVersion);
      expect(profile['build_code'], appBuildCode);
      expect(profile['package_id'], androidPackageId);
      expect(profile['schema_version'], currentDatabaseSchemaVersion);
      expect(profile['excludes_pin_verifier'], 1);
      expect(profile['excludes_live_banking'], 1);
      profileDb.close();

      final restoredPath =
          '${dir.path}${Platform.pathSeparator}restored.sqlite';
      final restored = await LocalDatabase.openAtPath(restoredPath);
      expect(
        () => restored.inspectBackupCounts(
          portable,
          passphrase: 'wrong passphrase',
        ),
        throwsA(isA<FormatException>()),
      );
      restored.restoreFromBackup(
        portable,
        passphrase: 'correct horse battery staple',
      );
      expect(restored.anchors().single.totalCents, 123400);
      expect(restored.pinEnabled, false);
      restored.close();
    },
  );

  test('portable backup strips live banking operational state', () async {
    store.close();
    final encryptedPath =
        '${dir.path}${Platform.pathSeparator}banking-live.sqlite';
    final key = List.filled(64, '5').join();
    store = await LocalDatabase.openAtPath(
      encryptedPath,
      encryptionHexKey: key,
    );
    final accountId = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'moneyhub',
        providerAccountRef: 'acct-1',
        connectionRef: 'conn-1',
      ),
    );
    store.upsertBankConnectionState(
      BankConnectionState(
        connectionRef: 'conn-1',
        providerKey: 'moneyhub',
        status: 'active',
        consentExpiresAt: DateTime.utc(2026, 12, 1),
      ),
    );
    final batchId = store.createBankSyncBatch(
      BankSyncBatch(
        providerKey: 'moneyhub',
        connectionRef: 'conn-1',
        startedAt: DateTime.utc(2026, 9, 25, 8),
      ),
    );
    store.upsertBankPendingTransaction(
      BankPendingTransaction(
        accountId: accountId,
        externalReference: 'pending-1',
        date: DateTime(2026, 9, 25),
        name: 'Pending card',
        amountCents: -1234,
        direction: 'out',
        observedAt: DateTime.utc(2026, 9, 25, 8),
        syncBatchId: batchId,
      ),
    );
    store.addOneOff(
      OneOffTransaction(
        date: DateTime(2026, 9, 20),
        name: 'Booked history',
        amountCents: -2500,
        sourceType: 'bank',
        accountId: accountId,
        externalReference: 'booked-1',
        syncBatchId: batchId,
      ),
    );

    final portable =
        '${dir.path}${Platform.pathSeparator}banking-portable.sqlite';
    await store.exportPortableCopy(portable, 'correct horse battery staple');
    final preview = store.inspectBackupCounts(
      portable,
      passphrase: 'correct horse battery staple',
    );
    expect(preview['banking_accounts'], 1);

    final copy = sqlite3.open(portable, mode: OpenMode.readOnly);
    copy.execute("PRAGMA cipher='chacha20'");
    copy.execute('PRAGMA legacy=0');
    copy.execute('PRAGMA kdf_iter=64007');
    copy.execute('PRAGMA plaintext_header_size=0');
    copy.execute("PRAGMA key='correct horse battery staple'");
    expect(
      (copy
              .select('SELECT COUNT(*) AS n FROM bank_connection_states')
              .single['n']
          as int),
      0,
    );
    expect(
      (copy.select('SELECT COUNT(*) AS n FROM bank_sync_batches').single['n']
          as int),
      0,
    );
    expect(
      (copy
              .select('SELECT COUNT(*) AS n FROM bank_pending_transactions')
              .single['n']
          as int),
      0,
    );
    final account = copy.select(
      'SELECT source_type,provider_key,provider_account_ref,connection_ref '
      'FROM balance_accounts WHERE id=?',
      [accountId],
    ).single;
    expect(account['source_type'], 'manual');
    expect(account['provider_key'], 'moneyhub');
    expect(account['provider_account_ref'], 'acct-1');
    expect(account['connection_ref'], isNull);
    expect(
      (copy
              .select(
                "SELECT COUNT(*) AS n FROM one_off_transactions WHERE external_reference='booked-1'",
              )
              .single['n']
          as int),
      1,
    );
    copy.close();
  });

  test(
    'restore clears stale banking state and keeps bank history disconnected',
    () async {
      final sourcePath =
          '${dir.path}${Platform.pathSeparator}restore-bank-source.sqlite';
      final sourceKey = List.filled(64, '6').join();
      final source = await LocalDatabase.openAtPath(
        sourcePath,
        encryptionHexKey: sourceKey,
      );
      final accountId = source.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'moneyhub',
          providerAccountRef: 'acct-restore',
          connectionRef: 'conn-source',
        ),
      );
      source.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 20),
          name: 'Imported history',
          amountCents: -990,
          sourceType: 'bank',
          accountId: accountId,
          externalReference: 'history-1',
        ),
      );
      source.recordBalanceReconciliation(
        BalanceReconciliationRecord(
          date: DateTime(2026, 9, 20),
          accountId: accountId,
          accountKind: 'cash',
          calculatedCents: 100000,
          reportedCents: 99010,
          correctionCents: -990,
          balanceType: 'interim_booked',
          providerKey: 'moneyhub',
        ),
      );
      final portable =
          '${dir.path}${Platform.pathSeparator}restore-bank-portable.sqlite';
      await source.exportPortableCopy(portable, 'correct horse battery staple');
      source.close();

      store.upsertBankConnectionState(
        const BankConnectionState(
          connectionRef: 'stale-live',
          providerKey: 'moneyhub',
          status: 'active',
        ),
      );
      final staleAccount = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Stale',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'moneyhub',
          providerAccountRef: 'stale',
          connectionRef: 'stale-live',
        ),
      );
      store.upsertBankPendingTransaction(
        BankPendingTransaction(
          accountId: staleAccount,
          externalReference: 'stale-pending',
          date: DateTime(2026, 9, 25),
          name: 'Stale pending',
          amountCents: -100,
          direction: 'out',
          observedAt: DateTime.utc(2026, 9, 25, 8),
        ),
      );
      store.createBankSyncBatch(
        BankSyncBatch(
          providerKey: 'moneyhub',
          connectionRef: 'stale-live',
          startedAt: DateTime.utc(2026, 9, 25, 8),
        ),
      );

      store.restoreFromBackup(
        portable,
        passphrase: 'correct horse battery staple',
      );

      expect(store.bankConnectionStates(), isEmpty);
      expect(store.bankPendingTransactions(), isEmpty);
      expect(
        store.db
            .select('SELECT COUNT(*) AS n FROM bank_sync_batches')
            .single['n'],
        0,
      );
      final restoredAccount = store.balanceAccounts(activeOnly: false).single;
      expect(restoredAccount.sourceType, 'manual');
      expect(restoredAccount.isConnected, false);
      expect(restoredAccount.connectionRef, isNull);
      expect(restoredAccount.providerKey, 'moneyhub');
      expect(restoredAccount.providerAccountRef, 'acct-restore');
      expect(store.oneOffs().single.externalReference, 'history-1');
      expect(store.oneOffs().single.sourceType, 'bank');
      expect(store.balanceReconciliations(), hasLength(1));
    },
  );

  test(
    'encrypted internal backup restores with the device database key',
    () async {
      store.close();
      final encryptedPath =
          '${dir.path}${Platform.pathSeparator}encrypted-live.sqlite';
      final key = List.filled(64, '3').join();
      store = await LocalDatabase.openAtPath(
        encryptedPath,
        encryptionHexKey: key,
      );
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 21), totalCents: 456700),
      );

      final backup =
          '${dir.path}${Platform.pathSeparator}internal-backup.sqlite';
      await store.exportEncryptedCopy(backup);
      final header = File(backup).readAsBytesSync().take(16).toList();
      expect(
        header.take('SQLite format 3'.length).toList(),
        isNot('SQLite format 3'.codeUnits),
      );

      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 22), totalCents: 999900),
      );
      store.restoreFromBackup(backup);
      expect(store.anchors().length, 1);
      expect(store.anchors().single.totalCents, 456700);
    },
  );

  test('encrypted backup can be inspected before restore', () async {
    store.close();
    final encryptedPath =
        '${dir.path}${Platform.pathSeparator}inspect-live.sqlite';
    final key = List.filled(64, '4').join();
    store = await LocalDatabase.openAtPath(
      encryptedPath,
      encryptionHexKey: key,
    );
    store.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 21), totalCents: 321000),
    );

    final backup = '${dir.path}${Platform.pathSeparator}inspect-backup.sqlite';
    await store.exportEncryptedCopy(backup);
    final counts = store.inspectBackupCounts(backup);
    expect(counts['balances'], 1);
    expect(counts['recurring'], 0);
  });

  test(
    'schema 2 backup restores into schema 3 without authenticated banking state',
    () async {
      final sourcePath =
          '${dir.path}${Platform.pathSeparator}schema2-restore.sqlite';
      final source = await LocalDatabase.openAtPath(sourcePath);
      final accountId = source.insertBalanceAccount(
        const FinanceAccount(
          name: 'Legacy connected',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'moneyhub',
          providerAccountRef: 'legacy-acct',
          connectionRef: 'legacy-conn',
        ),
      );
      source.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 1),
          name: 'Legacy booked history',
          amountCents: -321,
          sourceType: 'bank',
          accountId: accountId,
          externalReference: 'legacy-booked-1',
        ),
      );
      source.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 123400),
      );
      source.close();

      final raw = sqlite3.open(sourcePath);
      void dropColumnIfExists(String table, String column) {
        final columns = raw
            .select('PRAGMA table_info($table)')
            .map((r) => r['name'].toString())
            .toSet();
        if (columns.contains(column)) {
          // These fixtures deliberately reconstruct an older schema from a
          // current database. Current sync triggers capture the full row payload,
          // so they must be removed before dropping columns they reference.
          raw.execute('DROP TRIGGER IF EXISTS sync_${table}_insert');
          raw.execute('DROP TRIGGER IF EXISTS sync_${table}_update');
          raw.execute('DROP TRIGGER IF EXISTS sync_${table}_delete');
          raw.execute('ALTER TABLE $table DROP COLUMN $column');
        }
      }

      raw.execute('DROP INDEX IF EXISTS idx_bank_pending_account');
      raw.execute('DROP INDEX IF EXISTS idx_bank_sync_connection');
      raw.execute('DROP TABLE IF EXISTS bank_pending_transactions');
      raw.execute('DROP TABLE IF EXISTS bank_connection_states');
      raw.execute('DROP TABLE IF EXISTS bank_sync_batches');
      for (final item in const <(String, String)>[
        ('one_off_transactions', 'provider_status'),
        ('one_off_transactions', 'observed_at'),
        ('one_off_transactions', 'provider_booked_at'),
        ('one_off_transactions', 'sync_batch_id'),
        ('balance_anchors', 'effective_at'),
        ('balance_anchors', 'source_sync_batch_id'),
        ('balance_account_entries', 'source_type'),
        ('balance_account_entries', 'source_sync_batch_id'),
        ('balance_reconciliations', 'effective_at'),
        ('balance_reconciliations', 'observed_at'),
        ('balance_reconciliations', 'sync_batch_id'),
        ('balance_reconciliations', 'balance_type'),
        ('balance_reconciliations', 'provider_key'),
      ]) {
        dropColumnIfExists(item.$1, item.$2);
      }
      raw.execute('PRAGMA user_version = 2');
      raw.dispose();

      store.restoreFromBackup(sourcePath);

      expect(store.schemaVersion, currentDatabaseSchemaVersion);
      expect(store.anchors().single.totalCents, 123400);
      expect(store.bankConnectionStates(), isEmpty);
      expect(store.bankPendingTransactions(), isEmpty);
      expect(
        store.db
            .select('SELECT COUNT(*) AS n FROM bank_sync_batches')
            .single['n'],
        0,
      );
      final restored = store.balanceAccounts(activeOnly: false).single;
      expect(restored.sourceType, 'manual');
      expect(restored.connectionRef, isNull);
      expect(restored.providerKey, 'moneyhub');
      expect(restored.providerAccountRef, 'legacy-acct');
      expect(store.oneOffs().single.externalReference, 'legacy-booked-1');
      expect(store.oneOffs().single.sourceType, 'bank');
    },
  );

  test('created backup passes strict verification', () async {
    final backupPath =
        '${dir.path}${Platform.pathSeparator}verified-backup.sqlite';
    final backup = await LocalDatabase.openAtPath(backupPath);
    backup.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 123400),
    );
    backup.close();

    expect(() => store.verifyCreatedBackup(backupPath), returnsNormally);
  });

  test(
    'created backup verification rejects missing required settings row',
    () async {
      final backupPath =
          '${dir.path}${Platform.pathSeparator}invalid-backup.sqlite';
      final backup = await LocalDatabase.openAtPath(backupPath);
      backup.close();

      final raw = sqlite3.open(backupPath);
      raw.execute('DELETE FROM settings');
      raw.dispose();

      expect(
        () => store.verifyCreatedBackup(backupPath),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'created backup verification rejects incomplete current schema',
    () async {
      final backupPath =
          '${dir.path}${Platform.pathSeparator}incomplete-backup.sqlite';
      final backup = await LocalDatabase.openAtPath(backupPath);
      backup.close();

      final raw = sqlite3.open(backupPath);
      raw.execute('DROP TABLE sync_write_context');
      raw.dispose();

      expect(
        () => store.verifyCreatedBackup(backupPath),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'created backup verification rejects unreadable financial values',
    () async {
      final backupPath =
          '${dir.path}${Platform.pathSeparator}invalid-money-backup.sqlite';
      final backup = await LocalDatabase.openAtPath(backupPath);
      backup.db.execute(
        'INSERT INTO balance_anchors(anchor_date,total_cents) VALUES(?,?)',
        ['2026-09-27', 'invalid money'],
      );
      backup.close();

      expect(
        () => store.verifyCreatedBackup(backupPath),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'created backup verification rejects invalid financial semantics',
    () async {
      final backupPath =
          '${dir.path}${Platform.pathSeparator}invalid-domain-backup.sqlite';
      final backup = await LocalDatabase.openAtPath(backupPath);
      backup.addRecurring(
        RecurringPayment(
          name: 'Bad rule',
          amountCents: -1000,
          frequency: 'monthly',
          dueDay: 1,
          startDate: DateTime(2026, 1, 1),
        ),
      );
      backup.db.execute(
        "UPDATE recurring_payments SET working_day_rule='sideways'",
      );
      backup.close();

      expect(
        () => store.verifyCreatedBackup(backupPath),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('migration rollback snapshot is a verified SQLite snapshot', () async {
    final path = store.path;
    store.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 10), totalCents: 456700),
    );
    store.close();

    final raw = sqlite3.open(path);
    raw.execute('PRAGMA user_version = 4');
    raw.close();

    store = await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion, currentDatabaseSchemaVersion);

    final rollback = File(
      '${File(path).parent.path}${Platform.pathSeparator}'
      'money_calendar.pre_migration.sqlite',
    );
    expect(rollback.existsSync(), true);

    final snapshot = sqlite3.open(rollback.path, mode: OpenMode.readOnly);
    expect(snapshot.select('PRAGMA user_version').single['user_version'], 4);
    expect(
      snapshot.select('PRAGMA integrity_check').single.values.single,
      'ok',
    );
    expect(
      snapshot.select(
        'SELECT total_cents FROM balance_anchors WHERE anchor_date=?',
        ['2026-09-10'],
      ).single['total_cents'],
      456700,
    );
    snapshot.close();
  });

  for (final invalidMoney in [false, true]) {
    test(
      'restore rejects invalid financial data and preserves live data (money=$invalidMoney)',
      () async {
        store.addAnchor(
          BalanceAnchor(date: DateTime(2026, 9, 20), totalCents: 111100),
        );
        final before = store.financialSnapshot;
        final sourcePath =
            '${dir.path}${Platform.pathSeparator}orphan-restore.sqlite';
        final source = await LocalDatabase.openAtPath(sourcePath);
        if (invalidMoney) {
          source.db.execute(
            'INSERT INTO balance_anchors(anchor_date,total_cents) VALUES(?,?)',
            ['2026-09-27', 'invalid money'],
          );
        } else {
          source.db.execute(
            'INSERT INTO balance_account_entries('
            'account_id,anchor_date,account_type,account_name,amount_cents) '
            'VALUES(999999,?,?,?,?)',
            ['2026-09-27', 'current', 'Synthetic account', 100],
          );
        }
        source.close();
        final triggersBefore = store.db
            .select(
              "SELECT name,sql FROM sqlite_master WHERE type='trigger' ORDER BY name",
            )
            .map((row) => Map<String, Object?>.from(row))
            .toList();

        expect(
          () => store.restoreFromBackup(sourcePath),
          throwsA(isA<FormatException>()),
        );
        expect(store.anchors().single.totalCents, 111100);
        expect(store.verifyIntegrity(), 'ok');
        expect(identical(store.financialSnapshot, before), true);
        expect(
          store.db
              .select(
                "SELECT name,sql FROM sqlite_master WHERE type='trigger' ORDER BY name",
              )
              .map((row) => Map<String, Object?>.from(row))
              .toList(),
          triggersBefore,
        );
        store.addAnchor(
          BalanceAnchor(date: DateTime(2026, 9, 21), totalCents: 222200),
        );
        expect(
          store.db
              .select(
                "SELECT * FROM sync_change_journal WHERE entity_type='balance_anchor'",
              )
              .length,
          2,
        );
      },
    );
  }

  test(
    'current-schema restore rejects invalid financial semantics before replacement',
    () async {
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 20), totalCents: 111100),
      );
      final sourcePath =
          '${dir.path}${Platform.pathSeparator}invalid-domain-restore.sqlite';
      final source = await LocalDatabase.openAtPath(sourcePath);
      final debtId = source.insertDebt(
        'Invalid loan',
        100000,
        10000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      source.db.execute('UPDATE debts SET default_payment_cents=0 WHERE id=?', [
        debtId,
      ]);
      source.close();

      expect(
        () => store.restoreFromBackup(sourcePath),
        throwsA(isA<FormatException>()),
      );
      expect(store.anchors().single.totalCents, 111100);
      expect(store.verifyIntegrity(), 'ok');
    },
  );

  test(
    'current-schema restore rejects a structurally incomplete backup before replacement',
    () async {
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 20), totalCents: 111100),
      );

      final sourcePath =
          '${dir.path}${Platform.pathSeparator}malformed-current.sqlite';
      final source = await LocalDatabase.openAtPath(sourcePath);
      source.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 21), totalCents: 999900),
      );
      source.close();

      final raw = sqlite3.open(sourcePath);
      raw.execute('DROP TRIGGER IF EXISTS sync_one_off_transactions_insert');
      raw.execute('DROP TRIGGER IF EXISTS sync_one_off_transactions_update');
      raw.execute('DROP TRIGGER IF EXISTS sync_one_off_transactions_delete');
      raw.execute(
        'ALTER TABLE one_off_transactions DROP COLUMN provider_status',
      );
      expect(
        raw.select('PRAGMA user_version').single['user_version'],
        currentDatabaseSchemaVersion,
      );
      raw.close();

      expect(
        () => store.restoreFromBackup(sourcePath),
        throwsA(isA<FormatException>()),
      );
      expect(store.anchors().map((a) => a.totalCents), contains(111100));
      expect(store.anchors().map((a) => a.totalCents), isNot(contains(999900)));
    },
  );

  test(
    'pre-database recovery stages, verifies, and preserves failed live database',
    () async {
      store.close();

      final livePath = '${dir.path}${Platform.pathSeparator}failed-live.sqlite';
      final liveKey = List.filled(64, '7').join();
      var live = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      live.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 111100),
      );
      live.close();

      final sourcePath =
          '${dir.path}${Platform.pathSeparator}recovery-source.sqlite';
      final sourceKey = List.filled(64, '8').join();
      final source = await LocalDatabase.openAtPath(
        sourcePath,
        encryptionHexKey: sourceKey,
      );
      source.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 2), totalCents: 222200),
      );
      final recovery =
          '${dir.path}${Platform.pathSeparator}recovery-portable.sqlite';
      await source.exportPortableCopy(recovery, 'correct horse battery staple');
      source.close();

      final staged = await LocalDatabase.stagePortableRecovery(
        livePath: livePath,
        backupPath: recovery,
        passphrase: 'correct horse battery staple',
        encryptionHexKey: liveKey,
      );

      live = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      expect(live.anchors().single.totalCents, 111100);
      live.close();

      final preserved = await LocalDatabase.commitStagedRecovery(
        staged,
        now: DateTime.utc(2026, 9, 26, 12),
      );
      expect(preserved, isNotNull);
      expect(File(preserved!).existsSync(), true);

      final restored = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      expect(restored.anchors().single.totalCents, 222200);
      restored.close();

      final old = await LocalDatabase.openAtPath(
        preserved,
        encryptionHexKey: liveKey,
      );
      expect(old.anchors().single.totalCents, 111100);
      old.close();

      store = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}test.sqlite',
      );
    },
  );

  test(
    'verified Recovery Backup preview staging can be discarded without touching live data',
    () async {
      store.close();

      final livePath =
          '${dir.path}${Platform.pathSeparator}preview-live.sqlite';
      final liveKey = List.filled(64, 'b').join();
      var live = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      live.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 555500),
      );
      live.close();

      final sourcePath =
          '${dir.path}${Platform.pathSeparator}preview-source.sqlite';
      final sourceKey = List.filled(64, 'c').join();
      final source = await LocalDatabase.openAtPath(
        sourcePath,
        encryptionHexKey: sourceKey,
      );
      source.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 2), totalCents: 666600),
      );
      source.addRecurring(
        RecurringPayment(
          name: 'Preview rent',
          amountCents: -90000,
          frequency: 'monthly',
          dueDay: 1,
          startDate: DateTime(2026, 1, 1),
        ),
      );
      final debtId = source.insertDebt(
        'Preview loan',
        500000,
        50000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      source.insertRepayment(debtId, DateTime(2026, 10, 1), 50000);
      source.insertBalanceAccount(
        const FinanceAccount(
          name: 'Preview bank account',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'preview-provider',
          providerAccountRef: 'preview-account',
          connectionRef: 'preview-connection',
        ),
      );
      final recovery =
          '${dir.path}${Platform.pathSeparator}preview-recovery.sqlite';
      await source.exportPortableCopy(recovery, 'correct horse battery staple');
      source.close();

      final staged = await LocalDatabase.stagePortableRecovery(
        livePath: livePath,
        backupPath: recovery,
        passphrase: 'correct horse battery staple',
        encryptionHexKey: liveKey,
      );
      expect(File(staged.stagingPath).existsSync(), true);

      final preview = await LocalDatabase.openAtPath(
        staged.stagingPath,
        encryptionHexKey: liveKey,
      );
      expect(preview.anchors().single.totalCents, 666600);
      expect(preview.recurringPayments(), hasLength(1));
      expect(preview.debts(), hasLength(1));
      expect(preview.debts().single.repayments, hasLength(1));
      final previewAccounts = preview.balanceAccounts(activeOnly: false);
      expect(previewAccounts, hasLength(1));
      expect(previewAccounts.single.sourceType, 'manual');
      expect(previewAccounts.single.connectionRef, isNull);
      expect(previewAccounts.single.providerKey, 'preview-provider');
      expect(previewAccounts.single.providerAccountRef, 'preview-account');
      preview.close();

      live = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      expect(live.anchors().single.totalCents, 555500);
      live.close();

      await LocalDatabase.discardStagedRecovery(staged);
      expect(File(staged.stagingPath).existsSync(), false);

      live = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      expect(live.anchors().single.totalCents, 555500);
      live.close();

      store = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}test.sqlite',
      );
    },
  );

  test(
    'failed pre-database recovery staging leaves live database untouched',
    () async {
      store.close();

      final livePath =
          '${dir.path}${Platform.pathSeparator}failed-live-2.sqlite';
      final liveKey = List.filled(64, '9').join();
      var live = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      live.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 333300),
      );
      live.close();

      final sourcePath =
          '${dir.path}${Platform.pathSeparator}recovery-source-2.sqlite';
      final sourceKey = List.filled(64, 'a').join();
      final source = await LocalDatabase.openAtPath(
        sourcePath,
        encryptionHexKey: sourceKey,
      );
      source.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 2), totalCents: 444400),
      );
      final recovery =
          '${dir.path}${Platform.pathSeparator}recovery-portable-2.sqlite';
      await source.exportPortableCopy(recovery, 'correct horse battery staple');
      source.close();

      await expectLater(
        LocalDatabase.stagePortableRecovery(
          livePath: livePath,
          backupPath: recovery,
          passphrase: 'wrong passphrase',
          encryptionHexKey: liveKey,
        ),
        throwsA(isA<FormatException>()),
      );

      live = await LocalDatabase.openAtPath(
        livePath,
        encryptionHexKey: liveKey,
      );
      expect(live.anchors().single.totalCents, 333300);
      live.close();

      store = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}test.sqlite',
      );
    },
  );
}

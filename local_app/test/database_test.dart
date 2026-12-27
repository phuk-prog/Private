import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/services/local_sync_protocol.dart';
import 'package:sqlite3/sqlite3.dart';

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

  for (final existingAnchor in [false, true]) {
    test(
      'linked debt correction rolls back all writes (existing=$existingAnchor)',
      () {
        final debtId = store.insertDebt(
          'Card',
          50000,
          5000,
          paymentStartDate: DateTime(2026, 10, 1),
        );
        final accountId = store.insertBalanceAccount(
          FinanceAccount(
            name: 'Card',
            accountType: 'credit_card',
            accountKind: 'liability',
            linkedDebtId: debtId,
          ),
        );
        final date = DateTime(2026, 9, 26);
        store.saveBalanceCheck(date, [
          BalanceAccountEntry(
            accountId: accountId,
            date: date,
            accountType: 'credit_card',
            accountName: 'Card',
            accountKind: 'liability',
            amountCents: -40000,
          ),
        ]);
        if (!existingAnchor) store.deleteDebtBalanceAnchor(debtId, date);
        const tables = [
          'debt_balance_anchors',
          'balance_account_entries',
          'sync_metadata',
          'sync_entity_versions',
          'sync_change_journal',
          'sync_write_context',
        ];
        Map<String, String> snapshot() => {
          for (final table in tables)
            table: jsonEncode(
              store.db
                  .select('SELECT * FROM $table ORDER BY rowid')
                  .map((row) => Map<String, Object?>.from(row))
                  .toList(),
            ),
        };
        final before = snapshot();
        store.db.execute('''CREATE TEMP TRIGGER fail_linked_correction
        BEFORE UPDATE ON balance_account_entries
        BEGIN SELECT RAISE(ABORT,'injected linked write failure'); END''');

        expect(
          () => store.upsertDebtBalanceAnchor(
            debtId,
            date,
            30000,
            note: 'Correction',
          ),
          throwsA(isA<SqliteException>()),
        );
        expect(snapshot(), before);

        store.db.execute('DROP TRIGGER fail_linked_correction');
        final lastChange = store.db
            .select('SELECT COALESCE(MAX(id),0) AS id FROM sync_change_journal')
            .single['id'];
        final identityBefore = store.db
            .select(
              "SELECT local_key,uid FROM sync_metadata "
              "WHERE entity_type='debt_balance_anchor' AND deleted=0",
            )
            .map((row) => Map<String, Object?>.from(row))
            .toList();
        store.upsertDebtBalanceAnchor(debtId, date, 30000, note: 'Correction');
        expect(
          store.db
              .select('SELECT balance_cents FROM debt_balance_anchors')
              .single['balance_cents'],
          30000,
        );
        expect(
          store.db
              .select('SELECT amount_cents FROM balance_account_entries')
              .single['amount_cents'],
          -30000,
        );
        expect(store.db.select('SELECT * FROM sync_write_context'), isEmpty);
        final changes = store.db.select(
          'SELECT group_uid,entity_type FROM sync_change_journal WHERE id>?',
          [lastChange],
        );
        expect(changes.map((row) => row['entity_type']).toSet(), {
          'debt_balance_anchor',
          'balance_entry',
        });
        expect(changes.map((row) => row['group_uid']).toSet().length, 1);
        if (existingAnchor) {
          expect(
            store.db
                .select(
                  "SELECT local_key,uid FROM sync_metadata "
                  "WHERE entity_type='debt_balance_anchor' AND deleted=0",
                )
                .map((row) => Map<String, Object?>.from(row))
                .toList(),
            identityBefore,
          );
        }
      },
    );
  }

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

  test('database runtime profile is explicit and conservative', () {
    expect(store.db.select('PRAGMA foreign_keys').single.values.single, 1);
    expect(
      store.db.select('PRAGMA busy_timeout').single.values.single,
      LocalDatabase.databaseBusyTimeoutMilliseconds,
    );
    expect(
      store.db
          .select('PRAGMA journal_mode')
          .single
          .values
          .single
          .toString()
          .toLowerCase(),
      LocalDatabase.databaseJournalMode,
    );
    expect(
      store.db.select('PRAGMA synchronous').single.values.single,
      LocalDatabase.databaseSynchronousLevel,
    );
  });

  test('database integrity check reports ok for a healthy database', () {
    expect(store.verifyIntegrity(), 'ok');
  });

  test('live health check rejects impossible recurring schedule semantics', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Invalid schedule',
        amountCents: -1000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final id = store.recurringPayments().single.id!;
    store.db.execute('UPDATE recurring_payments SET due_day=0 WHERE id=?', [
      id,
    ]);

    expect(store.verifyIntegrity(), contains('Financial domain'));
    expect(store.verifyIntegrity(), contains('invalid monthly due day'));
  });

  test('live health check rejects an orphaned balance account entry', () {
    store.db.execute(
      'INSERT INTO balance_account_entries('
      'account_id,anchor_date,account_type,account_name,amount_cents) '
      'VALUES(999999,?,?,?,?)',
      ['2026-09-27', 'current', 'Synthetic account', 100],
    );
    expect(store.db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(store.verifyIntegrity(), contains('orphaned balance entry'));
  });

  test(
    'live health check accepts legacy balance entries without account IDs',
    () {
      store.db.execute(
        'INSERT INTO balance_account_entries('
        'account_id,anchor_date,account_type,account_name,amount_cents) '
        'VALUES(NULL,?,?,?,?)',
        ['2026-09-27', 'current', 'Synthetic legacy account', 100],
      );
      expect(store.verifyIntegrity(), 'ok');
    },
  );

  test('reset financial data clears all banking operational state', () {
    final accountId = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'moneyhub',
        providerAccountRef: 'acct-reset',
        connectionRef: 'conn-reset',
      ),
    );
    store.upsertBankConnectionState(
      const BankConnectionState(
        connectionRef: 'conn-reset',
        providerKey: 'moneyhub',
        status: 'active',
      ),
    );
    final batchId = store.createBankSyncBatch(
      BankSyncBatch(
        providerKey: 'moneyhub',
        connectionRef: 'conn-reset',
        startedAt: DateTime.utc(2026, 9, 25, 8),
      ),
    );
    store.upsertBankPendingTransaction(
      BankPendingTransaction(
        accountId: accountId,
        externalReference: 'pending-reset',
        date: DateTime(2026, 9, 25),
        name: 'Pending reset',
        amountCents: -100,
        direction: 'out',
        observedAt: DateTime.utc(2026, 9, 25, 8),
        syncBatchId: batchId,
      ),
    );

    store.clearFinancialData();

    expect(store.balanceAccounts(activeOnly: false), isEmpty);
    expect(store.bankConnectionStates(), isEmpty);
    expect(store.bankPendingTransactions(), isEmpty);
    expect(
      store.db
          .select('SELECT COUNT(*) AS n FROM bank_sync_batches')
          .single['n'],
      0,
    );
  });

  test('screen privacy defaults on for new installs and can be disabled', () {
    expect(store.screenPrivacyEnabled, true);
    store.setScreenPrivacyEnabled(false);
    expect(store.screenPrivacyEnabled, false);
  });

  test('balance check stores one combined anchor and account rows', () {
    final d = DateTime(2026, 9, 21);
    store.saveBalanceCheck(d, [
      BalanceAccountEntry(
        date: d,
        accountType: 'current',
        accountName: 'Current account',
        amountCents: 120000,
      ),
      BalanceAccountEntry(
        date: d,
        accountType: 'credit_card',
        accountName: 'Credit card',
        amountCents: -20000,
      ),
    ]);
    expect(store.anchors().single.totalCents, 120000);
    expect(store.accountEntriesForDate(d).length, 2);
    expect(store.hasAnchorOn(d), true);
  });

  test('recorded repayments allow multiple payments on the same date', () {
    final id = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final first = store.insertRepayment(id, DateTime(2026, 10, 1), 15000);
    final second = store.insertRepayment(id, DateTime(2026, 10, 1), 25000);
    var debt = store.debts().single;
    expect(debt.repayments.length, 2);
    expect(
      debt.repayments.map((p) => p.amountCents),
      containsAll(<int>[15000, 25000]),
    );

    store.deleteRepaymentById(first);
    debt = store.debts().single;
    expect(debt.repayments.length, 1);
    expect(debt.repayments.single.id, second);
    expect(debt.repayments.single.amountCents, 25000);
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

  test('0.01 never silently rekeys an existing plaintext database', () async {
    store.close();
    final path = '${dir.path}${Platform.pathSeparator}legacy-plaintext.sqlite';
    final plain = await LocalDatabase.openAtPath(path);
    plain.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 77700),
    );
    plain.close();

    final key = List.filled(64, '2').join();
    await expectLater(
      LocalDatabase.openAtPath(path, encryptionHexKey: key),
      throwsA(isA<StateError>()),
    );

    final reopened = await LocalDatabase.openAtPath(path);
    expect(reopened.anchors().single.totalCents, 77700);
    reopened.close();
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}test.sqlite',
    );
  });

  test('normal startup does not create a pre-migration database copy', () async {
    final path = store.path;
    final rollback = File(
      '${File(path).parent.path}${Platform.pathSeparator}money_calendar.pre_migration.sqlite',
    );
    expect(rollback.existsSync(), false);

    store.close();
    store = await LocalDatabase.openAtPath(path);
    expect(rollback.existsSync(), false);
  });

  test('financial snapshot is refreshed after audited writes', () {
    final before = store.financialSnapshot;
    expect(before.anchors, isEmpty);

    store.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 23), totalCents: 123400),
    );

    final after = store.financialSnapshot;
    expect(identical(before, after), false);
    expect(after.anchors.single.totalCents, 123400);
  });

  test('sync metadata keeps a stable uid and advances revision', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        frequency: 'monthly',
        dueDay: 28,
      ),
    );
    final recurring = store.recurringPayments().single;
    final first = store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;

    store.updateRecurring(recurring.copyWith(name: 'Salary updated'));
    final updated = store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;

    expect(updated['uid'], first['uid']);
    expect(updated['revision'] as int, greaterThan(first['revision'] as int));
    expect(updated['deleted'], 0);

    store.deleteRecurringWithFrozenHistory(
      recurring,
      const <PaymentOccurrence>[],
      DateTime(2026, 8, 31),
    );
    final deleted = store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;
    expect(deleted['uid'], first['uid']);
    expect(deleted['deleted'], 1);
  });

  test('debt conflict updates preserve row and sync identity', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final effective = DateTime(2026, 11, 1);
    store.upsertDebtPaymentChange(debtId, effective, 18000);
    final firstRow = store.db.select(
      'SELECT id FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',
      [debtId, '2026-11-01'],
    ).single;
    final firstId = firstRow['id'] as int;
    final firstMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='debt_payment_change' AND local_key=?",
      ['$firstId'],
    ).single['uid'];

    store.upsertDebtPaymentChange(debtId, effective, 17500);
    final secondRow = store.db.select(
      'SELECT id,payment_cents FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',
      [debtId, '2026-11-01'],
    ).single;
    final secondMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='debt_payment_change' AND local_key=?",
      ['$firstId'],
    ).single['uid'];

    expect(secondRow['id'], firstId);
    expect(secondRow['payment_cents'], 17500);
    expect(secondMeta, firstMeta);
  });

  test('holiday conflict update preserves sync identity', () {
    final date = DateTime(2026, 12, 31);
    store.insertHoliday(date, 'First name');
    final firstMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='bank_holiday' AND local_key=?",
      ['2026-12-31'],
    ).single['uid'];

    store.insertHoliday(date, 'Updated name');
    final secondMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='bank_holiday' AND local_key=?",
      ['2026-12-31'],
    ).single['uid'];

    expect(
      store.db.select('SELECT name FROM bank_holidays WHERE holiday_date=?', [
        '2026-12-31',
      ]).single['name'],
      'Updated name',
    );
    expect(secondMeta, firstMeta);
  });

  test('audit history does not retain financial names', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Private salary description',
        amountCents: 150000,
        frequency: 'monthly',
        dueDay: 1,
      ),
    );
    final audit = store.recentAudit().first;
    expect(audit['entity_type'], 'recurring_payment');
    expect(audit['details'], '');
  });

  test('recurring payment metadata and frozen history persist', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        direction: 'in',
        category: 'Income',
        iconKey: 'salary',
        frequency: 'monthly',
        dueDay: 28,
        workingDayRule: 'previous_working_day',
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final saved = store.recurringPayments().single;
    expect(saved.direction, 'in');
    expect(saved.category, 'Income');
    expect(saved.iconKey, 'salary');

    final through = DateTime(2026, 8, 31);
    store.freezeRecurringHistory(saved, [
      PaymentOccurrence(
        recurringPaymentId: saved.id,
        date: DateTime(2026, 8, 28),
        name: 'Salary',
        amountCents: 250000,
        direction: 'in',
        category: 'Income',
        iconKey: 'salary',
      ),
    ], through);

    final frozen = store.recurringPayments().single;
    expect(frozen.frozenThrough, through);
    expect(store.paymentOccurrences().single.category, 'Income');
  });

  test('deleting recurring rule preserves frozen historical occurrences', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Rent',
        amountCents: -90000,
        direction: 'out',
        category: 'Housing',
        iconKey: 'home',
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final saved = store.recurringPayments().single;
    store.freezeRecurringHistory(saved, [
      PaymentOccurrence(
        recurringPaymentId: saved.id,
        date: DateTime(2026, 8, 3),
        name: 'Rent',
        amountCents: -90000,
        direction: 'out',
        category: 'Housing',
        iconKey: 'home',
      ),
    ], DateTime(2026, 8, 31));
    store.deleteRecurringWithFrozenHistory(
      saved,
      const <PaymentOccurrence>[],
      DateTime(2026, 8, 31),
    );
    expect(store.recurringPayments(), isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId, saved.id);
  });

  test('recurring delete undo restores exact identity and history links', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Rent',
        amountCents: -90000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final saved = store.recurringPayments().single;
    final metaBefore = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${saved.id}'],
    ).single['uid'];
    final through = DateTime(2026, 8, 31);
    final snapshots = <PaymentOccurrence>[
      PaymentOccurrence(
        recurringPaymentId: saved.id,
        date: DateTime(2026, 8, 3),
        name: saved.name,
        amountCents: saved.amountCents,
        direction: saved.direction,
        category: saved.category,
        iconKey: saved.iconKey,
      ),
    ];

    final occurrenceIds = store.deleteRecurringWithFrozenHistory(
      saved,
      snapshots,
      through,
    );
    expect(store.recurringPayments(), isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId, saved.id);

    store.restoreDeletedRecurring(
      saved.copyWith(frozenThrough: through),
      occurrenceIds: occurrenceIds,
    );
    final restored = store.recurringPayments().single;
    expect(restored.id, saved.id);
    expect(restored.startDate, saved.startDate);
    expect(store.paymentOccurrences().single.recurringPaymentId, saved.id);

    final metaAfter = store.db.select(
      "SELECT uid,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${saved.id}'],
    ).single;
    expect(metaAfter['uid'], metaBefore);
    expect(metaAfter['deleted'], 0);
  });

  test('one-off transactions support metadata edit and delete', () {
    final date = DateTime(2026, 9, 18);
    store.addOneOff(
      OneOffTransaction(
        date: date,
        name: 'Car repair',
        amountCents: -21500,
        direction: 'out',
        category: 'Transport',
        iconKey: 'car',
      ),
    );
    var tx = store.oneOffs().single;
    expect(tx.direction, 'out');
    expect(tx.category, 'Transport');
    expect(tx.iconKey, 'car');

    store.updateOneOff(tx.copyWith(name: 'Car service', amountCents: -22000));
    tx = store.oneOffs().single;
    expect(tx.name, 'Car service');
    expect(tx.amountCents, -22000);

    store.deleteOneOff(tx.id!);
    expect(store.oneOffs(), isEmpty);
  });

  test('bank transaction and reconciliation provenance round-trip', () {
    final observed = DateTime.utc(2026, 9, 24, 12, 30);
    final booked = DateTime.utc(2026, 9, 24, 12, 5);
    final effective = DateTime.utc(2026, 9, 24, 12, 0);

    store.addOneOff(
      OneOffTransaction(
        date: DateTime(2026, 9, 24),
        name: 'Bank item',
        amountCents: -1234,
        sourceType: 'bank',
        externalReference: 'bank-1',
        providerStatus: 'booked',
        observedAt: observed,
        providerBookedAt: booked,
        syncBatchId: 7,
      ),
    );
    final tx = store.oneOffs().single;
    expect(tx.providerStatus, 'booked');
    expect(tx.observedAt, observed);
    expect(tx.providerBookedAt, booked);
    expect(tx.syncBatchId, 7);

    store.recordBalanceReconciliation(
      BalanceReconciliationRecord(
        date: DateTime(2026, 9, 24),
        accountKind: 'cash',
        calculatedCents: 100000,
        reportedCents: 99000,
        correctionCents: -1000,
        effectiveAt: effective,
        observedAt: observed,
        syncBatchId: 7,
        balanceType: 'interim_booked',
        providerKey: 'test-provider',
      ),
    );
    final reconciliation = store.balanceReconciliations().single;
    expect(reconciliation.effectiveAt, effective);
    expect(reconciliation.observedAt, observed);
    expect(reconciliation.syncBatchId, 7);
    expect(reconciliation.balanceType, 'interim_booked');
    expect(reconciliation.providerKey, 'test-provider');
  });

  test(
    'bank balance check provenance round-trips on anchor and account entry',
    () {
      final accountId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'test-provider',
          providerAccountRef: 'acct-1',
          connectionRef: 'conn-1',
        ),
      );
      final date = DateTime(2026, 9, 24);
      final effective = DateTime.utc(2026, 9, 24, 9, 30);

      store.saveBalanceCheck(
        date,
        [
          BalanceAccountEntry(
            accountId: accountId,
            date: date,
            accountType: 'current',
            accountName: 'Current',
            accountKind: 'cash',
            amountCents: 85000,
            sourceType: 'bank',
            sourceSyncBatchId: 9,
          ),
        ],
        sourceType: 'bank',
        sourceSyncBatchId: 9,
        effectiveAt: effective,
      );

      final anchor = store.anchors().single;
      expect(anchor.effectiveAt, effective);
      expect(anchor.sourceSyncBatchId, 9);
      final entry = store.accountEntriesForDate(date).single;
      expect(entry.sourceType, 'bank');
      expect(entry.sourceSyncBatchId, 9);
    },
  );

  test('bank operational state persists without credentials', () {
    final accountId = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'test-provider',
        providerAccountRef: 'acct-1',
        connectionRef: 'conn-1',
      ),
    );
    final observed = DateTime.utc(2026, 9, 24, 10);

    store.upsertBankPendingTransaction(
      BankPendingTransaction(
        accountId: accountId,
        externalReference: 'pending-1',
        date: DateTime(2026, 9, 24),
        name: 'Pending card',
        amountCents: -2500,
        direction: 'out',
        observedAt: observed,
        syncBatchId: 1,
      ),
    );
    final pending = store.bankPendingTransactions(accountId: accountId).single;
    expect(pending.externalReference, 'pending-1');
    expect(pending.observedAt, observed);
    expect(pending.syncBatchId, 1);

    store.upsertBankConnectionState(
      BankConnectionState(
        connectionRef: 'conn-1',
        providerKey: 'test-provider',
        status: 'active',
        consentExpiresAt: DateTime.utc(2026, 12, 1),
        lastSuccessfulSyncAt: observed,
      ),
    );
    final connection = store.bankConnectionState('conn-1');
    expect(connection, isNotNull);
    expect(connection!.status, 'active');
    expect(store.bankConnectionStates(), hasLength(1));

    final batchId = store.createBankSyncBatch(
      BankSyncBatch(
        providerKey: 'test-provider',
        connectionRef: 'conn-1',
        startedAt: observed,
      ),
    );
    store.completeBankSyncBatch(
      batchId,
      status: 'failed',
      completedAt: observed.add(const Duration(minutes: 1)),
      retryCount: 1,
      nextRetryAt: observed.add(const Duration(minutes: 2)),
      errorCode: 'transient_network',
    );
    final batch = store.db.select(
      'SELECT * FROM bank_sync_batches WHERE id=?',
      [batchId],
    ).single;
    expect(batch['status'], 'failed');
    expect(batch['retry_count'], 1);
    expect(batch['error_code'], 'transient_network');
  });

  test('debt future changes and balance corrections persist', () {
    final id = store.insertDebt(
      'Card',
      150000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    store.insertRepayment(id, DateTime(2026, 9, 20), 30000, status: 'recorded');
    store.upsertDebtPaymentChange(id, DateTime(2026, 11, 1), 25000);
    store.upsertDebtBalanceAnchor(
      id,
      DateTime(2026, 9, 21),
      118000,
      note: 'Statement balance',
    );

    final debt = store.debts().single;
    expect(debt.repayments.single.status, 'recorded');
    expect(debt.paymentChanges.single.paymentCents, 25000);
    expect(debt.balanceAnchors.single.balanceCents, 118000);
    expect(debt.balanceAnchors.single.note, 'Statement balance');
  });

  test(
    'deleting debt removes recorded payments changes and balance corrections',
    () {
      final id = store.insertDebt(
        'Card',
        150000,
        20000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      store.insertRepayment(id, DateTime(2026, 9, 20), 30000, status: 'extra');
      store.upsertDebtPaymentChange(id, DateTime(2026, 11, 1), 25000);
      store.upsertDebtBalanceAnchor(id, DateTime(2026, 9, 21), 118000);
      store.deleteDebt(id);
      expect(store.debts(), isEmpty);
    },
  );

  test(
    'persistent balance accounts separate cash liabilities and net position',
    () {
      final currentId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      final cardId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Card',
          accountType: 'credit_card',
          accountKind: 'liability',
        ),
      );
      final d = DateTime(2026, 9, 22);
      store.saveBalanceCheck(d, [
        BalanceAccountEntry(
          accountId: currentId,
          date: d,
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 150000,
        ),
        BalanceAccountEntry(
          accountId: cardId,
          date: d,
          accountType: 'credit_card',
          accountName: 'Card',
          accountKind: 'liability',
          amountCents: -40000,
        ),
      ]);

      expect(store.anchors().single.totalCents, 150000);
      expect(store.availableCashForDate(d), 150000);
      expect(store.liabilitiesForDate(d), 40000);
      expect(store.netPositionForDate(d), 110000);
      expect(store.balanceAccounts().length, 2);
    },
  );

  test(
    'linked liability balance check updates debt without reducing calendar cash twice',
    () {
      final debtId = store.insertDebt(
        'Card debt',
        90000,
        10000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      final currentId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      final cardId = store.insertBalanceAccount(
        FinanceAccount(
          name: 'Credit card',
          accountType: 'credit_card',
          accountKind: 'liability',
          linkedDebtId: debtId,
        ),
      );
      final d = DateTime(2026, 9, 22);
      store.saveBalanceCheck(d, [
        BalanceAccountEntry(
          accountId: currentId,
          date: d,
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 200000,
        ),
        BalanceAccountEntry(
          accountId: cardId,
          date: d,
          accountType: 'credit_card',
          accountName: 'Credit card',
          accountKind: 'liability',
          amountCents: -75000,
        ),
      ]);

      final debt = store.debts().single;
      expect(debt.balanceAnchors.single.balanceCents, 75000);
      expect(store.anchors().single.totalCents, 200000);
      expect(store.netPositionForDate(d), 125000);
    },
  );

  test(
    'debt balance correction updates linked liability entry but not cash anchor',
    () {
      final debtId = store.insertDebt(
        'Loan',
        120000,
        10000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      final cashId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      final loanId = store.insertBalanceAccount(
        FinanceAccount(
          name: 'Loan balance',
          accountType: 'loan',
          accountKind: 'liability',
          linkedDebtId: debtId,
        ),
      );
      final d = DateTime(2026, 9, 22);
      store.saveBalanceCheck(d, [
        BalanceAccountEntry(
          accountId: cashId,
          date: d,
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 180000,
        ),
        BalanceAccountEntry(
          accountId: loanId,
          date: d,
          accountType: 'loan',
          accountName: 'Loan balance',
          accountKind: 'liability',
          amountCents: -120000,
        ),
      ]);
      store.upsertDebtBalanceAnchor(
        debtId,
        d,
        100000,
        note: 'Manual current balance',
      );

      expect(store.anchors().single.totalCents, 180000);
      expect(store.liabilitiesForDate(d), 100000);
      expect(store.netPositionForDate(d), 80000);
    },
  );

  test('archiving an account preserves historical balance entries', () {
    final id = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Savings',
        accountType: 'savings',
        accountKind: 'cash',
      ),
    );
    final d = DateTime(2026, 9, 22);
    store.saveBalanceCheck(d, [
      BalanceAccountEntry(
        accountId: id,
        date: d,
        accountType: 'savings',
        accountName: 'Savings',
        accountKind: 'cash',
        amountCents: 50000,
      ),
    ]);
    store.archiveBalanceAccount(id);

    expect(store.balanceAccounts(), isEmpty);
    expect(store.balanceAccounts(activeOnly: false).single.active, false);
    expect(store.accountEntriesForDate(d).single.amountCents, 50000);
  });

  test('deleting a linked debt keeps account and removes only the link', () {
    final debtId = store.insertDebt(
      'Card',
      80000,
      10000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    store.insertBalanceAccount(
      FinanceAccount(
        name: 'Card',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    store.deleteDebt(debtId);

    final account = store.balanceAccounts().single;
    expect(account.linkedDebtId, isNull);
    expect(store.debts(), isEmpty);
  });

  test('balance correction replace and delete preserve saved accounts', () {
    final debtId = store.insertDebt(
      'Card debt',
      90000,
      10000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final cashId = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
      ),
    );
    final cardId = store.insertBalanceAccount(
      FinanceAccount(
        name: 'Card',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    final oldDate = DateTime(2026, 9, 20);
    final newDate = DateTime(2026, 9, 22);
    store.saveBalanceCheck(oldDate, [
      BalanceAccountEntry(
        accountId: cashId,
        date: oldDate,
        accountType: 'current',
        accountName: 'Current',
        accountKind: 'cash',
        amountCents: 150000,
      ),
      BalanceAccountEntry(
        accountId: cardId,
        date: oldDate,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -70000,
      ),
    ]);

    store.replaceBalanceCheck(oldDate, newDate, [
      BalanceAccountEntry(
        accountId: cashId,
        date: newDate,
        accountType: 'current',
        accountName: 'Current',
        accountKind: 'cash',
        amountCents: 165000,
      ),
      BalanceAccountEntry(
        accountId: cardId,
        date: newDate,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -65000,
      ),
    ]);

    expect(store.hasAnchorOn(oldDate), false);
    expect(store.accountEntriesForDate(oldDate), isEmpty);
    expect(store.hasAnchorOn(newDate), true);
    expect(store.anchors().single.totalCents, 165000);
    expect(store.liabilitiesForDate(newDate), 65000);
    expect(store.debts().single.balanceAnchors.single.date, newDate);
    expect(store.debts().single.balanceAnchors.single.balanceCents, 65000);

    store.deleteBalanceCheck(newDate);
    expect(store.anchors(), isEmpty);
    expect(store.accountEntriesForDate(newDate), isEmpty);
    expect(store.debts().single.balanceAnchors, isEmpty);
    expect(store.balanceAccounts().length, 2);
  });

  test('bank operational schema contains no credential columns', () {
    final rows = store.db.select(
      "SELECT sql FROM sqlite_master WHERE type='table' AND name IN "
      "('bank_connection_states','bank_sync_batches','bank_pending_transactions')",
    );
    final ddl = rows.map((r) => r['sql'].toString().toLowerCase()).join('\n');

    for (final forbidden in const <String>[
      'access_token',
      'refresh_token',
      'client_secret',
      'password',
      'sort_code',
      'account_number',
      'bank_pin',
    ]) {
      expect(ddl, isNot(contains(forbidden)));
    }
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

  test('schema 3 migration turns screenshot protection off once', () async {
    final path = store.path;
    store.setScreenPrivacyEnabled(true);
    store.close();

    final raw = sqlite3.open(path);
    raw.execute('PRAGMA user_version = 3');
    raw.dispose();

    store = await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion, currentDatabaseSchemaVersion);
    expect(store.screenPrivacyEnabled, false);

    store.setScreenPrivacyEnabled(true);
    expect(store.screenPrivacyEnabled, true);
  });

  test(
    'schema 2 database migrates to schema 3 without losing finance data',
    () async {
      final path = store.path;
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 123400),
      );
      store.close();

      final raw = sqlite3.open(path);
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

      store = await LocalDatabase.openAtPath(path);

      expect(store.schemaVersion, currentDatabaseSchemaVersion);
      expect(store.anchors().single.totalCents, 123400);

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
    },
  );

  test(
    'schema 1 database migrates to current schema without losing finance data',
    () async {
      final path = store.path;
      store.addAnchor(
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 123400),
      );
      store.close();

      final raw = sqlite3.open(path);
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
      ]) {
        dropColumnIfExists(item.$1, item.$2);
      }

      raw.execute('DROP INDEX IF EXISTS idx_bank_transaction_external');
      raw.execute('DROP INDEX IF EXISTS idx_balance_reconciliation_date');
      raw.execute('DROP TABLE IF EXISTS balance_reconciliations');
      dropColumnIfExists('settings', 'bank_balance_correction_threshold_cents');
      dropColumnIfExists('one_off_transactions', 'source_type');
      dropColumnIfExists('one_off_transactions', 'account_id');
      dropColumnIfExists('one_off_transactions', 'external_reference');
      dropColumnIfExists('one_off_transactions', 'match_state');
      dropColumnIfExists(
        'one_off_transactions',
        'matched_recurring_payment_id',
      );
      dropColumnIfExists('one_off_transactions', 'matched_scheduled_date');
      dropColumnIfExists('balance_anchors', 'source_type');
      dropColumnIfExists('balance_anchors', 'correction_cents');
      dropColumnIfExists('balance_anchors', 'source_account_id');
      dropColumnIfExists('balance_accounts', 'source_type');
      dropColumnIfExists('balance_accounts', 'provider_key');
      dropColumnIfExists('balance_accounts', 'provider_account_ref');
      dropColumnIfExists('balance_accounts', 'connection_ref');
      raw.execute('PRAGMA user_version = 1');
      raw.dispose();

      store = await LocalDatabase.openAtPath(path);
      expect(store.schemaVersion, currentDatabaseSchemaVersion);
      expect(store.anchors().single.totalCents, 123400);
      expect(store.anchors().single.sourceType, 'manual');
      expect(store.bankBalanceCorrectionThresholdCents, 1);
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

  test('recurring delete and undo preserve row and sync identity', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Rent',
        amountCents: -10000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final rule = store.recurringPayments().single;
    final id = rule.id!;
    final firstUid = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single['uid'];

    final through = DateTime(2026, 8, 31);
    final occurrence = PaymentOccurrence(
      recurringPaymentId: id,
      date: DateTime(2026, 8, 1),
      name: 'Rent',
      amountCents: -10000,
    );
    store.deleteRecurringWithFrozenHistory(rule, [occurrence], through);

    expect(store.recurringPayments(), isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId, id);
    final tombstone = store.db.select(
      "SELECT uid,deleted,revision FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single;
    expect(tombstone['uid'], firstUid);
    expect(tombstone['deleted'], 1);
    final occurrenceId = store.paymentOccurrences().single.id!;
    final occurrenceJournalBefore = store.db.select(
      "SELECT COUNT(*) AS n FROM sync_change_journal "
      "WHERE entity_type='payment_occurrence' AND local_key=?",
      ['$occurrenceId'],
    ).single['n'];

    store.restoreRecurring(rule.copyWith(frozenThrough: through));
    final restored = store.recurringPayments().single;
    expect(restored.id, id);
    expect(restored.frozenThrough, through);
    final restoredMeta = store.db.select(
      "SELECT uid,deleted,revision FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single;
    expect(restoredMeta['uid'], firstUid);
    expect(restoredMeta['deleted'], 0);
    expect(
      restoredMeta['revision'],
      store.db.select(
        "SELECT MAX(entity_revision) AS revision FROM sync_change_journal "
        "WHERE entity_type='recurring_payment' AND local_key=?",
        ['$id'],
      ).single['revision'],
      reason: 'Undo must not advance sync metadata beyond the journal.',
    );
    expect(
      store.db.select(
        "SELECT COUNT(*) AS n FROM sync_change_journal "
        "WHERE entity_type='payment_occurrence' AND local_key=?",
        ['$occurrenceId'],
      ).single['n'],
      occurrenceJournalBefore,
      reason: 'Undo must not journal a no-op historical occurrence update.',
    );
  });

  test('recurring edit freezes history and updates rule atomically', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Old rent',
        amountCents: -10000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final oldRule = store.recurringPayments().single;
    final through = DateTime(2026, 8, 31);
    final occurrence = PaymentOccurrence(
      recurringPaymentId: oldRule.id,
      date: DateTime(2026, 8, 1),
      name: 'Old rent',
      amountCents: -10000,
    );

    store.updateRecurringWithFrozenHistory(
      oldRule,
      oldRule.copyWith(name: 'New rent'),
      [occurrence],
      through,
    );

    final updated = store.recurringPayments().single;
    expect(updated.id, oldRule.id);
    expect(updated.name, 'New rent');
    expect(updated.frozenThrough, through);
    expect(store.paymentOccurrences().single.name, 'Old rent');
  });

  test(
    'matched booked transaction still suppresses frozen history after recurring edit',
    () {
      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -10000,
          frequency: 'monthly',
          dueDay: 1,
          startDate: DateTime(2026, 1, 1),
        ),
      );
      final original = store.recurringPayments().single;
      final date = DateTime(2026, 8, 1);
      store.addOneOff(
        OneOffTransaction(
          date: date,
          name: 'Booked rent',
          amountCents: -10000,
          sourceType: 'bank',
          matchState: 'matched',
          matchedRecurringPaymentId: original.id,
          matchedScheduledDate: date,
        ),
      );

      store.updateRecurringWithFrozenHistory(
        original,
        original.copyWith(name: 'Rent updated'),
        [
          PaymentOccurrence(
            recurringPaymentId: original.id,
            date: date,
            name: original.name,
            amountCents: original.amountCents,
            direction: original.direction,
            category: original.category,
            iconKey: original.iconKey,
          ),
        ],
        DateTime(2026, 8, 31),
      );

      final events = generateEvents(
        recurring: store.recurringPayments(),
        oneOffs: store.oneOffs(),
        debts: store.debts(),
        paymentOccurrences: store.paymentOccurrences(),
        holidays: <DateTime>{},
        start: date,
        end: date,
        debtAsOf: date,
      );
      expect(
        events.where((event) => event.kind == 'actual_recurring'),
        isEmpty,
      );
      expect(events.where((event) => event.kind == 'one_off').length, 1);
    },
  );

  test(
    'matched booked transaction still suppresses frozen history after recurring delete',
    () {
      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -10000,
          frequency: 'monthly',
          dueDay: 1,
          startDate: DateTime(2026, 1, 1),
        ),
      );
      final original = store.recurringPayments().single;
      final date = DateTime(2026, 8, 1);
      store.addOneOff(
        OneOffTransaction(
          date: date,
          name: 'Booked rent',
          amountCents: -10000,
          sourceType: 'bank',
          matchState: 'matched',
          matchedRecurringPaymentId: original.id,
          matchedScheduledDate: date,
        ),
      );

      store.deleteRecurringWithFrozenHistory(original, [
        PaymentOccurrence(
          recurringPaymentId: original.id,
          date: date,
          name: original.name,
          amountCents: original.amountCents,
          direction: original.direction,
          category: original.category,
          iconKey: original.iconKey,
        ),
      ], DateTime(2026, 8, 31));

      final events = generateEvents(
        recurring: store.recurringPayments(),
        oneOffs: store.oneOffs(),
        debts: store.debts(),
        paymentOccurrences: store.paymentOccurrences(),
        holidays: <DateTime>{},
        start: date,
        end: date,
        debtAsOf: date,
      );
      expect(
        events.where((event) => event.kind == 'actual_recurring'),
        isEmpty,
      );
      expect(events.where((event) => event.kind == 'one_off').length, 1);
    },
  );

  test('debt opening balance is immutable once financial history exists', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    store.insertRepayment(debtId, DateTime(2026, 10, 1), 10000);
    final before = store.debts().single;

    store.updateDebt(
      Debt(
        id: debtId,
        name: 'Loan renamed',
        originalBalanceCents: 55555,
        defaultPaymentCents: 17500,
        paymentFrequency: before.paymentFrequency,
        paymentStartDate: before.paymentStartDate,
        repayments: before.repayments,
        paymentChanges: before.paymentChanges,
        balanceAnchors: before.balanceAnchors,
      ),
    );

    final after = store.debts().single;
    expect(after.name, 'Loan renamed');
    expect(after.defaultPaymentCents, 17500);
    expect(after.originalBalanceCents, 100000);
  });

  test(
    'debt opening balance can change before any financial history exists',
    () {
      final debtId = store.insertDebt(
        'Loan',
        100000,
        20000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      final before = store.debts().single;

      store.updateDebt(
        Debt(
          id: debtId,
          name: before.name,
          originalBalanceCents: 120000,
          defaultPaymentCents: before.defaultPaymentCents,
          paymentFrequency: before.paymentFrequency,
          paymentStartDate: before.paymentStartDate,
        ),
      );

      expect(store.debts().single.originalBalanceCents, 120000);
    },
  );

  test('debt delete undo restores exact identities and linked accounts', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final accountId = store.insertBalanceAccount(
      FinanceAccount(
        name: 'Loan account',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    final repaymentId = store.insertRepayment(
      debtId,
      DateTime(2026, 10, 1),
      10000,
    );
    store.upsertDebtPaymentChange(debtId, DateTime(2026, 11, 1), 17500);
    store.upsertDebtBalanceAnchor(
      debtId,
      DateTime(2026, 11, 15),
      85000,
      note: 'Statement',
    );

    final changeId =
        store.db.select('SELECT id FROM debt_payment_changes WHERE debt_id=?', [
              debtId,
            ]).single['id']
            as int;
    final anchorId =
        store.db.select('SELECT id FROM debt_balance_anchors WHERE debt_id=?', [
              debtId,
            ]).single['id']
            as int;

    String uid(String type, int id) =>
        store.db.select(
              'SELECT uid FROM sync_metadata WHERE entity_type=? AND local_key=?',
              [type, '$id'],
            ).single['uid']
            as String;

    final debtUid = uid('debt', debtId);
    final repaymentUid = uid('debt_repayment', repaymentId);
    final changeUid = uid('debt_payment_change', changeId);
    final anchorUid = uid('debt_balance_anchor', anchorId);

    final undo = store.deleteDebtForUndo(debtId);

    expect(store.debts(), isEmpty);
    expect(
      store.balanceAccounts(activeOnly: false).single.linkedDebtId,
      isNull,
    );

    store.restoreDeletedDebt(undo);

    final restored = store.debts().single;
    expect(restored.id, debtId);
    expect(restored.repayments.single.id, repaymentId);
    expect(restored.paymentChanges.single.id, changeId);
    expect(restored.balanceAnchors.single.id, anchorId);
    expect(
      store
          .balanceAccounts(activeOnly: false)
          .firstWhere((a) => a.id == accountId)
          .linkedDebtId,
      debtId,
    );

    expect(uid('debt', debtId), debtUid);
    expect(uid('debt_repayment', repaymentId), repaymentUid);
    expect(uid('debt_payment_change', changeId), changeUid);
    expect(uid('debt_balance_anchor', anchorId), anchorUid);

    for (final item in <(String, int)>[
      ('debt', debtId),
      ('debt_repayment', repaymentId),
      ('debt_payment_change', changeId),
      ('debt_balance_anchor', anchorId),
    ]) {
      final meta = store.db.select(
        'SELECT deleted,revision FROM sync_metadata '
        'WHERE entity_type=? AND local_key=?',
        [item.$1, '${item.$2}'],
      ).single;
      expect(meta['deleted'], 0);
      expect(
        meta['revision'],
        store.db.select(
          'SELECT MAX(entity_revision) AS revision FROM sync_change_journal '
          'WHERE entity_type=? AND local_key=?',
          [item.$1, '${item.$2}'],
        ).single['revision'],
        reason: 'Restored ${item.$1} metadata must match its journal.',
      );
    }
  });

  test(
    'recreating a deleted balance date revives its tombstoned sync identity',
    () {
      final date = DateTime(2026, 9, 29);
      store.addAnchor(BalanceAnchor(date: date, totalCents: 100000));
      final first = store.db.select(
        'SELECT id FROM balance_anchors WHERE anchor_date=?',
        ['2026-09-29'],
      ).single;
      final id = first['id'] as int;
      final uid = store.db.select(
        "SELECT uid FROM sync_metadata "
        "WHERE entity_type='balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'];

      store.deleteBalanceCheck(date);
      expect(
        store.db.select(
          "SELECT deleted FROM sync_metadata "
          "WHERE entity_type='balance_anchor' AND local_key=?",
          ['$id'],
        ).single['deleted'],
        1,
      );

      store.addAnchor(BalanceAnchor(date: date, totalCents: 125000));

      final restored = store.db.select(
        'SELECT id,total_cents FROM balance_anchors WHERE anchor_date=?',
        ['2026-09-29'],
      ).single;
      expect(restored['id'], id);
      expect(restored['total_cents'], 125000);

      final meta = store.db.select(
        "SELECT uid,deleted,revision FROM sync_metadata "
        "WHERE entity_type='balance_anchor' AND local_key=?",
        ['$id'],
      ).single;
      expect(meta['uid'], uid);
      expect(meta['deleted'], 0);
      expect(
        meta['revision'],
        store.db.select(
          "SELECT MAX(entity_revision) AS revision FROM sync_change_journal "
          "WHERE entity_type='balance_anchor' AND local_key=?",
          ['$id'],
        ).single['revision'],
      );
      expect(
        store.db
            .select(
              "SELECT operation FROM sync_change_journal "
              "WHERE entity_type='balance_anchor' AND local_key=? ORDER BY id",
              ['$id'],
            )
            .map((row) => row['operation'])
            .toList(),
        ['insert', 'delete', 'insert'],
      );
    },
  );

  test('debt date-key rows revive their prior tombstoned sync identities', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      10000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final changeDate = DateTime(2026, 11, 1);
    final anchorDate = DateTime(2026, 11, 15);

    store.upsertDebtPaymentChange(debtId, changeDate, 9000);
    store.upsertDebtBalanceAnchor(debtId, anchorDate, 80000, note: 'Statement');

    final changeId =
        store.db.select(
              'SELECT id FROM debt_payment_changes '
              'WHERE debt_id=? AND effective_date=?',
              [debtId, '2026-11-01'],
            ).single['id']
            as int;
    final anchorId =
        store.db.select(
              'SELECT id FROM debt_balance_anchors '
              'WHERE debt_id=? AND anchor_date=?',
              [debtId, '2026-11-15'],
            ).single['id']
            as int;

    String uid(String type, int id) =>
        store.db.select(
              'SELECT uid FROM sync_metadata WHERE entity_type=? AND local_key=?',
              [type, '$id'],
            ).single['uid']
            as String;
    final changeUid = uid('debt_payment_change', changeId);
    final anchorUid = uid('debt_balance_anchor', anchorId);

    store.deleteDebtPaymentChange(debtId, changeDate);
    store.deleteDebtBalanceAnchor(debtId, anchorDate);

    store.upsertDebtPaymentChange(debtId, changeDate, 8500);
    store.upsertDebtBalanceAnchor(
      debtId,
      anchorDate,
      75000,
      note: 'Corrected statement',
    );

    final changeRow = store.db.select(
      'SELECT id,payment_cents FROM debt_payment_changes '
      'WHERE debt_id=? AND effective_date=?',
      [debtId, '2026-11-01'],
    ).single;
    expect(changeRow['id'], changeId);
    expect(changeRow['payment_cents'], 8500);

    final anchorRow = store.db.select(
      'SELECT id,balance_cents FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId, '2026-11-15'],
    ).single;
    expect(anchorRow['id'], anchorId);
    expect(anchorRow['balance_cents'], 75000);
    expect(uid('debt_payment_change', changeId), changeUid);
    expect(uid('debt_balance_anchor', anchorId), anchorUid);

    for (final item in <(String, int)>[
      ('debt_payment_change', changeId),
      ('debt_balance_anchor', anchorId),
    ]) {
      final meta = store.db.select(
        'SELECT deleted,revision FROM sync_metadata '
        'WHERE entity_type=? AND local_key=?',
        [item.$1, '${item.$2}'],
      ).single;
      expect(meta['deleted'], 0);
      expect(
        meta['revision'],
        store.db.select(
          'SELECT MAX(entity_revision) AS revision FROM sync_change_journal '
          'WHERE entity_type=? AND local_key=?',
          [item.$1, '${item.$2}'],
        ).single['revision'],
      );
      expect(
        store.db
            .select(
              'SELECT operation FROM sync_change_journal '
              'WHERE entity_type=? AND local_key=? ORDER BY id',
              [item.$1, '${item.$2}'],
            )
            .map((row) => row['operation'])
            .toList(),
        ['insert', 'delete', 'insert'],
      );
    }
  });

  test('same-date balance anchor update preserves row and sync identity', () {
    final date = DateTime(2026, 9, 30);
    store.addAnchor(BalanceAnchor(date: date, totalCents: 100000));

    final first = store.db
        .select(
          '''SELECT a.id,m.uid,m.revision
         FROM balance_anchors a
         JOIN sync_metadata m
           ON m.entity_type='balance_anchor'
          AND m.local_key=CAST(a.id AS TEXT)
         WHERE a.anchor_date=?''',
          ['2026-09-30'],
        )
        .single;

    store.addAnchor(BalanceAnchor(date: date, totalCents: 125000));

    final second = store.db
        .select(
          '''SELECT a.id,a.total_cents,m.uid,m.revision
         FROM balance_anchors a
         JOIN sync_metadata m
           ON m.entity_type='balance_anchor'
          AND m.local_key=CAST(a.id AS TEXT)
         WHERE a.anchor_date=?''',
          ['2026-09-30'],
        )
        .single;

    expect(second['id'], first['id']);
    expect(second['uid'], first['uid']);
    expect(second['revision'] as int, greaterThan(first['revision'] as int));
    expect(second['total_cents'], 125000);
  });

  test('balance anchor upsert preserves row and sync identity', () {
    final date = DateTime(2026, 9, 26);
    store.addAnchor(
      BalanceAnchor(date: date, totalCents: 100000, note: 'First'),
    );
    final first = store.db.select(
      'SELECT id FROM balance_anchors WHERE anchor_date=?',
      ['2026-09-26'],
    ).single;
    final id = first['id'] as int;
    final uid = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='balance_anchor' AND local_key=?",
      ['$id'],
    ).single['uid'];

    store.addAnchor(
      BalanceAnchor(date: date, totalCents: 125000, note: 'Updated'),
    );

    final second = store.db.select(
      'SELECT id,total_cents,note FROM balance_anchors WHERE anchor_date=?',
      ['2026-09-26'],
    ).single;
    expect(second['id'], id);
    expect(second['total_cents'], 125000);
    expect(second['note'], 'Updated');
    expect(
      store.db.select(
        "SELECT uid,deleted FROM sync_metadata "
        "WHERE entity_type='balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'],
      uid,
    );
  });

  test('linked debt balance-check upsert preserves row and sync identity', () {
    final debtId = store.insertDebt(
      'Card',
      50000,
      5000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final accountId = store.insertBalanceAccount(
      FinanceAccount(
        name: 'Card',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    final date = DateTime(2026, 9, 26);

    store.saveBalanceCheck(date, [
      BalanceAccountEntry(
        accountId: accountId,
        date: date,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -40000,
      ),
    ]);
    final first = store.db.select(
      'SELECT id FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId, '2026-09-26'],
    ).single;
    final id = first['id'] as int;
    final uid = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='debt_balance_anchor' AND local_key=?",
      ['$id'],
    ).single['uid'];

    store.saveBalanceCheck(date, [
      BalanceAccountEntry(
        accountId: accountId,
        date: date,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -35000,
      ),
    ]);

    final second = store.db.select(
      'SELECT id,balance_cents FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId, '2026-09-26'],
    ).single;
    expect(second['id'], id);
    expect(second['balance_cents'], 35000);
    expect(
      store.db.select(
        "SELECT uid FROM sync_metadata "
        "WHERE entity_type='debt_balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'],
      uid,
    );
  });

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

  test('sync journal records device-aware causal versions', () async {
    final actor = '11111111111111111111111111111111';
    final path = '${dir.path}${Platform.pathSeparator}sync-causal.sqlite';
    final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
    addTearDown(causal.close);

    causal.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        frequency: 'monthly',
        dueDay: 28,
      ),
    );
    final rule = causal.recurringPayments().single;
    causal.updateRecurring(rule.copyWith(name: 'Salary updated'));

    final meta = causal.db.select(
      "SELECT uid,revision,last_actor_id,last_actor_sequence "
      "FROM sync_metadata WHERE entity_type='recurring_payment' AND local_key=?",
      ['${rule.id}'],
    ).single;
    expect(meta['last_actor_id'], actor);
    expect(meta['last_actor_sequence'], 2);
    expect(meta['revision'], 2);

    final journal = causal.db.select(
      "SELECT operation,origin_actor_id,actor_sequence,base_revision,"
      "entity_revision,entity_uid FROM sync_change_journal "
      "WHERE entity_type='recurring_payment' ORDER BY actor_sequence",
    );
    expect(journal.length, 2);
    expect(journal.map((row) => row['operation']).toList(), [
      'insert',
      'update',
    ]);
    expect(journal.map((row) => row['actor_sequence']).toList(), [1, 2]);
    expect(journal.map((row) => row['base_revision']).toList(), [0, 1]);
    expect(journal.map((row) => row['entity_revision']).toList(), [1, 2]);
    expect(journal.every((row) => row['origin_actor_id'] == actor), true);
    expect(journal.every((row) => row['entity_uid'] == meta['uid']), true);

    final version = causal.db.select(
      'SELECT actor_sequence FROM sync_entity_versions '
      'WHERE entity_uid=? AND actor_id=?',
      [meta['uid'], actor],
    ).single;
    expect(version['actor_sequence'], 2);
  });

  test('sync journal actor sequence is monotonic across entities', () async {
    final actor = '22222222222222222222222222222222';
    final path = '${dir.path}${Platform.pathSeparator}sync-sequence.sqlite';
    final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
    addTearDown(causal.close);

    causal.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        frequency: 'monthly',
        dueDay: 28,
      ),
    );
    causal.insertHoliday(DateTime(2026, 12, 25), 'Christmas');

    final seq = causal.db
        .select(
          'SELECT actor_sequence FROM sync_change_journal '
          'WHERE origin_actor_id=? ORDER BY actor_sequence',
          [actor],
        )
        .map((row) => row['actor_sequence'])
        .toList();
    expect(seq, [1, 2]);
  });

  test(
    'sync journal stores exact row payload and prior version vector',
    () async {
      final actor = '33333333333333333333333333333333';
      final path = '${dir.path}${Platform.pathSeparator}sync-payload.sqlite';
      final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
      addTearDown(causal.close);

      causal.addRecurring(
        RecurringPayment(
          name: 'Salary',
          amountCents: 250000,
          direction: 'in',
          frequency: 'monthly',
          dueDay: 28,
        ),
      );
      final rule = causal.recurringPayments().single;
      causal.updateRecurring(
        rule.copyWith(name: 'Updated salary', amountCents: 260000),
      );

      final rows = causal.db.select(
        'SELECT operation,payload_json,base_vector_json '
        'FROM sync_change_journal '
        'WHERE entity_type=? ORDER BY actor_sequence',
        ['recurring_payment'],
      );
      expect(rows.length, 2);

      final inserted =
          jsonDecode(rows[0]['payload_json'] as String) as Map<String, dynamic>;
      expect(inserted['name'], 'Salary');
      expect(inserted['amount_cents'], 250000);
      expect(jsonDecode(rows[0]['base_vector_json'] as String), isEmpty);

      final updated =
          jsonDecode(rows[1]['payload_json'] as String) as Map<String, dynamic>;
      expect(updated['name'], 'Updated salary');
      expect(updated['amount_cents'], 260000);
      expect(
        jsonDecode(rows[1]['base_vector_json'] as String),
        containsPair(actor, 1),
      );
    },
  );

  test('multi-row balance check uses one sync change group', () async {
    final actor = '44444444444444444444444444444444';
    final path = '${dir.path}${Platform.pathSeparator}sync-group.sqlite';
    final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
    addTearDown(causal.close);

    final debtId = causal.insertDebt(
      'Card',
      50000,
      5000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final cashId = causal.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
      ),
    );
    final cardId = causal.insertBalanceAccount(
      FinanceAccount(
        name: 'Card',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    final before =
        (causal.db
                .select(
                  'SELECT COALESCE(MAX(id),0) AS id FROM sync_change_journal',
                )
                .single['id']
            as int?) ??
        0;

    final date = DateTime(2026, 9, 26);
    causal.saveBalanceCheck(date, [
      BalanceAccountEntry(
        accountId: cashId,
        date: date,
        accountType: 'current',
        accountName: 'Current',
        accountKind: 'cash',
        amountCents: 100000,
      ),
      BalanceAccountEntry(
        accountId: cardId,
        date: date,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -20000,
      ),
    ]);

    final rows = causal.db.select(
      'SELECT group_uid,entity_type FROM sync_change_journal '
      'WHERE id>? ORDER BY id',
      [before],
    );
    expect(rows.length, greaterThanOrEqualTo(4));
    expect(rows.map((row) => row['group_uid']).toSet().length, 1);
    expect(
      rows.map((row) => row['entity_type']).toSet(),
      containsAll(<String>{
        'balance_anchor',
        'balance_entry',
        'debt_balance_anchor',
      }),
    );
  });

  test(
    'persistence rejects recurring and one-off direction sign mismatches',
    () {
      expect(
        () => store.addRecurring(
          RecurringPayment(
            name: 'Invalid income',
            amountCents: -100,
            direction: 'in',
            frequency: 'monthly',
            dueDay: 1,
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(store.recurringPayments(), isEmpty);

      expect(
        () => store.addOneOff(
          OneOffTransaction(
            date: DateTime(2026, 9, 30),
            name: 'Invalid outgoing',
            amountCents: 100,
            direction: 'out',
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(store.oneOffs(), isEmpty);
    },
  );

  test('integrity check rejects persisted one-off direction sign mismatch', () {
    store.db.execute(
      "INSERT INTO one_off_transactions("
      "transaction_date,name,amount_cents,direction,category,icon_key,"
      "source_type,match_state,provider_status"
      ") VALUES(?,?,?,?,?,?,?,?,?)",
      [
        '2026-09-30',
        'Invalid persisted row',
        100,
        'out',
        'Other',
        'repeat',
        'manual',
        'not_applicable',
        'booked',
      ],
    );

    expect(store.verifyIntegrity(), isNot('ok'));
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

  test(
    'schema 8 migrates sync apply/conflict state to the current schema',
    () async {
      final path = '${dir.path}${Platform.pathSeparator}sync-v8.sqlite';
      final v8 = await LocalDatabase.openAtPath(path);
      v8.close();
      final raw = sqlite3.open(path);
      raw.execute('DROP TABLE IF EXISTS sync_peer_acknowledgements');
      raw.execute('DROP TABLE IF EXISTS sync_peers');
      raw.execute('DROP TABLE IF EXISTS sync_conflicts');
      raw.execute('DROP TABLE IF EXISTS sync_incoming_receipts');
      raw.execute('DROP TABLE IF EXISTS sync_apply_context');
      raw.execute('PRAGMA user_version = 8');
      raw.dispose();

      final migrated = await LocalDatabase.openAtPath(path);
      expect(migrated.schemaVersion, currentDatabaseSchemaVersion);
      final tables = migrated.db
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row) => row['name'].toString())
          .toSet();
      expect(
        tables,
        containsAll(<String>{
          'sync_apply_context',
          'sync_incoming_receipts',
          'sync_conflicts',
          'sync_peers',
          'sync_peer_acknowledgements',
        }),
      );
      migrated.close();
    },
  );

  test(
    'two databases replay sync idempotently and resolve relationships by UID',
    () async {
      final aPath = '${dir.path}${Platform.pathSeparator}sync-a.sqlite';
      final bPath = '${dir.path}${Platform.pathSeparator}sync-b.sqlite';
      final a = await LocalDatabase.openAtPath(
        aPath,
        syncActorId: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );
      final b = await LocalDatabase.openAtPath(
        bPath,
        syncActorId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      );
      addTearDown(a.close);
      addTearDown(b.close);
      a.trustSyncPeer(
        peerId: b.syncActorId,
        displayName: 'B',
        identityFingerprint: 'fingerprint-b',
      );
      b.trustSyncPeer(
        peerId: a.syncActorId,
        displayName: 'A',
        identityFingerprint: 'fingerprint-a',
      );

      // Give B a different local row-id space before receiving A's debt.
      b.insertDebt(
        'Unrelated',
        1000,
        100,
        paymentStartDate: DateTime(2026, 10, 1),
      );

      final debtId = a.insertDebt(
        'Loan',
        50000,
        5000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      a.insertRepayment(debtId, DateTime(2026, 10, 1), 5000);

      final changes = a.outgoingSyncChanges();
      final debtChange = changes.singleWhere(
        (change) => change.entityType == 'debt',
      );
      final repaymentChange = changes.singleWhere(
        (change) => change.entityType == 'debt_repayment',
      );
      expect(repaymentChange.payload, contains('debt_id_uid'));
      expect(repaymentChange.payload, isNot(contains('debt_id')));

      expect(
        b.applyIncomingSyncBatch(a.syncActorId, <SyncChangeEnvelope>[
          debtChange,
        ]).disposition,
        SyncBatchDisposition.applied,
      );
      expect(
        b.applyIncomingSyncBatch(a.syncActorId, <SyncChangeEnvelope>[
          repaymentChange,
        ]).disposition,
        SyncBatchDisposition.applied,
      );
      final imported = b.debts().singleWhere((debt) => debt.name == 'Loan');
      expect(imported.id, isNot(debtId));
      expect(imported.repayments.single.amountCents, 5000);

      final duplicate = b.applyIncomingSyncBatch(
        a.syncActorId,
        <SyncChangeEnvelope>[repaymentChange],
      );
      expect(duplicate.disposition, SyncBatchDisposition.duplicate);
      expect(imported.repayments, hasLength(1));
    },
  );

  test(
    'concurrent financial edits are stored for review instead of overwritten',
    () async {
      final a = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}conflict-a.sqlite',
        syncActorId: 'cccccccccccccccccccccccccccccccc',
      );
      final b = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}conflict-b.sqlite',
        syncActorId: 'dddddddddddddddddddddddddddddddd',
      );
      addTearDown(a.close);
      addTearDown(b.close);
      a.trustSyncPeer(
        peerId: b.syncActorId,
        displayName: 'B',
        identityFingerprint: 'fp-b',
      );
      b.trustSyncPeer(
        peerId: a.syncActorId,
        displayName: 'A',
        identityFingerprint: 'fp-a',
      );

      a.addRecurring(
        RecurringPayment(
          name: 'Salary',
          amountCents: 100000,
          direction: 'in',
          frequency: 'monthly',
          dueDay: 28,
        ),
      );
      final seed = a.outgoingSyncChanges().single;
      expect(
        b.applyIncomingSyncBatch(a.syncActorId, <SyncChangeEnvelope>[
          seed,
        ]).disposition,
        SyncBatchDisposition.applied,
      );

      var aRule = a.recurringPayments().single;
      var bRule = b.recurringPayments().single;
      a.updateRecurring(aRule.copyWith(name: 'Salary A'));
      b.updateRecurring(bRule.copyWith(name: 'Salary B'));
      final aEdit = a
          .outgoingSyncChanges()
          .where((change) => change.actorSequence == 2)
          .single;

      final result = b.applyIncomingSyncBatch(
        a.syncActorId,
        <SyncChangeEnvelope>[aEdit],
      );
      expect(result.disposition, SyncBatchDisposition.conflict);
      expect(b.recurringPayments().single.name, 'Salary B');
      expect(b.unresolvedSyncConflicts(), hasLength(1));

      b.resolveSyncConflictKeepingLocal(b.unresolvedSyncConflicts().single.id);
      expect(b.unresolvedSyncConflicts(), isEmpty);
      final repeated = b.applyIncomingSyncBatch(
        a.syncActorId,
        <SyncChangeEnvelope>[aEdit],
      );
      expect(repeated.disposition, SyncBatchDisposition.duplicate);
    },
  );

  test(
    'tombstones purge only after every trusted peer acknowledges deletion',
    () async {
      final actor = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
      final peerOne = '11111111111111111111111111111111';
      final peerTwo = '22222222222222222222222222222222';
      final db = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}ack.sqlite',
        syncActorId: actor,
      );
      addTearDown(db.close);
      db.trustSyncPeer(
        peerId: peerOne,
        displayName: 'One',
        identityFingerprint: 'fp1',
      );
      db.trustSyncPeer(
        peerId: peerTwo,
        displayName: 'Two',
        identityFingerprint: 'fp2',
      );
      db.addRecurring(
        RecurringPayment(
          name: 'Bill',
          amountCents: -1000,
          direction: 'out',
          frequency: 'monthly',
          dueDay: 1,
        ),
      );
      final rule = db.recurringPayments().single;
      db.deleteRecurringWithFrozenHistory(
        rule,
        const <PaymentOccurrence>[],
        DateTime(2026, 9, 30),
      );
      final deletion = db
          .outgoingSyncChanges()
          .where((change) => change.operation == 'delete')
          .single;
      expect(db.purgeAcknowledgedSyncTombstones(), 0);
      db.recordPeerAcknowledgement(peerOne, actor, deletion.actorSequence);
      expect(db.purgeAcknowledgedSyncTombstones(), 0);
      db.recordPeerAcknowledgement(peerTwo, actor, deletion.actorSequence);
      expect(db.purgeAcknowledgedSyncTombstones(), 1);
    },
  );
}

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'app/app_metadata.dart';
import 'data/app_preferences.dart';
import 'data/financial_snapshot.dart';
import 'engine.dart';
import 'models.dart';
import 'services/local_sync_protocol.dart';

part 'database_schema.dart';
part 'database_preferences.dart';
part 'database_sync.dart';
part 'database_banking.dart';
part 'database_recurring.dart';
part 'database_debts.dart';
part 'database_backup.dart';

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime _parseDate(Object? v) => DateTime.parse(v.toString());
DateTime? _parseTimestamp(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());
String? _timestamp(DateTime? value) => value?.toUtc().toIso8601String();

String _newSyncActorId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

String _validateSyncActorId(String value) {
  final normalized = value.trim().toLowerCase();
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(normalized)) {
    throw const FormatException('Invalid sync actor identity.');
  }
  return normalized;
}

class DeletedDebtSnapshot {
  final Debt debt;
  final List<int> linkedAccountIds;

  const DeletedDebtSnapshot({
    required this.debt,
    required this.linkedAccountIds,
  });
}

class StagedDatabaseRecovery {
  final String livePath;
  final String stagingPath;

  const StagedDatabaseRecovery({
    required this.livePath,
    required this.stagingPath,
  });
}

class LocalDatabase {
  static const int recoveryBackupProfileVersion = 1;
  static const int recoveryBackupManifestVersion = 1;
  static const int recoveryBackupMinimumPassphraseCharacters = 15;
  static const String recoveryBackupCipher = 'chacha20';
  static const int recoveryBackupKdfIterations = 64007;
  static const int recoveryBackupLegacyMode = 0;
  static const int recoveryBackupPlaintextHeaderSize = 0;

  static const int databaseBusyTimeoutMilliseconds = 5000;
  static const String databaseJournalMode = 'delete';
  static const int databaseSynchronousLevel = 3;

  final Database db;
  final String path;
  final String? encryptionHexKey;
  final String syncActorId;
  FinancialSnapshot? _financialSnapshot;
  int _financialSnapshotLoadCount = 0;

  LocalDatabase._(this.db, this.path, this.encryptionHexKey, this.syncActorId);

  static const bool _traceDatabaseOpen = bool.fromEnvironment(
    'MONEY_CALENDAR_DB_OPEN_TRACE',
  );

  static void _traceOpen(String stage) {
    if (_traceDatabaseOpen) stderr.writeln('DB OPEN TRACE $stage');
  }

  static Future<String> defaultPath() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return '${dir.path}${Platform.pathSeparator}money_calendar.sqlite';
  }

  static Future<bool> defaultDatabaseExists() async {
    final file = File(await defaultPath());
    return await file.exists() && await file.length() > 0;
  }

  static Future<LocalDatabase> open({
    String? encryptionHexKey,
    String? syncActorId,
  }) async {
    return openAtPath(
      await defaultPath(),
      encryptionHexKey: encryptionHexKey,
      syncActorId: syncActorId,
    );
  }

  static void _applyDatabaseKey(Database database, String? encryptionHexKey) {
    if (encryptionHexKey == null) return;
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(encryptionHexKey)) {
      throw const FormatException('Invalid database encryption key.');
    }
    database.execute("PRAGMA hexkey='$encryptionHexKey'");
  }

  static void _applyRuntimeProfile(Database database) {
    // Configure lock handling before journal mode, because changing journal
    // mode can itself need a lock.
    database.execute('PRAGMA busy_timeout = $databaseBusyTimeoutMilliseconds');
    database.execute('PRAGMA foreign_keys = ON');

    final mode = database
        .select('PRAGMA journal_mode = DELETE')
        .single
        .values
        .single
        .toString()
        .toLowerCase();
    if (mode != databaseJournalMode) {
      throw StateError(
        'Could not apply the required SQLite journal mode: $mode.',
      );
    }

    // EXTRA adds a directory sync after rollback-journal deletion, providing
    // the strongest SQLite durability level for DELETE journal mode.
    database.execute('PRAGMA synchronous = EXTRA');

    final foreignKeys =
        database.select('PRAGMA foreign_keys').single.values.single as int?;
    final busyTimeout =
        database.select('PRAGMA busy_timeout').single.values.single as int?;
    final synchronous =
        database.select('PRAGMA synchronous').single.values.single as int?;
    if (foreignKeys != 1 ||
        busyTimeout != databaseBusyTimeoutMilliseconds ||
        synchronous != databaseSynchronousLevel) {
      throw StateError('Could not apply the required SQLite runtime profile.');
    }
  }

  static void _verifyMigrationSnapshot(
    Database database, {
    required int expectedSchemaVersion,
  }) {
    final integrity = database
        .select('PRAGMA integrity_check')
        .expand((row) => row.keys.map((key) => '${row[key]}'))
        .toList();
    if (integrity.length != 1 || integrity.single.toLowerCase() != 'ok') {
      throw FormatException(
        'Migration snapshot integrity check failed: ${integrity.join('; ')}',
      );
    }
    final foreign = database.select('PRAGMA foreign_key_check');
    if (foreign.isNotEmpty) {
      throw FormatException(
        'Migration snapshot foreign-key check failed with '
        '${foreign.length} issue(s).',
      );
    }
    final version =
        (database.select('PRAGMA user_version').single['user_version']
            as int?) ??
        0;
    if (version != expectedSchemaVersion) {
      throw FormatException(
        'Migration snapshot schema $version does not match expected '
        '$expectedSchemaVersion.',
      );
    }
    final settings = database.select(
      'SELECT COUNT(*) AS n FROM settings WHERE id=1',
    );
    if (settings.isEmpty || ((settings.single['n'] as int?) ?? 0) != 1) {
      throw const FormatException(
        'Migration snapshot settings state is incomplete.',
      );
    }
  }

  static void _verifyPreMigrationSource(Database database) {
    final quick = database
        .select('PRAGMA quick_check')
        .expand((row) => row.values)
        .map((value) => value.toString().toLowerCase())
        .toList();
    if (quick.length != 1 || quick.single != 'ok') {
      throw FormatException(
        'Database quick-check failed before migration: ${quick.join('; ')}',
      );
    }
    final foreign = database.select('PRAGMA foreign_key_check');
    if (foreign.isNotEmpty) {
      throw FormatException(
        'Database has ${foreign.length} foreign-key issue(s) before migration.',
      );
    }
  }

  static Future<void> _createVerifiedMigrationSnapshot(
    Database source,
    String targetPath, {
    required int expectedSchemaVersion,
    String? encryptionHexKey,
  }) async {
    _verifyPreMigrationSource(source);
    final file = File(targetPath);
    if (await file.exists()) await file.delete();
    final target = sqlite3.open(targetPath);
    try {
      _applyDatabaseKey(target, encryptionHexKey);
      await source.backup(target).drain();
      _verifyMigrationSnapshot(
        target,
        expectedSchemaVersion: expectedSchemaVersion,
      );
    } finally {
      target.close();
    }
  }

  static Future<void> _restoreVerifiedMigrationSnapshot(
    String snapshotPath,
    String targetPath, {
    required int expectedSchemaVersion,
    String? encryptionHexKey,
  }) async {
    final snapshot = sqlite3.open(snapshotPath, mode: OpenMode.readOnly);
    Database? target;
    try {
      _applyDatabaseKey(snapshot, encryptionHexKey);
      _verifyMigrationSnapshot(
        snapshot,
        expectedSchemaVersion: expectedSchemaVersion,
      );
      target = sqlite3.open(targetPath);
      _applyDatabaseKey(target, encryptionHexKey);
      await snapshot.backup(target).drain();
      _verifyMigrationSnapshot(
        target,
        expectedSchemaVersion: expectedSchemaVersion,
      );
    } finally {
      try {
        target?.close();
      } catch (_) {}
      snapshot.close();
    }
  }

  static Future<LocalDatabase> openAtPath(
    String path, {
    String? encryptionHexKey,
    String? syncActorId,
  }) async {
    _traceOpen('entry');
    final actorId = _validateSyncActorId(syncActorId ?? _newSyncActorId());
    _traceOpen('actor-ready');
    final source = File(path);
    _traceOpen('parent-create-start');
    await source.parent.create(recursive: true);
    _traceOpen('parent-create-done');
    final hadDatabase = await source.exists() && await source.length() > 0;
    _traceOpen('source-state-ready');
    final rollback = File(
      '${source.parent.path}${Platform.pathSeparator}money_calendar.pre_migration.sqlite',
    );

    Database? opened;
    var migrationBackupCreated = false;
    try {
      _traceOpen('sqlite-open-start');
      opened = sqlite3.open(path);
      _traceOpen('sqlite-open-done');
      if (encryptionHexKey != null) {
        if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(encryptionHexKey)) {
          throw const FormatException('Invalid database encryption key.');
        }
        opened.execute("PRAGMA hexkey='$encryptionHexKey'");
        if (hadDatabase) {
          try {
            opened.select('SELECT count(*) AS n FROM sqlite_master');
          } catch (_) {
            throw StateError(
              'The secure local database could not be unlocked with this installation key.',
            );
          }
        }
      }

      _traceOpen('runtime-profile-start');
      _applyRuntimeProfile(opened);
      _traceOpen('runtime-profile-done');
      final store = LocalDatabase._(opened, path, encryptionHexKey, actorId);
      _traceOpen('schema-version-start');
      final version = store.schemaVersion;
      _traceOpen('schema-version-done');

      if (!hadDatabase) {
        _traceOpen('create-schema-start');
        store._createCurrentSchema();
        _traceOpen('create-schema-done');
      } else if (version == 0) {
        throw StateError(
          'This database belongs to an older Money Calendar line. '
          'This database format is not supported by the current app.',
        );
      } else if (version > currentDatabaseSchemaVersion) {
        throw StateError(
          'This database was created by a newer Money Calendar version.',
        );
      } else if (version < currentDatabaseSchemaVersion) {
        await _createVerifiedMigrationSnapshot(
          opened,
          rollback.path,
          expectedSchemaVersion: version,
          encryptionHexKey: encryptionHexKey,
        );
        migrationBackupCreated = true;
        store._migrateFrom(version);
        final migratedHealth = store.verifyIntegrity();
        if (migratedHealth != 'ok') {
          throw StateError(
            'Migrated database failed validation: $migratedHealth',
          );
        }
      }

      _traceOpen('snapshot-load-start');
      store.refreshFinancialSnapshot();
      _traceOpen('snapshot-load-done');
      return store;
    } catch (_) {
      _traceOpen('error');
      try {
        opened?.close();
      } catch (_) {}
      if (migrationBackupCreated && await rollback.exists()) {
        try {
          final rollbackDb = sqlite3.open(
            rollback.path,
            mode: OpenMode.readOnly,
          );
          int rollbackVersion;
          try {
            _applyDatabaseKey(rollbackDb, encryptionHexKey);
            rollbackVersion =
                (rollbackDb.select('PRAGMA user_version').single['user_version']
                    as int?) ??
                0;
          } finally {
            rollbackDb.close();
          }
          await _restoreVerifiedMigrationSnapshot(
            rollback.path,
            path,
            expectedSchemaVersion: rollbackVersion,
            encryptionHexKey: encryptionHexKey,
          );
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<void> _deleteDatabaseFiles(String basePath) async {
    for (final suffix in const <String>['', '-wal', '-shm']) {
      final file = File('$basePath$suffix');
      if (await file.exists()) await file.delete();
    }
  }

  static Future<StagedDatabaseRecovery> stagePortableRecovery({
    required String livePath,
    required String backupPath,
    required String passphrase,
    required String encryptionHexKey,
  }) async {
    if (passphrase.length < 8) {
      throw const FormatException(
        'Recovery Backup passphrase must be at least 8 characters.',
      );
    }
    final stagingPath = '$livePath.recovery-staging';
    await _deleteDatabaseFiles(stagingPath);

    LocalDatabase? staging;
    try {
      staging = await openAtPath(
        stagingPath,
        encryptionHexKey: encryptionHexKey,
      );
      staging.restoreFromBackup(backupPath, passphrase: passphrase);
      _verifyMigrationSnapshot(
        staging.db,
        expectedSchemaVersion: currentDatabaseSchemaVersion,
      );
      try {
        staging.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      } catch (_) {}
      staging.close();
      staging = null;
      return StagedDatabaseRecovery(
        livePath: livePath,
        stagingPath: stagingPath,
      );
    } catch (_) {
      try {
        staging?.close();
      } catch (_) {}
      await _deleteDatabaseFiles(stagingPath);
      rethrow;
    }
  }

  static Future<void> discardStagedRecovery(
    StagedDatabaseRecovery staged,
  ) async {
    await _deleteDatabaseFiles(staged.stagingPath);
  }

  static Future<String?> commitStagedRecovery(
    StagedDatabaseRecovery staged, {
    DateTime? now,
  }) async {
    final stagingFile = File(staged.stagingPath);
    if (!await stagingFile.exists()) {
      throw StateError('Verified recovery staging database is missing.');
    }

    final liveFile = File(staged.livePath);
    final parent = liveFile.parent;
    await parent.create(recursive: true);
    final preservedDir = Directory(
      '${parent.path}${Platform.pathSeparator}recovery_preserved',
    );
    await preservedDir.create(recursive: true);

    final stampTime = (now ?? DateTime.now()).toUtc();
    final stamp =
        '${stampTime.year}'
        '${stampTime.month.toString().padLeft(2, '0')}'
        '${stampTime.day.toString().padLeft(2, '0')}-'
        '${stampTime.hour.toString().padLeft(2, '0')}'
        '${stampTime.minute.toString().padLeft(2, '0')}'
        '${stampTime.second.toString().padLeft(2, '0')}';
    final liveName = liveFile.uri.pathSegments.isEmpty
        ? 'money_calendar.sqlite'
        : liveFile.uri.pathSegments.last;
    final preservedMain =
        '${preservedDir.path}${Platform.pathSeparator}'
        '$liveName.failed-$stamp';

    final moved = <({String from, String to})>[];
    try {
      for (final suffix in const <String>['', '-wal', '-shm']) {
        final source = File('${staged.livePath}$suffix');
        if (!await source.exists()) continue;
        final destination = '$preservedMain$suffix';
        await source.rename(destination);
        moved.add((from: source.path, to: destination));
      }

      await stagingFile.rename(staged.livePath);
      for (final suffix in const <String>['-wal', '-shm']) {
        final stale = File('${staged.stagingPath}$suffix');
        if (await stale.exists()) await stale.delete();
      }
      return moved.any((item) => item.from == staged.livePath)
          ? preservedMain
          : null;
    } catch (_) {
      for (final item in moved.reversed) {
        final preserved = File(item.to);
        if (await preserved.exists()) {
          await preserved.rename(item.from);
        }
      }
      rethrow;
    }
  }

  int get schemaVersion =>
      (db.select('PRAGMA user_version').first['user_version'] as int?) ?? 0;

  static const _syncTriggerSpecs = <(String, String, String)>[
    ('recurring_payments', 'recurring_payment', 'id'),
    ('payment_occurrences', 'payment_occurrence', 'id'),
    ('one_off_transactions', 'one_off', 'id'),
    ('balance_anchors', 'balance_anchor', 'id'),
    ('balance_accounts', 'balance_account', 'id'),
    ('balance_account_entries', 'balance_entry', 'id'),
    ('balance_reconciliations', 'balance_reconciliation', 'id'),
    ('debts', 'debt', 'id'),
    ('debt_repayments', 'debt_repayment', 'id'),
    ('debt_payment_changes', 'debt_payment_change', 'id'),
    ('debt_balance_anchors', 'debt_balance_anchor', 'id'),
    ('bank_holidays', 'bank_holiday', 'holiday_date'),
  ];

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  int get financialSnapshotLoadCountForTesting => _financialSnapshotLoadCount;

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
    _financialSnapshotLoadCount++;
    final recurring = db
        .select('SELECT * FROM recurring_payments ORDER BY name')
        .map(
          (r) => RecurringPayment(
            id: r['id'] as int,
            name: r['name'] as String,
            amountCents: r['amount_cents'] as int,
            direction: r['direction'] as String?,
            category: (r['category'] as String?) ?? 'Other',
            iconKey: (r['icon_key'] as String?) ?? 'repeat',
            frequency: r['frequency'] as String,
            dueDay: r['due_day'] as int?,
            startDate: r['start_date'] == null
                ? null
                : _parseDate(r['start_date']),
            endDate: r['end_date'] == null ? null : _parseDate(r['end_date']),
            workingDayRule: r['working_day_rule'] as String,
            customEvery: r['custom_every'] as int?,
            customUnit: r['custom_unit'] as String?,
            active: (r['active'] as int) == 1,
            frozenThrough: r['frozen_through'] == null
                ? null
                : _parseDate(r['frozen_through']),
          ),
        )
        .toList(growable: false);

    final occurrences = db
        .select('SELECT * FROM payment_occurrences ORDER BY occurrence_date,id')
        .map(
          (r) => PaymentOccurrence(
            id: r['id'] as int,
            recurringPaymentId: r['recurring_payment_id'] as int?,
            date: _parseDate(r['occurrence_date']),
            name: r['name'] as String,
            amountCents: r['amount_cents'] as int,
            direction: r['direction'] as String?,
            category: (r['category'] as String?) ?? 'Other',
            iconKey: (r['icon_key'] as String?) ?? 'repeat',
          ),
        )
        .toList(growable: false);

    final oneOffs = db
        .select(
          'SELECT * FROM one_off_transactions ORDER BY transaction_date,id',
        )
        .map(
          (r) => OneOffTransaction(
            id: r['id'] as int,
            date: _parseDate(r['transaction_date']),
            name: r['name'] as String,
            amountCents: r['amount_cents'] as int,
            direction: r['direction'] as String?,
            category: (r['category'] as String?) ?? 'Other',
            iconKey: (r['icon_key'] as String?) ?? 'repeat',
            sourceType: (r['source_type'] as String?) ?? 'manual',
            accountId: r['account_id'] as int?,
            externalReference: r['external_reference'] as String?,
            matchState: (r['match_state'] as String?) ?? 'not_applicable',
            matchedRecurringPaymentId:
                r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null
                ? null
                : _parseDate(r['matched_scheduled_date']),
            providerStatus: (r['provider_status'] as String?) ?? 'booked',
            observedAt: _parseTimestamp(r['observed_at']),
            providerBookedAt: _parseTimestamp(r['provider_booked_at']),
            syncBatchId: r['sync_batch_id'] as int?,
          ),
        )
        .toList(growable: false);

    final anchors = db
        .select('SELECT * FROM balance_anchors ORDER BY anchor_date')
        .map(
          (r) => BalanceAnchor(
            id: r['id'] as int,
            date: _parseDate(r['anchor_date']),
            totalCents: r['total_cents'] as int,
            note: r['note'] as String?,
            sourceType: (r['source_type'] as String?) ?? 'manual',
            correctionCents: r['correction_cents'] as int?,
            sourceAccountId: r['source_account_id'] as int?,
            effectiveAt: _parseTimestamp(r['effective_at']),
            sourceSyncBatchId: r['source_sync_batch_id'] as int?,
          ),
        )
        .toList(growable: false);

    final accounts = db
        .select(
          'SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name',
        )
        .map(
          (r) => FinanceAccount(
            id: r['id'] as int,
            name: r['name'] as String,
            accountType: r['account_type'] as String,
            accountKind: (r['account_kind'] as String?) ?? 'cash',
            linkedDebtId: r['linked_debt_id'] as int?,
            active: (r['active'] as int) == 1,
            sourceType: (r['source_type'] as String?) ?? 'manual',
            providerKey: r['provider_key'] as String?,
            providerAccountRef: r['provider_account_ref'] as String?,
            connectionRef: r['connection_ref'] as String?,
          ),
        )
        .toList(growable: false);

    final balanceEntries = db
        .select('SELECT * FROM balance_account_entries ORDER BY anchor_date,id')
        .map(
          (r) => BalanceAccountEntry(
            id: r['id'] as int,
            accountId: r['account_id'] as int?,
            date: _parseDate(r['anchor_date']),
            accountType: r['account_type'] as String,
            accountName: r['account_name'] as String,
            accountKind: (r['account_kind'] as String?) ?? 'cash',
            amountCents: r['amount_cents'] as int,
            sourceType: (r['source_type'] as String?) ?? 'manual',
            sourceSyncBatchId: r['source_sync_batch_id'] as int?,
          ),
        )
        .toList(growable: false);

    final holidays = db
        .select('SELECT holiday_date FROM bank_holidays')
        .map((r) => _parseDate(r['holiday_date']))
        .toSet();

    final repaymentsByDebt = <int, List<DebtRepayment>>{};
    for (final row in db.select(
      'SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id',
    )) {
      final id = row['debt_id'] as int;
      repaymentsByDebt
          .putIfAbsent(id, () => <DebtRepayment>[])
          .add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row in db.select(
      'SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id',
    )) {
      final id = row['debt_id'] as int;
      changesByDebt
          .putIfAbsent(id, () => <DebtPaymentChange>[])
          .add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row in db.select(
      'SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id',
    )) {
      final id = row['debt_id'] as int;
      anchorsByDebt
          .putIfAbsent(id, () => <DebtBalanceAnchor>[])
          .add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db
        .select('SELECT * FROM debts ORDER BY id')
        .map((r) {
          final debtId = r['id'] as int;
          return Debt(
            id: debtId,
            name: r['name'] as String,
            originalBalanceCents: r['original_balance_cents'] as int,
            defaultPaymentCents: r['default_payment_cents'] as int,
            paymentFrequency: r['payment_frequency'] as String,
            paymentStartDate: _parseDate(r['payment_start_date']),
            customEvery: r['custom_every'] as int?,
            customUnit: r['custom_unit'] as String?,
            active: (r['active'] as int) == 1,
            repayments: List<DebtRepayment>.unmodifiable(
              repaymentsByDebt[debtId] ?? const <DebtRepayment>[],
            ),
            paymentChanges: List<DebtPaymentChange>.unmodifiable(
              changesByDebt[debtId] ?? const <DebtPaymentChange>[],
            ),
            balanceAnchors: List<DebtBalanceAnchor>.unmodifiable(
              anchorsByDebt[debtId] ?? const <DebtBalanceAnchor>[],
            ),
          );
        })
        .toList(growable: false);

    return FinancialSnapshot(
      recurring: List<RecurringPayment>.unmodifiable(recurring),
      paymentOccurrences: List<PaymentOccurrence>.unmodifiable(occurrences),
      oneOffs: List<OneOffTransaction>.unmodifiable(oneOffs),
      anchors: List<BalanceAnchor>.unmodifiable(anchors),
      accounts: List<FinanceAccount>.unmodifiable(accounts),
      balanceEntries: List<BalanceAccountEntry>.unmodifiable(balanceEntries),
      holidays: Set<DateTime>.unmodifiable(holidays),
      debts: List<Debt>.unmodifiable(debts),
    );
  }

  int get databaseSizeBytes {
    final file = File(path);
    return file.existsSync() ? file.lengthSync() : 0;
  }

  static List<String> _financialReferenceIssues(Database source) {
    final issues = <String>[];
    int orphanCount(String sql) =>
        (source.select(sql).single['n'] as int?) ?? 0;

    final orphanDebtRows =
        orphanCount(
          'SELECT COUNT(*) AS n FROM debt_repayments r '
          'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
        ) +
        orphanCount(
          'SELECT COUNT(*) AS n FROM debt_payment_changes c '
          'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
        ) +
        orphanCount(
          'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
          'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
        );
    if (orphanDebtRows != 0) {
      issues.add('$orphanDebtRows orphaned debt record(s)');
    }

    final orphanAccountEntries = orphanCount(
      'SELECT COUNT(*) AS n FROM balance_account_entries e '
      'LEFT JOIN balance_accounts a ON a.id=e.account_id '
      'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
    );
    if (orphanAccountEntries != 0) {
      issues.add('$orphanAccountEntries orphaned balance entry record(s)');
    }
    final orphanLinkedAccounts = orphanCount(
      'SELECT COUNT(*) AS n FROM balance_accounts a '
      'LEFT JOIN debts d ON d.id=a.linked_debt_id '
      'WHERE a.linked_debt_id IS NOT NULL AND d.id IS NULL',
    );
    if (orphanLinkedAccounts != 0) {
      issues.add('$orphanLinkedAccounts account(s) linked to missing debt');
    }
    return issues;
  }

  static List<String> _financialDomainIssues(Database source) {
    final issues = <String>[];
    int count(String sql) => (source.select(sql).single['n'] as int?) ?? 0;
    void add(String label, String sql) {
      final n = count(sql);
      if (n != 0) issues.add('$n $label');
    }

    add(
      'recurring payment(s) with unsupported frequency',
      "SELECT COUNT(*) AS n FROM recurring_payments "
          "WHERE frequency NOT IN ('weekly','every_2_weeks','every_4_weeks',"
          "'monthly','quarterly','yearly','custom')",
    );
    add(
      'recurring payment(s) with invalid working-day rule',
      "SELECT COUNT(*) AS n FROM recurring_payments "
          "WHERE working_day_rule NOT IN ('exact','next_working_day',"
          "'previous_working_day','first_working_day','last_working_day')",
    );
    add(
      'recurring payment(s) with invalid monthly due day',
      "SELECT COUNT(*) AS n FROM recurring_payments "
          "WHERE frequency='monthly' AND "
          "(due_day IS NULL OR typeof(due_day)<>'integer' OR due_day<1 OR due_day>31)",
    );
    add(
      'recurring payment(s) missing a non-monthly start date',
      "SELECT COUNT(*) AS n FROM recurring_payments "
          "WHERE frequency<>'monthly' AND "
          "(start_date IS NULL OR trim(start_date)='')",
    );
    add(
      'recurring payment(s) with invalid custom cadence',
      "SELECT COUNT(*) AS n FROM recurring_payments "
          "WHERE frequency='custom' AND "
          "(custom_every IS NULL OR typeof(custom_every)<>'integer' OR custom_every<=0 "
          "OR custom_unit NOT IN ('days','weeks','months'))",
    );
    add(
      'recurring payment(s) with invalid direction/sign',
      "SELECT COUNT(*) AS n FROM recurring_payments "
          "WHERE direction NOT IN ('in','out') OR amount_cents=0 OR "
          "(direction='in' AND amount_cents<0) OR "
          "(direction='out' AND amount_cents>0)",
    );
    add(
      'payment occurrence(s) with invalid direction/sign',
      "SELECT COUNT(*) AS n FROM payment_occurrences "
          "WHERE direction NOT IN ('in','out') OR amount_cents=0 OR "
          "(direction='in' AND amount_cents<0) OR "
          "(direction='out' AND amount_cents>0)",
    );
    add(
      'one-off transaction(s) with invalid direction/sign',
      "SELECT COUNT(*) AS n FROM one_off_transactions "
          "WHERE direction NOT IN ('in','out') OR amount_cents=0 OR "
          "(direction='in' AND amount_cents<0) OR "
          "(direction='out' AND amount_cents>0)",
    );
    add(
      'pending bank transaction(s) with invalid direction/sign',
      "SELECT COUNT(*) AS n FROM bank_pending_transactions "
          "WHERE direction NOT IN ('in','out') OR amount_cents=0 OR "
          "(direction='in' AND amount_cents<0) OR "
          "(direction='out' AND amount_cents>0)",
    );
    add(
      'recurring payment(s) with end date before start date',
      "SELECT COUNT(*) AS n FROM recurring_payments "
          "WHERE start_date IS NOT NULL AND end_date IS NOT NULL "
          "AND date(end_date)<date(start_date)",
    );

    add(
      'debt(s) with unsupported frequency',
      "SELECT COUNT(*) AS n FROM debts WHERE payment_frequency NOT IN "
          "('weekly','every_2_weeks','every_4_weeks','monthly','quarterly','yearly','custom')",
    );
    add(
      'debt(s) with invalid balances/default payment',
      "SELECT COUNT(*) AS n FROM debts WHERE "
          "typeof(original_balance_cents)<>'integer' OR original_balance_cents<=0 OR "
          "typeof(default_payment_cents)<>'integer' OR default_payment_cents<=0",
    );
    add(
      'debt(s) with invalid custom cadence',
      "SELECT COUNT(*) AS n FROM debts WHERE payment_frequency='custom' AND "
          "(custom_every IS NULL OR typeof(custom_every)<>'integer' OR custom_every<=0 "
          "OR custom_unit NOT IN ('days','weeks','months'))",
    );
    add(
      'debt repayment(s) with invalid amount',
      "SELECT COUNT(*) AS n FROM debt_repayments WHERE "
          "typeof(amount_cents)<>'integer' OR amount_cents<=0",
    );
    add(
      'debt payment change(s) with invalid amount',
      "SELECT COUNT(*) AS n FROM debt_payment_changes WHERE "
          "typeof(payment_cents)<>'integer' OR payment_cents<=0",
    );
    add(
      'debt balance anchor(s) with invalid balance',
      "SELECT COUNT(*) AS n FROM debt_balance_anchors WHERE "
          "typeof(balance_cents)<>'integer' OR balance_cents<0",
    );
    return issues;
  }

  Future<String> verifyIntegrityInBackground() {
    final databasePath = path;
    final key = encryptionHexKey;
    final actor = syncActorId;
    return Isolate.run<String>(() async {
      final isolated = await LocalDatabase.openAtPath(
        databasePath,
        encryptionHexKey: key,
        syncActorId: actor,
      );
      try {
        return isolated.verifyIntegrity();
      } finally {
        isolated.close();
      }
    });
  }

  String verifyIntegrity() {
    final messages = <String>[];
    for (final row in db.select('PRAGMA integrity_check')) {
      for (final key in row.keys) {
        messages.add('${row[key]}');
      }
    }
    final foreign = db.select('PRAGMA foreign_key_check');
    final sqliteOk =
        messages.length == 1 && messages.first.toLowerCase() == 'ok';
    final referenceIssues = _financialReferenceIssues(db);
    final domainIssues = _financialDomainIssues(db);
    if (sqliteOk &&
        foreign.isEmpty &&
        referenceIssues.isEmpty &&
        domainIssues.isEmpty) {
      return 'ok';
    }
    final details = <String>[];
    if (!sqliteOk) details.add('SQLite: ${messages.join('; ')}');
    if (foreign.isNotEmpty)
      details.add('Foreign-key issues: ${foreign.length}');
    if (referenceIssues.isNotEmpty) {
      details.add('Financial references: ${referenceIssues.join('; ')}');
    }
    if (domainIssues.isNotEmpty) {
      details.add('Financial domain: ${domainIssues.join('; ')}');
    }
    return details.join(' • ');
  }

  void _clearFinancialDataRows() {
    db.execute('DELETE FROM debt_repayments');
    db.execute('DELETE FROM debt_payment_changes');
    db.execute('DELETE FROM debt_balance_anchors');
    db.execute('DELETE FROM debts');
    db.execute('DELETE FROM payment_occurrences');
    db.execute('DELETE FROM bank_pending_transactions');
    db.execute('DELETE FROM bank_sync_batches');
    db.execute('DELETE FROM bank_connection_states');
    db.execute('DELETE FROM balance_reconciliations');
    db.execute('DELETE FROM balance_account_entries');
    db.execute('DELETE FROM balance_accounts');
    db.execute('DELETE FROM balance_anchors');
    db.execute('DELETE FROM one_off_transactions');
    db.execute('DELETE FROM recurring_payments');
    db.execute('DELETE FROM bank_holidays');
    db.execute('UPDATE settings SET imported_from_excel=0 WHERE id=1');
  }

  void clearFinancialData() {
    db.execute('BEGIN IMMEDIATE');
    try {
      _clearFinancialDataRows();
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  T replaceFinancialDataAtomically<T>(T Function() writer) {
    final previousSnapshot = _financialSnapshot;
    db.execute('BEGIN IMMEDIATE');
    try {
      _beginSyncWriteGroup();
      _clearFinancialDataRows();
      final result = writer();
      final replacementSnapshot = _validatedFinancialSnapshot('Imported');
      _endSyncWriteGroup();
      db.execute('COMMIT');
      _financialSnapshot = replacementSnapshot;
      return result;
    } catch (_) {
      db.execute('ROLLBACK');
      _financialSnapshot = previousSnapshot;
      rethrow;
    }
  }

  FinancialSnapshot _validatedFinancialSnapshot(String sourceName) {
    final health = verifyIntegrity();
    if (health != 'ok') {
      throw FormatException('$sourceName financial validation failed: $health');
    }
    try {
      return _loadFinancialSnapshot();
    } catch (_) {
      throw FormatException('$sourceName financial records could not be read.');
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() =>
      financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) => financialSnapshot.anchors.any(
    (anchor) =>
        anchor.date.year == date.year &&
        anchor.date.month == date.month &&
        anchor.date.day == date.day,
  );

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly = true}) => activeOnly
      ? financialSnapshot.activeAccounts
      : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute(
      'INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [
        account.name,
        account.accountType,
        account.accountKind,
        account.linkedDebtId,
        account.active ? 1 : 0,
        account.sourceType,
        account.providerKey,
        account.providerAccountRef,
        account.connectionRef,
      ],
    );
    final id = db.lastInsertRowId;
    _auditFinancialMutation('insert', 'balance_account', account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if (account.id == null)
      throw ArgumentError('Account id is required for update');
    db.execute(
      'UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [
        account.name,
        account.accountType,
        account.accountKind,
        account.linkedDebtId,
        account.active ? 1 : 0,
        account.sourceType,
        account.providerKey,
        account.providerAccountRef,
        account.connectionRef,
        account.id,
      ],
    );
    _auditFinancialMutation('update', 'balance_account', account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute(
      'UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',
      [id],
    );
    _auditFinancialMutation('archive', 'balance_account', id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(
    date,
  ).where((e) => !e.isLiability).fold<int>(0, (sum, e) => sum + e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e) => e.isLiability)
      .fold<int>(0, (sum, e) => sum + e.amountCents.abs());

  int netPositionForDate(DateTime date) =>
      availableCashForDate(date) - liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  int? _tombstonedIntegerLocalId({
    required String entityType,
    required String predicateSql,
    required List<Object?> arguments,
  }) {
    final rows = db.select(
      'SELECT CAST(m.local_key AS INTEGER) AS local_id '
              'FROM sync_metadata m '
              'JOIN sync_change_journal j '
              'ON j.entity_uid=m.uid AND j.entity_revision=m.revision '
              "WHERE m.entity_type=? AND m.deleted=1 AND j.operation='delete' "
              'AND (' +
          predicateSql +
          ') '
              'ORDER BY j.id DESC LIMIT 1',
      [entityType, ...arguments],
    );
    if (rows.isEmpty) return null;
    return rows.single['local_id'] as int?;
  }

  int? _resurrectionIdForBalanceAnchor(String dateKey) {
    final current = db.select(
      'SELECT id FROM balance_anchors WHERE anchor_date=?',
      [dateKey],
    );
    if (current.isNotEmpty) return null;
    return _tombstonedIntegerLocalId(
      entityType: 'balance_anchor',
      predicateSql: r"json_extract(j.payload_json,'$.anchor_date')=?",
      arguments: [dateKey],
    );
  }

  int? _resurrectionIdForDebtPaymentChange(int debtId, String dateKey) {
    final current = db.select(
      'SELECT id FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',
      [debtId, dateKey],
    );
    if (current.isNotEmpty) return null;
    return _tombstonedIntegerLocalId(
      entityType: 'debt_payment_change',
      predicateSql:
          r"json_extract(j.payload_json,'$.debt_id')=? AND "
          r"json_extract(j.payload_json,'$.effective_date')=?",
      arguments: [debtId, dateKey],
    );
  }

  int? _resurrectionIdForDebtBalanceAnchor(int debtId, String dateKey) {
    final current = db.select(
      'SELECT id FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',
      [debtId, dateKey],
    );
    if (current.isNotEmpty) return null;
    return _tombstonedIntegerLocalId(
      entityType: 'debt_balance_anchor',
      predicateSql:
          r"json_extract(j.payload_json,'$.debt_id')=? AND "
          r"json_extract(j.payload_json,'$.anchor_date')=?",
      arguments: [debtId, dateKey],
    );
  }

  void _upsertDebtBalanceAnchorRow(
    int debtId,
    DateTime date,
    int balanceCents, {
    String? note,
  }) {
    final dateKey = _date(date);
    final resurrectionId = _resurrectionIdForDebtBalanceAnchor(debtId, dateKey);
    db.execute(
      'INSERT INTO debt_balance_anchors('
      'id,debt_id,anchor_date,balance_cents,note'
      ') VALUES(?,?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [resurrectionId, debtId, dateKey, balanceCents, note],
    );
  }

  void addAnchor(BalanceAnchor a) {
    final dateKey = _date(a.date);
    final resurrectionId = _resurrectionIdForBalanceAnchor(dateKey);
    db.execute(
      'INSERT INTO balance_anchors('
      'id,anchor_date,total_cents,note,source_type,correction_cents,'
      'source_account_id,effective_at,source_sync_batch_id'
      ') VALUES(?,?,?,?,?,?,?,?,?) '
      'ON CONFLICT(anchor_date) DO UPDATE SET '
      'total_cents=excluded.total_cents,'
      'note=excluded.note,'
      'source_type=excluded.source_type,'
      'correction_cents=excluded.correction_cents,'
      'source_account_id=excluded.source_account_id,'
      'effective_at=excluded.effective_at,'
      'source_sync_batch_id=excluded.source_sync_batch_id',
      [
        resurrectionId,
        dateKey,
        a.totalCents,
        a.note,
        a.sourceType,
        a.correctionCents,
        a.sourceAccountId,
        _timestamp(a.effectiveAt),
        a.sourceSyncBatchId,
      ],
    );
    _auditFinancialMutation('update', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?', [
      _date(date),
    ]);
    db.execute(
      "DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",
      [_date(date)],
    );
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?', [
      _date(date),
    ]);
  }

  void _writeBalanceCheckRows(
    DateTime date,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
    String sourceType = 'manual',
    int? correctionCents,
    int? sourceAccountId,
    int? sourceSyncBatchId,
    DateTime? effectiveAt,
  }) {
    final availableCash =
        legacyTotalCents ??
        entries
            .where((e) => !e.isLiability)
            .fold<int>(0, (sum, e) => sum + e.amountCents);
    final accountMap = <int, FinanceAccount>{
      for (final a in balanceAccounts(activeOnly: false))
        if (a.id != null) a.id!: a,
    };
    final dateKey = _date(date);
    final anchorResurrectionId = _resurrectionIdForBalanceAnchor(dateKey);
    db.execute(
      'INSERT INTO balance_anchors('
      'id,anchor_date,total_cents,note,source_type,correction_cents,'
      'source_account_id,effective_at,source_sync_batch_id'
      ') VALUES(?,?,?,?,?,?,?,?,?) '
      'ON CONFLICT(anchor_date) DO UPDATE SET '
      'total_cents=excluded.total_cents,'
      'note=excluded.note,'
      'source_type=excluded.source_type,'
      'correction_cents=excluded.correction_cents,'
      'source_account_id=excluded.source_account_id,'
      'effective_at=excluded.effective_at,'
      'source_sync_batch_id=excluded.source_sync_batch_id',
      [
        anchorResurrectionId,
        dateKey,
        availableCash,
        sourceType == 'bank'
            ? 'Bank balance correction'
            : 'Available cash balance',
        sourceType,
        correctionCents,
        sourceAccountId,
        _timestamp(effectiveAt),
        sourceSyncBatchId,
      ],
    );
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?', [
      _date(date),
    ]);
    final linkedDebtIds = <int>{};
    for (final e in entries) {
      final entrySourceType = sourceType == 'manual'
          ? e.sourceType
          : sourceType;
      final entrySyncBatchId = sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute(
        'INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [
          e.accountId,
          _date(date),
          e.accountType,
          e.accountName,
          e.accountKind,
          e.amountCents,
          entrySourceType,
          entrySyncBatchId,
        ],
      );
      final account = e.accountId == null ? null : accountMap[e.accountId!];
      if (account?.isLiability == true && account?.linkedDebtId != null) {
        final debtId = account!.linkedDebtId!;
        linkedDebtIds.add(debtId);
        _upsertDebtBalanceAnchorRow(
          debtId,
          date,
          e.amountCents.abs(),
          note: 'Linked account balance check',
        );
      }
    }
    if (linkedDebtIds.isEmpty) {
      db.execute(
        "DELETE FROM debt_balance_anchors "
        "WHERE anchor_date=? AND note='Linked account balance check'",
        [_date(date)],
      );
    } else {
      final marks = List.filled(linkedDebtIds.length, '?').join(',');
      db.execute(
        "DELETE FROM debt_balance_anchors "
        "WHERE anchor_date=? AND note='Linked account balance check' "
        "AND debt_id NOT IN ($marks)",
        [_date(date), ...linkedDebtIds],
      );
    }
  }

  static const Map<String, String> _syncTables = <String, String>{
    'recurring_payment': 'recurring_payments',
    'payment_occurrence': 'payment_occurrences',
    'one_off': 'one_off_transactions',
    'balance_anchor': 'balance_anchors',
    'balance_account': 'balance_accounts',
    'balance_entry': 'balance_account_entries',
    'balance_reconciliation': 'balance_reconciliations',
    'debt': 'debts',
    'debt_repayment': 'debt_repayments',
    'debt_payment_change': 'debt_payment_changes',
    'debt_balance_anchor': 'debt_balance_anchors',
    'bank_holiday': 'bank_holidays',
  };

  static const Map<String, String> _syncKeyColumns = <String, String>{
    'recurring_payment': 'id',
    'payment_occurrence': 'id',
    'one_off': 'id',
    'balance_anchor': 'id',
    'balance_account': 'id',
    'balance_entry': 'id',
    'balance_reconciliation': 'id',
    'debt': 'id',
    'debt_repayment': 'id',
    'debt_payment_change': 'id',
    'debt_balance_anchor': 'id',
    'bank_holiday': 'holiday_date',
  };

  static const Map<String, Map<String, String>>
  _syncRelationships = <String, Map<String, String>>{
    'payment_occurrence': <String, String>{
      'recurring_payment_id': 'recurring_payment',
    },
    'one_off': <String, String>{
      'account_id': 'balance_account',
      'matched_recurring_payment_id': 'recurring_payment',
    },
    'balance_anchor': <String, String>{'source_account_id': 'balance_account'},
    'balance_account': <String, String>{'linked_debt_id': 'debt'},
    'balance_entry': <String, String>{'account_id': 'balance_account'},
    'balance_reconciliation': <String, String>{'account_id': 'balance_account'},
    'debt_repayment': <String, String>{'debt_id': 'debt'},
    'debt_payment_change': <String, String>{'debt_id': 'debt'},
    'debt_balance_anchor': <String, String>{'debt_id': 'debt'},
  };

  void saveBalanceCheck(
    DateTime date,
    List<BalanceAccountEntry> entries, {
    String sourceType = 'manual',
    int? correctionCents,
    int? sourceAccountId,
    int? sourceSyncBatchId,
    DateTime? effectiveAt,
  }) {
    db.execute('BEGIN');
    try {
      _beginSyncWriteGroup();
      _writeBalanceCheckRows(
        date,
        entries,
        sourceType: sourceType,
        correctionCents: correctionCents,
        sourceAccountId: sourceAccountId,
        sourceSyncBatchId: sourceSyncBatchId,
        effectiveAt: effectiveAt,
      );
      _endSyncWriteGroup();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _auditFinancialMutation('insert', 'balance_check', _date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    final oldKey = _date(oldDate);
    final newKey = _date(newDate);
    db.execute('BEGIN IMMEDIATE');
    try {
      _beginSyncWriteGroup();
      if (oldKey != newKey) {
        final destination = db.select(
          'SELECT id FROM balance_anchors WHERE anchor_date=?',
          [newKey],
        );
        if (destination.isNotEmpty) {
          throw StateError(
            'A balance check already exists on the selected date.',
          );
        }
        db.execute(
          'UPDATE balance_anchors SET anchor_date=? WHERE anchor_date=?',
          [newKey, oldKey],
        );
        db.execute(
          'UPDATE balance_account_entries SET anchor_date=? '
          'WHERE anchor_date=?',
          [newKey, oldKey],
        );
        db.execute(
          "UPDATE debt_balance_anchors SET anchor_date=? "
          "WHERE anchor_date=? AND note='Linked account balance check'",
          [newKey, oldKey],
        );
      }
      _writeBalanceCheckRows(
        newDate,
        entries,
        legacyTotalCents: legacyTotalCents,
      );
      _endSyncWriteGroup();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _auditFinancialMutation('update', 'balance_check', '$oldKey -> $newKey');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _beginSyncWriteGroup();
      _deleteBalanceCheckRows(date);
      _endSyncWriteGroup();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _auditFinancialMutation('delete', 'balance_check', _date(date));
  }

  int addOneOff(OneOffTransaction t) {
    validatePaymentAmountDirection(t.amountCents, t.direction);
    db.execute(
      'INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        _date(t.date),
        t.name,
        t.amountCents,
        t.direction,
        t.category,
        t.iconKey,
        t.sourceType,
        t.accountId,
        t.externalReference,
        t.matchState,
        t.matchedRecurringPaymentId,
        t.matchedScheduledDate == null ? null : _date(t.matchedScheduledDate!),
        t.providerStatus,
        _timestamp(t.observedAt),
        _timestamp(t.providerBookedAt),
        t.syncBatchId,
      ],
    );
    final id = db.lastInsertRowId;
    _auditFinancialMutation('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if (t.id == null)
      throw ArgumentError('One-off transaction id is required for update');
    validatePaymentAmountDirection(t.amountCents, t.direction);
    db.execute(
      'UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [
        _date(t.date),
        t.name,
        t.amountCents,
        t.direction,
        t.category,
        t.iconKey,
        t.sourceType,
        t.accountId,
        t.externalReference,
        t.matchState,
        t.matchedRecurringPaymentId,
        t.matchedScheduledDate == null ? null : _date(t.matchedScheduledDate!),
        t.providerStatus,
        _timestamp(t.observedAt),
        _timestamp(t.providerBookedAt),
        t.syncBatchId,
        t.id,
      ],
    );
    _auditFinancialMutation('update', 'one_off', t.name);
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?', [id]);
    _auditFinancialMutation('delete', 'one_off', id.toString());
  }

  static void _applyRecoveryBackupProfile(Database database) {
    database.execute("PRAGMA cipher='$recoveryBackupCipher'");
    database.execute('PRAGMA legacy=$recoveryBackupLegacyMode');
    database.execute('PRAGMA kdf_iter=$recoveryBackupKdfIterations');
    database.execute(
      'PRAGMA plaintext_header_size=$recoveryBackupPlaintextHeaderSize',
    );
    database.execute('PRAGMA hmac_check=1');
  }

  static void _validateRecoveryBackupProfileMetadata(Database source) {
    final metadataTables = source.select(
      "SELECT name FROM sqlite_master "
      "WHERE type='table' AND name='recovery_backup_metadata'",
    );
    if (metadataTables.isEmpty) return;

    final rows = source.select(
      'SELECT profile_version,cipher,kdf_iter,legacy_mode,'
      'plaintext_header_size FROM recovery_backup_metadata WHERE id=1',
    );
    if (rows.length != 1) {
      throw const FormatException(
        'Recovery Backup encryption profile metadata is incomplete.',
      );
    }
    final row = rows.single;
    final valid =
        row['profile_version'] == recoveryBackupProfileVersion &&
        row['cipher'] == recoveryBackupCipher &&
        row['kdf_iter'] == recoveryBackupKdfIterations &&
        row['legacy_mode'] == recoveryBackupLegacyMode &&
        row['plaintext_header_size'] == recoveryBackupPlaintextHeaderSize;
    if (!valid) {
      throw const FormatException(
        'This Recovery Backup uses an unsupported encryption profile.',
      );
    }
  }

  static void _validateCreatedRecoveryBackupManifest(Database source) {
    final columns = source
        .select('PRAGMA table_info(recovery_backup_metadata)')
        .map((row) => row['name'].toString())
        .toSet();
    const requiredColumns = <String>{
      'manifest_version',
      'app_version',
      'build_code',
      'package_id',
      'schema_version',
      'excludes_pin_verifier',
      'excludes_live_banking',
    };
    if (!columns.containsAll(requiredColumns)) {
      throw const FormatException(
        'New Recovery Backup manifest metadata is incomplete.',
      );
    }

    final row = source
        .select(
          'SELECT manifest_version,app_version,build_code,package_id,'
          'schema_version,excludes_pin_verifier,excludes_live_banking '
          'FROM recovery_backup_metadata WHERE id=1',
        )
        .single;
    final valid =
        row['manifest_version'] == recoveryBackupManifestVersion &&
        row['app_version'] == appDisplayVersion &&
        row['build_code'] == appBuildCode &&
        row['package_id'] == androidPackageId &&
        row['schema_version'] == currentDatabaseSchemaVersion &&
        row['excludes_pin_verifier'] == 1 &&
        row['excludes_live_banking'] == 1;
    if (!valid) {
      throw const FormatException(
        'New Recovery Backup manifest does not match this build.',
      );
    }
  }

  // Financial writers invalidate explicitly; preferences and security events
  // may be audited without discarding immutable financial records.
  void _auditFinancialMutation(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    _audit(action, entity, details);
  }

  void _audit(String action, String entity, String details) {
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails = entity == 'setting'
        ? details
        : dateOnly.hasMatch(details)
        ? details
        : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action, entity, safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  List<Map<String, Object?>> recentAudit({int limit = 100}) => db
      .select(
        'SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',
        [limit],
      )
      .map((r) => Map<String, Object?>.from(r))
      .toList();

  void close() => db.dispose();
}

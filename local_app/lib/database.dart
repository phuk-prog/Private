import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'app/app_metadata.dart';
import 'data/financial_snapshot.dart';
import 'models.dart';

String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime _parseDate(Object? v) => DateTime.parse(v.toString());
DateTime? _parseTimestamp(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());
String? _timestamp(DateTime? value) => value?.toUtc().toIso8601String();

class LocalDatabase {
  final Database db;
  final String path;
  final String? encryptionHexKey;
  FinancialSnapshot? _financialSnapshot;

  LocalDatabase._(this.db, this.path, this.encryptionHexKey);

  static Future<String> defaultPath() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return '${dir.path}${Platform.pathSeparator}money_calendar.sqlite';
  }

  static Future<bool> defaultDatabaseExists() async {
    final file=File(await defaultPath());
    return await file.exists() && await file.length()>0;
  }

  static Future<LocalDatabase> open({String? encryptionHexKey}) async {
    return openAtPath(
      await defaultPath(),
      encryptionHexKey:encryptionHexKey,
    );
  }


  static Future<LocalDatabase> openAtPath(
    String path, {
    String? encryptionHexKey,
  }) async {
    final source = File(path);
    await source.parent.create(recursive: true);
    final hadDatabase = await source.exists() && await source.length() > 0;
    final rollback = File(
      '${source.parent.path}${Platform.pathSeparator}money_calendar.pre_migration.sqlite',
    );

    Database? opened;
    var migrationBackupCreated = false;
    try {
      opened = sqlite3.open(path);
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

      opened.execute('PRAGMA foreign_keys = ON');
      final store = LocalDatabase._(opened, path, encryptionHexKey);
      final version = store.schemaVersion;

      if (!hadDatabase) {
        store._createCurrentSchema();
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
        if (await rollback.exists()) await rollback.delete();
        await source.copy(rollback.path);
        migrationBackupCreated = true;
        store._migrateFrom(version);
      }

      store.refreshFinancialSnapshot();
      return store;
    } catch (_) {
      try {
        opened?.close();
      } catch (_) {}
      if (migrationBackupCreated && await rollback.exists()) {
        try {
          await rollback.copy(path);
        } catch (_) {}
      }
      rethrow;
    }
  }

  int get schemaVersion =>
      (db.select('PRAGMA user_version').first['user_version'] as int?) ?? 0;

  void _createCurrentSchema() {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('''
        CREATE TABLE settings (
          id INTEGER PRIMARY KEY CHECK(id=1),
          low_balance_threshold_cents INTEGER NOT NULL DEFAULT 10000,
          bank_balance_correction_threshold_cents INTEGER NOT NULL DEFAULT 1,
          imported_from_excel INTEGER NOT NULL DEFAULT 0,
          pin_hash TEXT,
          pin_salt TEXT,
          pin_enabled INTEGER NOT NULL DEFAULT 0,
          lock_timeout_seconds INTEGER NOT NULL DEFAULT 0,
          screen_privacy_enabled INTEGER NOT NULL DEFAULT 0,
          currency_symbol TEXT NOT NULL DEFAULT '£',
          currency_code TEXT NOT NULL DEFAULT 'GBP',
          date_format TEXT NOT NULL DEFAULT 'DD/MM/YYYY',
          region TEXT NOT NULL DEFAULT 'england_wales',
          layout_style INTEGER NOT NULL DEFAULT 0,
          theme_mode TEXT NOT NULL DEFAULT 'dark',
          brightness_level INTEGER NOT NULL DEFAULT 1,
          text_size TEXT NOT NULL DEFAULT 'normal',
          layout_density TEXT NOT NULL DEFAULT 'comfortable',
          accent_color TEXT NOT NULL DEFAULT 'teal',
          high_contrast INTEGER NOT NULL DEFAULT 0,
          reduce_animation INTEGER NOT NULL DEFAULT 0,
          update_channel TEXT NOT NULL DEFAULT 'stable',
          backup_reminder_days INTEGER NOT NULL DEFAULT 30,
          automatic_backup_days INTEGER NOT NULL DEFAULT 0,
          last_backup_at TEXT,
          last_automatic_backup_at TEXT,
          last_successful_startup TEXT,
          last_sync_at TEXT,
          last_sync_device TEXT,
          onboarding_complete INTEGER NOT NULL DEFAULT 0
        );
        INSERT INTO settings(id) VALUES(1);

        CREATE TABLE recurring_payments (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          direction TEXT NOT NULL DEFAULT 'out',
          category TEXT NOT NULL DEFAULT 'Other',
          icon_key TEXT NOT NULL DEFAULT 'repeat',
          frequency TEXT NOT NULL,
          due_day INTEGER,
          start_date TEXT,
          end_date TEXT,
          working_day_rule TEXT NOT NULL DEFAULT 'exact',
          custom_every INTEGER,
          custom_unit TEXT,
          active INTEGER NOT NULL DEFAULT 1,
          frozen_through TEXT
        );

        CREATE TABLE payment_occurrences (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          recurring_payment_id INTEGER,
          occurrence_date TEXT NOT NULL,
          name TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          direction TEXT NOT NULL,
          category TEXT NOT NULL DEFAULT 'Other',
          icon_key TEXT NOT NULL DEFAULT 'repeat',
          UNIQUE(recurring_payment_id, occurrence_date)
        );

        CREATE TABLE one_off_transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          transaction_date TEXT NOT NULL,
          name TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          direction TEXT NOT NULL DEFAULT 'out',
          category TEXT NOT NULL DEFAULT 'Other',
          icon_key TEXT NOT NULL DEFAULT 'repeat',
          source_type TEXT NOT NULL DEFAULT 'manual',
          account_id INTEGER,
          external_reference TEXT,
          match_state TEXT NOT NULL DEFAULT 'not_applicable',
          matched_recurring_payment_id INTEGER,
          matched_scheduled_date TEXT,
          provider_status TEXT NOT NULL DEFAULT 'booked',
          observed_at TEXT,
          provider_booked_at TEXT,
          sync_batch_id INTEGER
        );

        CREATE TABLE balance_anchors (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          anchor_date TEXT NOT NULL UNIQUE,
          total_cents INTEGER NOT NULL,
          note TEXT,
          source_type TEXT NOT NULL DEFAULT 'manual',
          correction_cents INTEGER,
          source_account_id INTEGER,
          effective_at TEXT,
          source_sync_batch_id INTEGER
        );

        CREATE TABLE balance_accounts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          account_type TEXT NOT NULL,
          account_kind TEXT NOT NULL DEFAULT 'cash',
          linked_debt_id INTEGER,
          active INTEGER NOT NULL DEFAULT 1,
          source_type TEXT NOT NULL DEFAULT 'manual',
          provider_key TEXT,
          provider_account_ref TEXT,
          connection_ref TEXT
        );

        CREATE TABLE balance_account_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          account_id INTEGER,
          anchor_date TEXT NOT NULL,
          account_type TEXT NOT NULL,
          account_name TEXT NOT NULL,
          account_kind TEXT NOT NULL DEFAULT 'cash',
          amount_cents INTEGER NOT NULL,
          source_type TEXT NOT NULL DEFAULT 'manual',
          source_sync_batch_id INTEGER
        );

        CREATE TABLE balance_reconciliations (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          reconciliation_date TEXT NOT NULL,
          account_id INTEGER,
          account_kind TEXT NOT NULL,
          calculated_cents INTEGER NOT NULL,
          reported_cents INTEGER NOT NULL,
          correction_cents INTEGER NOT NULL,
          source_type TEXT NOT NULL DEFAULT 'bank',
          applied INTEGER NOT NULL DEFAULT 1,
          note TEXT,
          effective_at TEXT,
          observed_at TEXT,
          sync_batch_id INTEGER,
          balance_type TEXT,
          provider_key TEXT,
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );

        CREATE TABLE bank_sync_batches (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          provider_key TEXT NOT NULL,
          connection_ref TEXT NOT NULL,
          started_at TEXT NOT NULL,
          completed_at TEXT,
          status TEXT NOT NULL DEFAULT 'running',
          retry_count INTEGER NOT NULL DEFAULT 0,
          next_retry_at TEXT,
          error_code TEXT
        );

        CREATE TABLE bank_connection_states (
          connection_ref TEXT PRIMARY KEY,
          provider_key TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'active',
          consent_expires_at TEXT,
          last_successful_sync_at TEXT,
          next_retry_at TEXT,
          failure_count INTEGER NOT NULL DEFAULT 0,
          last_error_code TEXT,
          disconnected_at TEXT
        );

        CREATE TABLE bank_pending_transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          account_id INTEGER NOT NULL,
          external_reference TEXT NOT NULL,
          transaction_date TEXT NOT NULL,
          name TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          direction TEXT NOT NULL,
          category TEXT NOT NULL DEFAULT 'Other',
          icon_key TEXT NOT NULL DEFAULT 'repeat',
          observed_at TEXT NOT NULL,
          provider_updated_at TEXT,
          sync_batch_id INTEGER,
          provider_status TEXT NOT NULL DEFAULT 'pending',
          UNIQUE(account_id,external_reference)
        );

        CREATE TABLE debts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          original_balance_cents INTEGER NOT NULL,
          default_payment_cents INTEGER NOT NULL DEFAULT 0,
          payment_frequency TEXT NOT NULL DEFAULT 'monthly',
          payment_start_date TEXT NOT NULL,
          custom_every INTEGER,
          custom_unit TEXT,
          active INTEGER NOT NULL DEFAULT 1
        );

        CREATE TABLE debt_repayments (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          debt_id INTEGER NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
          payment_date TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          status TEXT NOT NULL DEFAULT 'recorded'
        );

        CREATE TABLE debt_payment_changes (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          debt_id INTEGER NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
          effective_date TEXT NOT NULL,
          payment_cents INTEGER NOT NULL,
          UNIQUE(debt_id,effective_date)
        );

        CREATE TABLE debt_balance_anchors (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          debt_id INTEGER NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
          anchor_date TEXT NOT NULL,
          balance_cents INTEGER NOT NULL,
          note TEXT,
          UNIQUE(debt_id,anchor_date)
        );

        CREATE TABLE bank_holidays (
          holiday_date TEXT PRIMARY KEY,
          name TEXT NOT NULL
        );

        CREATE TABLE sync_metadata (
          entity_type TEXT NOT NULL,
          local_key TEXT NOT NULL,
          uid TEXT NOT NULL UNIQUE,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          revision INTEGER NOT NULL DEFAULT 1,
          deleted INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(entity_type,local_key)
        );

        CREATE TABLE audit_log (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          action TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          details TEXT
        );

        CREATE INDEX idx_recurring_active_name
          ON recurring_payments(active,name);
        CREATE INDEX idx_payment_occurrence_date
          ON payment_occurrences(occurrence_date);
        CREATE INDEX idx_one_off_date
          ON one_off_transactions(transaction_date);
        CREATE UNIQUE INDEX idx_bank_transaction_external
          ON one_off_transactions(account_id,external_reference)
          WHERE source_type='bank' AND external_reference IS NOT NULL;
        CREATE INDEX idx_balance_reconciliation_date
          ON balance_reconciliations(reconciliation_date);
        CREATE INDEX idx_bank_pending_account
          ON bank_pending_transactions(account_id,transaction_date);
        CREATE INDEX idx_bank_sync_connection
          ON bank_sync_batches(connection_ref,started_at);
        CREATE INDEX idx_anchor_date
          ON balance_anchors(anchor_date);
        CREATE INDEX idx_account_anchor_date
          ON balance_account_entries(anchor_date);
        CREATE INDEX idx_balance_accounts_active
          ON balance_accounts(active,name);
        CREATE INDEX idx_balance_entry_account
          ON balance_account_entries(account_id,anchor_date);
        CREATE UNIQUE INDEX idx_balance_accounts_linked_debt
          ON balance_accounts(linked_debt_id)
          WHERE linked_debt_id IS NOT NULL AND active=1;
        CREATE INDEX idx_debt_active ON debts(active);
        CREATE INDEX idx_debt_payment_date ON debt_repayments(payment_date);
        CREATE INDEX idx_debt_change_date ON debt_payment_changes(effective_date);
        CREATE INDEX idx_debt_anchor_date ON debt_balance_anchors(anchor_date);
      ''');

      for (final spec in const <(String, String, String)>[
        ('recurring_payments','recurring_payment','id'),
        ('payment_occurrences','payment_occurrence','id'),
        ('one_off_transactions','one_off','id'),
        ('balance_anchors','balance_anchor','id'),
        ('balance_accounts','balance_account','id'),
        ('balance_account_entries','balance_entry','id'),
        ('balance_reconciliations','balance_reconciliation','id'),
        ('debts','debt','id'),
        ('debt_repayments','debt_repayment','id'),
        ('debt_payment_changes','debt_payment_change','id'),
        ('debt_balance_anchors','debt_balance_anchor','id'),
        ('bank_holidays','bank_holiday','holiday_date'),
      ]) {
        _createSyncTriggers(spec.$1, spec.$2, spec.$3);
      }

      db.execute('PRAGMA user_version = $currentDatabaseSchemaVersion');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _createSyncTriggers(
    String table,
    String entityType,
    String keyColumn,
  ) {
    final keyNew = 'CAST(NEW.$keyColumn AS TEXT)';
    final keyOld = 'CAST(OLD.$keyColumn AS TEXT)';
    db.execute('''
      CREATE TRIGGER sync_${table}_insert AFTER INSERT ON $table
      BEGIN
        INSERT OR IGNORE INTO sync_metadata(
          entity_type,local_key,uid,created_at,updated_at,revision,deleted
        ) VALUES(
          '$entityType',$keyNew,lower(hex(randomblob(16))),
          strftime('%Y-%m-%dT%H:%M:%fZ','now'),
          strftime('%Y-%m-%dT%H:%M:%fZ','now'),1,0
        );
      END;
    ''');
    db.execute('''
      CREATE TRIGGER sync_${table}_update AFTER UPDATE ON $table
      BEGIN
        UPDATE sync_metadata
        SET updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now'),
            revision=revision+1,
            deleted=0
        WHERE entity_type='$entityType' AND local_key=$keyNew;
      END;
    ''');
    db.execute('''
      CREATE TRIGGER sync_${table}_delete AFTER DELETE ON $table
      BEGIN
        UPDATE sync_metadata
        SET updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now'),
            revision=revision+1,
            deleted=1
        WHERE entity_type='$entityType' AND local_key=$keyOld;
      END;
    ''');
  }

  void _migrateV1ToV2() {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('ALTER TABLE settings ADD COLUMN bank_balance_correction_threshold_cents INTEGER NOT NULL DEFAULT 1');
      db.execute("ALTER TABLE one_off_transactions ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'");
      db.execute('ALTER TABLE one_off_transactions ADD COLUMN account_id INTEGER');
      db.execute('ALTER TABLE one_off_transactions ADD COLUMN external_reference TEXT');
      db.execute("ALTER TABLE one_off_transactions ADD COLUMN match_state TEXT NOT NULL DEFAULT 'not_applicable'");
      db.execute('ALTER TABLE one_off_transactions ADD COLUMN matched_recurring_payment_id INTEGER');
      db.execute('ALTER TABLE one_off_transactions ADD COLUMN matched_scheduled_date TEXT');
      db.execute("ALTER TABLE balance_anchors ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'");
      db.execute('ALTER TABLE balance_anchors ADD COLUMN correction_cents INTEGER');
      db.execute('ALTER TABLE balance_anchors ADD COLUMN source_account_id INTEGER');
      db.execute("ALTER TABLE balance_accounts ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'");
      db.execute('ALTER TABLE balance_accounts ADD COLUMN provider_key TEXT');
      db.execute('ALTER TABLE balance_accounts ADD COLUMN provider_account_ref TEXT');
      db.execute('ALTER TABLE balance_accounts ADD COLUMN connection_ref TEXT');
      db.execute('''CREATE TABLE balance_reconciliations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        reconciliation_date TEXT NOT NULL,
        account_id INTEGER,
        account_kind TEXT NOT NULL,
        calculated_cents INTEGER NOT NULL,
        reported_cents INTEGER NOT NULL,
        correction_cents INTEGER NOT NULL,
        source_type TEXT NOT NULL DEFAULT 'bank',
        applied INTEGER NOT NULL DEFAULT 1,
        note TEXT,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      )''');
      db.execute("CREATE UNIQUE INDEX idx_bank_transaction_external ON one_off_transactions(account_id,external_reference) WHERE source_type='bank' AND external_reference IS NOT NULL");
      db.execute('CREATE INDEX idx_balance_reconciliation_date ON balance_reconciliations(reconciliation_date)');
      _createSyncTriggers('balance_reconciliations','balance_reconciliation','id');
      db.execute('PRAGMA user_version = 2');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateV2ToV3() {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute("ALTER TABLE one_off_transactions ADD COLUMN provider_status TEXT NOT NULL DEFAULT 'booked'");
      db.execute('ALTER TABLE one_off_transactions ADD COLUMN observed_at TEXT');
      db.execute('ALTER TABLE one_off_transactions ADD COLUMN provider_booked_at TEXT');
      db.execute('ALTER TABLE one_off_transactions ADD COLUMN sync_batch_id INTEGER');
      db.execute('ALTER TABLE balance_anchors ADD COLUMN effective_at TEXT');
      db.execute('ALTER TABLE balance_anchors ADD COLUMN source_sync_batch_id INTEGER');
      db.execute("ALTER TABLE balance_account_entries ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'");
      db.execute('ALTER TABLE balance_account_entries ADD COLUMN source_sync_batch_id INTEGER');
      db.execute('ALTER TABLE balance_reconciliations ADD COLUMN effective_at TEXT');
      db.execute('ALTER TABLE balance_reconciliations ADD COLUMN observed_at TEXT');
      db.execute('ALTER TABLE balance_reconciliations ADD COLUMN sync_batch_id INTEGER');
      db.execute('ALTER TABLE balance_reconciliations ADD COLUMN balance_type TEXT');
      db.execute('ALTER TABLE balance_reconciliations ADD COLUMN provider_key TEXT');
      db.execute('''CREATE TABLE bank_sync_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        provider_key TEXT NOT NULL,
        connection_ref TEXT NOT NULL,
        started_at TEXT NOT NULL,
        completed_at TEXT,
        status TEXT NOT NULL DEFAULT 'running',
        retry_count INTEGER NOT NULL DEFAULT 0,
        next_retry_at TEXT,
        error_code TEXT
      )''');
      db.execute('''CREATE TABLE bank_connection_states (
        connection_ref TEXT PRIMARY KEY,
        provider_key TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        consent_expires_at TEXT,
        last_successful_sync_at TEXT,
        next_retry_at TEXT,
        failure_count INTEGER NOT NULL DEFAULT 0,
        last_error_code TEXT,
        disconnected_at TEXT
      )''');
      db.execute('''CREATE TABLE bank_pending_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL,
        external_reference TEXT NOT NULL,
        transaction_date TEXT NOT NULL,
        name TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        direction TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'Other',
        icon_key TEXT NOT NULL DEFAULT 'repeat',
        observed_at TEXT NOT NULL,
        provider_updated_at TEXT,
        sync_batch_id INTEGER,
        provider_status TEXT NOT NULL DEFAULT 'pending',
        UNIQUE(account_id,external_reference)
      )''');
      db.execute('CREATE INDEX idx_bank_pending_account ON bank_pending_transactions(account_id,transaction_date)');
      db.execute('CREATE INDEX idx_bank_sync_connection ON bank_sync_batches(connection_ref,started_at)');
      db.execute('PRAGMA user_version = 3');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateV3ToV4() {
    db.execute('BEGIN IMMEDIATE');
    try {
      // Screenshot protection is now opt-in. Existing installs are switched
      // off once during migration; users can re-enable it in Settings.
      db.execute('UPDATE settings SET screen_privacy_enabled=0 WHERE id=1');
      db.execute('PRAGMA user_version = 4');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateV4ToV5() {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DROP TRIGGER IF EXISTS sync_debt_repayments_insert');
      db.execute('DROP TRIGGER IF EXISTS sync_debt_repayments_update');
      db.execute('DROP TRIGGER IF EXISTS sync_debt_repayments_delete');
      db.execute('''
        CREATE TABLE debt_repayments_v5 (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          debt_id INTEGER NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
          payment_date TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          status TEXT NOT NULL DEFAULT 'recorded'
        )
      ''');
      db.execute('''
        INSERT INTO debt_repayments_v5(
          id,debt_id,payment_date,amount_cents,status
        )
        SELECT id,debt_id,payment_date,amount_cents,status
        FROM debt_repayments
      ''');
      db.execute('DROP TABLE debt_repayments');
      db.execute('ALTER TABLE debt_repayments_v5 RENAME TO debt_repayments');
      db.execute(
        'CREATE INDEX idx_debt_payment_date ON debt_repayments(payment_date)',
      );
      _createSyncTriggers('debt_repayments','debt_repayment','id');
      db.execute('PRAGMA user_version = 5');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateV5ToV6() {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        "ALTER TABLE settings ADD COLUMN currency_code "
        "TEXT NOT NULL DEFAULT 'GBP'",
      );
      db.execute(
        "UPDATE settings SET currency_code=CASE currency_symbol "
        "WHEN '€' THEN 'EUR' WHEN '
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        case 5:
          _migrateV5ToV6();
          version = 6;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencyCode =>
      (db.select('SELECT currency_code FROM settings WHERE id=1').first['currency_code'] as String?) ?? 'GBP';

  String get currencySymbol {
    switch(currencyCode){
      case 'EUR': return '€';
      case 'USD': return r'  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'currency_code',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        if(!sourceColumns.contains('currency_code') &&
            sourceColumns.contains('currency_symbol')){
          final rows=restoreDb.select(
            'SELECT currency_symbol FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            final symbol=rows.first['currency_symbol']?.toString()??'£';
            final code=switch(symbol){
              '€'=>'EUR',
              r'        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
;
      default: return '£';
    }
  }

  bool get hasFinancialData {
    final row=db.select('''
      SELECT (
        (SELECT COUNT(*) FROM recurring_payments) +
        (SELECT COUNT(*) FROM payment_occurrences) +
        (SELECT COUNT(*) FROM one_off_transactions) +
        (SELECT COUNT(*) FROM balance_anchors) +
        (SELECT COUNT(*) FROM balance_account_entries) +
        (SELECT COUNT(*) FROM debts) +
        (SELECT COUNT(*) FROM debt_repayments) +
        (SELECT COUNT(*) FROM debt_payment_changes) +
        (SELECT COUNT(*) FROM debt_balance_anchors) +
        (SELECT COUNT(*) FROM bank_pending_transactions)
      ) AS n
    ''').single;
    return ((row['n'] as int?)??0)>0;
  }

  void setCurrencyCode(String value) {
    const supported={'GBP','EUR','USD'};
    if(!supported.contains(value)){
      throw ArgumentError('Unsupported dataset currency: $value');
    }
    if(value!=currencyCode&&hasFinancialData){
      throw StateError(
        'Currency cannot be changed after financial amounts exist without an explicit conversion.',
      );
    }
    final symbol=switch(value){
      'EUR'=>'€',
      'USD'=>r'  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
,
      _=>'£',
    };
    db.execute(
      'UPDATE settings SET currency_code=?,currency_symbol=? WHERE id=1',
      [value,symbol],
    );
    _audit('update','setting','currency_code=$value');
  }

  void setCurrencySymbol(String value) {
    final code=switch(value){
      '€'=>'EUR',
      r'  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
=>'USD',
      _=>'GBP',
    };
    setCurrencyCode(code);
  }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
=>'USD',
              _=>'GBP',
            };
            db.execute(
              'UPDATE settings SET currency_code=?,currency_symbol=? WHERE id=1',
              [code,symbol],
            );
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
;
      default: return '£';
    }
  }

  bool get hasFinancialData {
    final row=db.select('''
      SELECT (
        (SELECT COUNT(*) FROM recurring_payments) +
        (SELECT COUNT(*) FROM payment_occurrences) +
        (SELECT COUNT(*) FROM one_off_transactions) +
        (SELECT COUNT(*) FROM balance_anchors) +
        (SELECT COUNT(*) FROM balance_account_entries) +
        (SELECT COUNT(*) FROM debts) +
        (SELECT COUNT(*) FROM debt_repayments) +
        (SELECT COUNT(*) FROM debt_payment_changes) +
        (SELECT COUNT(*) FROM debt_balance_anchors) +
        (SELECT COUNT(*) FROM bank_pending_transactions)
      ) AS n
    ''').single;
    return ((row['n'] as int?)??0)>0;
  }

  void setCurrencyCode(String value) {
    const supported={'GBP','EUR','USD'};
    if(!supported.contains(value)){
      throw ArgumentError('Unsupported dataset currency: $value');
    }
    if(value!=currencyCode&&hasFinancialData){
      throw StateError(
        'Currency cannot be changed after financial amounts exist without an explicit conversion.',
      );
    }
    final symbol=switch(value){
      'EUR'=>'€',
      'USD'=>r'  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
,
      _=>'£',
    };
    db.execute(
      'UPDATE settings SET currency_code=?,currency_symbol=? WHERE id=1',
      [value,symbol],
    );
    _audit('update','setting','currency_code=$value');
  }

  void setCurrencySymbol(String value) {
    final code=switch(value){
      '€'=>'EUR',
      r'  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
=>'USD',
      _=>'GBP',
    };
    setCurrencyCode(code);
  }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
 THEN 'USD' ELSE 'GBP' END "
        "WHERE id=1",
      );
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateFrom(int fromVersion) {
    var version = fromVersion;
    while (version < currentDatabaseSchemaVersion) {
      switch (version) {
        case 1:
          _migrateV1ToV2();
          version = 2;
          break;
        case 2:
          _migrateV2ToV3();
          version = 3;
          break;
        case 3:
          _migrateV3ToV4();
          version = 4;
          break;
        case 4:
          _migrateV4ToV5();
          version = 5;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }

  void _invalidateFinancialSnapshot() {
    _financialSnapshot = null;
  }

  FinancialSnapshot get financialSnapshot =>
      _financialSnapshot ??= _loadFinancialSnapshot();

  FinancialSnapshot refreshFinancialSnapshot() {
    _financialSnapshot = _loadFinancialSnapshot();
    return _financialSnapshot!;
  }

  FinancialSnapshot _loadFinancialSnapshot() {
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
            startDate:
                r['start_date'] == null ? null : _parseDate(r['start_date']),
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
        .select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id')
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
            matchedRecurringPaymentId: r['matched_recurring_payment_id'] as int?,
            matchedScheduledDate: r['matched_scheduled_date'] == null ? null : _parseDate(r['matched_scheduled_date']),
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
        .select('SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name')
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
    for (final row
        in db.select('SELECT * FROM debt_repayments ORDER BY debt_id,payment_date,id')) {
      final id = row['debt_id'] as int;
      repaymentsByDebt.putIfAbsent(id, () => <DebtRepayment>[]).add(
            DebtRepayment(
              id: row['id'] as int,
              date: _parseDate(row['payment_date']),
              amountCents: row['amount_cents'] as int,
              status: row['status'] as String,
            ),
          );
    }

    final changesByDebt = <int, List<DebtPaymentChange>>{};
    for (final row
        in db.select('SELECT * FROM debt_payment_changes ORDER BY debt_id,effective_date,id')) {
      final id = row['debt_id'] as int;
      changesByDebt.putIfAbsent(id, () => <DebtPaymentChange>[]).add(
            DebtPaymentChange(
              id: row['id'] as int,
              effectiveDate: _parseDate(row['effective_date']),
              paymentCents: row['payment_cents'] as int,
            ),
          );
    }

    final anchorsByDebt = <int, List<DebtBalanceAnchor>>{};
    for (final row
        in db.select('SELECT * FROM debt_balance_anchors ORDER BY debt_id,anchor_date,id')) {
      final id = row['debt_id'] as int;
      anchorsByDebt.putIfAbsent(id, () => <DebtBalanceAnchor>[]).add(
            DebtBalanceAnchor(
              id: row['id'] as int,
              date: _parseDate(row['anchor_date']),
              balanceCents: row['balance_cents'] as int,
              note: row['note'] as String?,
            ),
          );
    }

    final debts = db.select('SELECT * FROM debts ORDER BY id').map((r) {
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
    }).toList(growable: false);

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

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  int get bankBalanceCorrectionThresholdCents => (db.select('SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1').first['bank_balance_correction_threshold_cents'] as int?) ?? 1;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  void setBankBalanceCorrectionThresholdCents(int cents) { final value=cents.clamp(0,1<<31).toInt(); db.execute('UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',[value]); _audit('update','setting','bank_balance_correction_threshold=$value'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 0) == 1;
  void setScreenPrivacyEnabled(bool enabled) { db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1',[enabled?1:0]); _audit('update','setting','screen_privacy_enabled=${enabled?1:0}'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  String get themeMode => (db.select('SELECT theme_mode FROM settings WHERE id=1').first['theme_mode'] as String?) ?? 'dark';
  void setThemeMode(String value) { db.execute('UPDATE settings SET theme_mode=? WHERE id=1',[value]); _audit('update','setting','theme_mode=$value'); }
  int get brightnessLevel => ((db.select('SELECT brightness_level FROM settings WHERE id=1').first['brightness_level'] as int?) ?? 1).clamp(1,3).toInt();
  void setBrightnessLevel(int value) { final v=value.clamp(1,3).toInt(); db.execute('UPDATE settings SET brightness_level=? WHERE id=1',[v]); _audit('update','setting','brightness_level=$v'); }
  String get textSize => (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size'] as String?) ?? 'normal';
  void setTextSize(String value) { db.execute('UPDATE settings SET text_size=? WHERE id=1',[value]); _audit('update','setting','text_size=$value'); }
  String get layoutDensity => (db.select('SELECT layout_density FROM settings WHERE id=1').first['layout_density'] as String?) ?? 'comfortable';
  void setLayoutDensity(String value) { db.execute('UPDATE settings SET layout_density=? WHERE id=1',[value]); _audit('update','setting','layout_density=$value'); }
  String get accentColor => (db.select('SELECT accent_color FROM settings WHERE id=1').first['accent_color'] as String?) ?? 'teal';
  void setAccentColor(String value) { db.execute('UPDATE settings SET accent_color=? WHERE id=1',[value]); _audit('update','setting','accent_color=$value'); }
  bool get highContrast => ((db.select('SELECT high_contrast FROM settings WHERE id=1').first['high_contrast'] as int?) ?? 0) == 1;
  void setHighContrast(bool value) { db.execute('UPDATE settings SET high_contrast=? WHERE id=1',[value?1:0]); _audit('update','setting','high_contrast=${value?1:0}'); }
  bool get reduceAnimation => ((db.select('SELECT reduce_animation FROM settings WHERE id=1').first['reduce_animation'] as int?) ?? 0) == 1;
  void setReduceAnimation(bool value) { db.execute('UPDATE settings SET reduce_animation=? WHERE id=1',[value?1:0]); _audit('update','setting','reduce_animation=${value?1:0}'); }
  String get updateChannel => (db.select('SELECT update_channel FROM settings WHERE id=1').first['update_channel'] as String?) ?? 'stable';
  void setUpdateChannel(String value) { db.execute('UPDATE settings SET update_channel=? WHERE id=1',[value]); _audit('update','setting','update_channel=$value'); }
  int get backupReminderDays => (db.select('SELECT backup_reminder_days FROM settings WHERE id=1').first['backup_reminder_days'] as int?) ?? 30;
  void setBackupReminderDays(int days) { db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1',[days]); _audit('update','setting','backup_reminder_days=$days'); }
  int get automaticBackupDays => (db.select('SELECT automatic_backup_days FROM settings WHERE id=1').first['automatic_backup_days'] as int?) ?? 0;
  void setAutomaticBackupDays(int days) { final value=days.clamp(0,3650).toInt(); db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1',[value]); _audit('update','setting','automatic_backup_days=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastAutomaticBackupAt { final v=db.select('SELECT last_automatic_backup_at FROM settings WHERE id=1').first['last_automatic_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastAutomaticBackupAt(DateTime value) => db.execute('UPDATE settings SET last_automatic_backup_at=? WHERE id=1',[value.toIso8601String()]);
  bool get onboardingComplete => ((db.select('SELECT onboarding_complete FROM settings WHERE id=1').first['onboarding_complete'] as int?) ?? 0) == 1;
  void setOnboardingComplete(bool value) { db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1',[value?1:0]); _audit('update','setting','onboarding_complete=${value?1:0}'); }
  DateTime? get lastSuccessfulStartup { final v=db.select('SELECT last_successful_startup FROM settings WHERE id=1').first['last_successful_startup'] as String?; return v==null?null:DateTime.tryParse(v); }
  void markSuccessfulStartup(DateTime value) => db.execute('UPDATE settings SET last_successful_startup=? WHERE id=1',[value.toIso8601String()]);
  int get databaseSizeBytes { final file=File(path); return file.existsSync()?file.lengthSync():0; }
  String verifyIntegrity() {
    final messages=<String>[];
    for(final row in db.select('PRAGMA integrity_check')){
      for(final key in row.keys){messages.add('${row[key]}');}
    }
    final foreign=db.select('PRAGMA foreign_key_check');
    final sqliteOk=messages.length==1&&messages.first.toLowerCase()=='ok';
    if(sqliteOk&&foreign.isEmpty)return 'ok';
    final details=<String>[];
    if(!sqliteOk)details.add('SQLite: ${messages.join('; ')}');
    if(foreign.isNotEmpty)details.add('Foreign-key issues: ${foreign.length}');
    return details.join(' • ');
  }
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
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
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => financialSnapshot.recurring;

  List<PaymentOccurrence> paymentOccurrences() => financialSnapshot.paymentOccurrences;

  List<OneOffTransaction> oneOffs() => financialSnapshot.oneOffs;

  bool hasAnchorOn(DateTime date) =>
      financialSnapshot.anchors.any((anchor) =>
          anchor.date.year==date.year &&
          anchor.date.month==date.month &&
          anchor.date.day==date.day);

  List<BalanceAnchor> anchors() => financialSnapshot.anchors;

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) =>
      activeOnly ? financialSnapshot.activeAccounts : financialSnapshot.accounts;

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active,source_type,provider_key,provider_account_ref,connection_ref) VALUES(?,?,?,?,?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=?,source_type=?,provider_key=?,provider_account_ref=?,connection_ref=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.sourceType,account.providerKey,account.providerAccountRef,account.connectionRef,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) =>
      financialSnapshot.entriesFor(date);

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

  Set<DateTime> holidays() => financialSnapshot.holidays;

  List<Debt> debts() => financialSnapshot.debts;

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(a.date),a.totalCents,a.note,a.sourceType,a.correctionCents,a.sourceAccountId,_timestamp(a.effectiveAt),a.sourceSyncBatchId]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents,String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note,source_type,correction_cents,source_account_id,effective_at,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
      [_date(date),availableCash,sourceType=='bank'?'Bank balance correction':'Available cash balance',sourceType,correctionCents,sourceAccountId,_timestamp(effectiveAt),sourceSyncBatchId]);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      final entrySourceType=sourceType=='manual'?e.sourceType:sourceType;
      final entrySyncBatchId=sourceSyncBatchId ?? e.sourceSyncBatchId;
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents,source_type,source_sync_batch_id) VALUES(?,?,?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents,entrySourceType,entrySyncBatchId]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries, {String sourceType='manual',int? correctionCents,int? sourceAccountId,int? sourceSyncBatchId,DateTime? effectiveAt}) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries,sourceType:sourceType,correctionCents:correctionCents,sourceAccountId:sourceAccountId,sourceSyncBatchId:sourceSyncBatchId,effectiveAt:effectiveAt);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('insert','balance_check',_date(date));
  }

  void replaceBalanceCheck(
    DateTime oldDate,
    DateTime newDate,
    List<BalanceAccountEntry> entries, {
    int? legacyTotalCents,
  }) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(oldDate);
      if(_date(oldDate)!=_date(newDate))_deleteBalanceCheckRows(newDate);
      _writeBalanceCheckRows(newDate,entries,legacyTotalCents:legacyTotalCents);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','balance_check','${_date(oldDate)} -> ${_date(newDate)}');
  }

  void deleteBalanceCheck(DateTime date) {
    db.execute('BEGIN');
    try {
      _deleteBalanceCheckRows(date);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('delete','balance_check',_date(date));
  }

  int addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key,source_type,account_id,external_reference,match_state,matched_recurring_payment_id,matched_scheduled_date,provider_status,observed_at,provider_booked_at,sync_batch_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId]);
    final id=db.lastInsertRowId;
    _audit('insert', 'one_off', t.name);
    return id;
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=?,source_type=?,account_id=?,external_reference=?,match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=?,provider_status=?,observed_at=?,provider_booked_at=?,sync_batch_id=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.sourceType,t.accountId,t.externalReference,t.matchState,t.matchedRecurringPaymentId,t.matchedScheduledDate==null?null:_date(t.matchedScheduledDate!),t.providerStatus,_timestamp(t.observedAt),_timestamp(t.providerBookedAt),t.syncBatchId,t.id]);
    _audit('update','one_off',t.name);
  }

  OneOffTransaction? bankTransactionByExternalReference(int accountId,String externalReference) {
    for(final tx in oneOffs()){
      if(tx.sourceType=='bank'&&tx.accountId==accountId&&tx.externalReference==externalReference)return tx;
    }
    return null;
  }

  void setBankTransactionMatch(int transactionId,{required String matchState,int? recurringPaymentId,DateTime? scheduledDate}) {
    db.execute("UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [matchState,recurringPaymentId,scheduledDate==null?null:_date(scheduledDate),transactionId]);
    _audit('update','bank_transaction_match',transactionId.toString());
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute('INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [_date(record.date),record.accountId,record.accountKind,record.calculatedCents,record.reportedCents,record.correctionCents,record.sourceType,record.applied?1:0,record.note,_timestamp(record.effectiveAt),_timestamp(record.observedAt),record.syncBatchId,record.balanceType,record.providerKey]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_reconciliation',_date(record.date));
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id')
      :db.select('SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',[accountId]);
    return rows.map((row)=>BalanceReconciliationRecord(
      id:row['id'] as int,
      date:_parseDate(row['reconciliation_date']),
      accountId:row['account_id'] as int?,
      accountKind:row['account_kind'] as String,
      calculatedCents:row['calculated_cents'] as int,
      reportedCents:row['reported_cents'] as int,
      correctionCents:row['correction_cents'] as int,
      sourceType:(row['source_type'] as String?)??'bank',
      applied:(row['applied'] as int)==1,
      note:row['note'] as String?,
      createdAt:row['created_at']==null?null:DateTime.tryParse(row['created_at'].toString()),
      effectiveAt:_parseTimestamp(row['effective_at']),
      observedAt:_parseTimestamp(row['observed_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      balanceType:row['balance_type'] as String?,
      providerKey:row['provider_key'] as String?,
    )).toList(growable:false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows=accountId==null
      ?db.select('SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id')
      :db.select('SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',[accountId]);
    return rows.map((row)=>BankPendingTransaction(
      id:row['id'] as int,
      accountId:row['account_id'] as int,
      externalReference:row['external_reference'] as String,
      date:_parseDate(row['transaction_date']),
      name:row['name'] as String,
      amountCents:row['amount_cents'] as int,
      direction:row['direction'] as String,
      category:(row['category'] as String?)??'Other',
      iconKey:(row['icon_key'] as String?)??'repeat',
      observedAt:_parseTimestamp(row['observed_at'])!,
      providerUpdatedAt:_parseTimestamp(row['provider_updated_at']),
      syncBatchId:row['sync_batch_id'] as int?,
      providerStatus:(row['provider_status'] as String?)??'pending',
    )).toList(growable:false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    db.execute('''INSERT INTO bank_pending_transactions(
      account_id,external_reference,transaction_date,name,amount_cents,direction,
      category,icon_key,observed_at,provider_updated_at,sync_batch_id,provider_status
    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(account_id,external_reference) DO UPDATE SET
      transaction_date=excluded.transaction_date,
      name=excluded.name,
      amount_cents=excluded.amount_cents,
      direction=excluded.direction,
      category=excluded.category,
      icon_key=excluded.icon_key,
      observed_at=excluded.observed_at,
      provider_updated_at=excluded.provider_updated_at,
      sync_batch_id=excluded.sync_batch_id,
      provider_status=excluded.provider_status''',[
      transaction.accountId,transaction.externalReference,_date(transaction.date),
      transaction.name,transaction.amountCents,transaction.direction,
      transaction.category,transaction.iconKey,_timestamp(transaction.observedAt),
      _timestamp(transaction.providerUpdatedAt),transaction.syncBatchId,
      transaction.providerStatus,
    ]);
  }

  void deleteBankPendingTransaction(int accountId,String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId,externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff=_timestamp(observedBefore)!;
    final count=(db.select(
      'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
      [cutoff],
    ).first['n'] as int?)??0;
    if(count>0){
      db.execute(
        'DELETE FROM bank_pending_transactions WHERE observed_at<?',
        [cutoff],
      );
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db.select('SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref')
      .map((row)=>BankConnectionState(
        connectionRef:row['connection_ref'] as String,
        providerKey:row['provider_key'] as String,
        status:(row['status'] as String?)??'active',
        consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
        lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
        nextRetryAt:_parseTimestamp(row['next_retry_at']),
        failureCount:(row['failure_count'] as int?)??0,
        lastErrorCode:row['last_error_code'] as String?,
        disconnectedAt:_parseTimestamp(row['disconnected_at']),
      )).toList(growable:false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows=db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if(rows.isEmpty)return null;
    final row=rows.single;
    return BankConnectionState(
      connectionRef:row['connection_ref'] as String,
      providerKey:row['provider_key'] as String,
      status:(row['status'] as String?)??'active',
      consentExpiresAt:_parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt:_parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt:_parseTimestamp(row['next_retry_at']),
      failureCount:(row['failure_count'] as int?)??0,
      lastErrorCode:row['last_error_code'] as String?,
      disconnectedAt:_parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute('''INSERT INTO bank_connection_states(
      connection_ref,provider_key,status,consent_expires_at,last_successful_sync_at,
      next_retry_at,failure_count,last_error_code,disconnected_at
    ) VALUES(?,?,?,?,?,?,?,?,?)
    ON CONFLICT(connection_ref) DO UPDATE SET
      provider_key=excluded.provider_key,
      status=excluded.status,
      consent_expires_at=excluded.consent_expires_at,
      last_successful_sync_at=excluded.last_successful_sync_at,
      next_retry_at=excluded.next_retry_at,
      failure_count=excluded.failure_count,
      last_error_code=excluded.last_error_code,
      disconnected_at=excluded.disconnected_at''',[
      state.connectionRef,state.providerKey,state.status,
      _timestamp(state.consentExpiresAt),_timestamp(state.lastSuccessfulSyncAt),
      _timestamp(state.nextRetryAt),state.failureCount,state.lastErrorCode,
      _timestamp(state.disconnectedAt),
    ]);
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute('''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',[
      batch.providerKey,batch.connectionRef,_timestamp(batch.startedAt),
      _timestamp(batch.completedAt),batch.status,batch.retryCount,
      _timestamp(batch.nextRetryAt),batch.errorCode,
    ]);
    return db.lastInsertRowId;
  }

  void completeBankSyncBatch(
    int id, {
    required String status,
    DateTime? completedAt,
    int? retryCount,
    DateTime? nextRetryAt,
    String? errorCode,
  }) {
    db.execute('''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',[
      status,_timestamp(completedAt),retryCount,_timestamp(nextRetryAt),errorCode,id,
    ]);
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory=false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try{
      final accountRows=db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds=accountRows.map((row)=>row['id'] as int).toList();
      final linkedDebtIds=accountRows
          .map((row)=>row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys=accountRows
          .map((row)=>row['provider_key'] as String?)
          .whereType<String>()
          .where((value)=>value.isNotEmpty)
          .toSet();
      final batchIds=db.select(
        'SELECT id FROM bank_sync_batches WHERE connection_ref=?',
        [connectionRef],
      ).map((row)=>row['id'] as int).toList();

      if(accountIds.isNotEmpty){
        final marks=List.filled(accountIds.length,'?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN ('+marks+')',
          accountIds,
        );

        if(deleteImportedHistory){
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN ("+marks+')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN ("+marks+')',
            accountIds,
          );
        }
      }

      if(deleteImportedHistory&&batchIds.isNotEmpty){
        final marks=List.filled(batchIds.length,'?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN ("+marks+')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN ("+marks+')',
          batchIds,
        );
      }

      if(deleteImportedHistory&&linkedDebtIds.isNotEmpty){
        final marks=List.filled(linkedDebtIds.length,'?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN ("+marks+')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?',[connectionRef]);

      final when=_timestamp(disconnectedAt??DateTime.now().toUtc());
      final stateRows=db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if(stateRows.isEmpty){
        final providerKey=providerKeys.isEmpty?'unknown':providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef,providerKey,when],
        );
      }else{
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when,connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('update','bank_connection',connectionRef);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!)]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''', [r.name, r.amountCents, r.direction, r.category, r.iconKey, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.frozenThrough == null ? null : _date(r.frozenThrough!), r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void freezeRecurringHistory(RecurringPayment r, Iterable<PaymentOccurrence> occurrences, DateTime through) {
    if(r.id==null)return;
    db.execute('BEGIN');
    try{
      for(final x in occurrences){
        db.execute('''INSERT OR IGNORE INTO payment_occurrences(recurring_payment_id,occurrence_date,name,amount_cents,direction,category,icon_key)
          VALUES(?,?,?,?,?,?,?)''',[r.id,_date(x.date),x.name,x.amountCents,x.direction,x.category,x.iconKey]);
      }
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?',[_date(through),r.id]);
      db.execute('COMMIT');
    }catch(_){
      db.execute('ROLLBACK');
      rethrow;
    }
    _audit('freeze','recurring_payment',r.id.toString()+' through '+_date(through));
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d),name],
    );
    _invalidateFinancialSnapshot();
  }

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents, {String paymentFrequency='monthly', required DateTime paymentStartDate, int? customEvery, String? customUnit}) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [name,originalBalanceCents,defaultPaymentCents,paymentFrequency,_date(paymentStartDate),customEvery,customUnit]);
    final id=db.lastInsertRowId; _audit('insert','debt',name); return id;
  }

  void updateDebt(Debt d) {
    if (d.id == null) return;
    db.execute('UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,active=? WHERE id=?',
      [d.name,d.originalBalanceCents,d.defaultPaymentCents,d.paymentFrequency,_date(d.paymentStartDate),d.customEvery,d.customUnit,d.active?1:0,d.id]);
    _audit('update','debt',d.name);
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status='recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',
      [debtId,_date(date),amountCents,status],
    );
    final id=db.lastInsertRowId;
    _audit('insert','debt_repayment',id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date),amountCents,status,repaymentId],
    );
    _audit('update','debt_repayment',repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?',[repaymentId]);
    _audit('delete','debt_repayment',repaymentId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute(
      'INSERT INTO debt_payment_changes(debt_id,effective_date,payment_cents) '
      'VALUES(?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [debtId,_date(effectiveDate),paymentCents],
    );
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute(
      'INSERT INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) '
      'VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,anchor_date) DO UPDATE SET '
      'balance_cents=excluded.balance_cents,note=excluded.note',
      [debtId,_date(date),balanceCents,note],
    );
    db.execute(
      "UPDATE balance_account_entries SET amount_cents=? "
      "WHERE anchor_date=? AND account_id IN "
      "(SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId],
    );
    _audit('update','debt_balance_anchor',debtId.toString());
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=? AND anchor_date=?',[debtId,_date(date)]);
    _audit('delete','debt_balance_anchor',debtId.toString());
  }

  void deleteDebt(int id) {
    db.execute('UPDATE balance_accounts SET linked_debt_id=NULL WHERE linked_debt_id=?',[id]);
    db.execute('DELETE FROM debt_repayments WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?',[id]);
    db.execute('DELETE FROM debts WHERE id=?',[id]);
    _audit('delete','debt',id.toString());
  }

  void deleteRecurring(int id) {
    db.execute('UPDATE payment_occurrences SET recurring_payment_id=NULL WHERE recurring_payment_id=?',[id]);
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }


  void restoreFromBackup(String backupPath,{String? passphrase}) {
    final restoreDb=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final version=(restoreDb.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion){
        throw const FormatException(
          'This backup is not from a supported Money Calendar database format.',
        );
      }

      db.execute('BEGIN');
      try {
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
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb,'sync_metadata');
        for (final table in const [
          'recurring_payments',
          'payment_occurrences',
          'balance_accounts',
          'one_off_transactions',
          'balance_anchors',
          'debts',
          'debt_repayments',
          'debt_payment_changes',
          'debt_balance_anchors',
          'balance_account_entries',
          'balance_reconciliations',
          'bank_holidays',
        ]) {
          _copyCommonColumnsFrom(restoreDb,table);
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        const restorable=<String>[
          'low_balance_threshold_cents',
          'bank_balance_correction_threshold_cents',
          'imported_from_excel',
          'currency_symbol',
          'date_format',
          'region',
          'layout_style',
          'theme_mode',
          'brightness_level',
          'text_size',
          'layout_density',
          'accent_color',
          'high_contrast',
          'reduce_animation',
          'update_channel',
          'backup_reminder_days',
          'automatic_backup_days',
          'onboarding_complete',
        ];
        final sourceColumns=restoreDb
            .select('PRAGMA table_info(settings)')
            .map((r)=>r['name'].toString())
            .toSet();
        final columns=restorable.where(sourceColumns.contains).toList();
        if(columns.isNotEmpty){
          final rows=restoreDb.select(
            'SELECT ${columns.join(',')} FROM settings WHERE id=1',
          );
          if(rows.isNotEmpty){
            for(final column in columns){
              db.execute(
                'UPDATE settings SET $column=? WHERE id=1',
                [rows.first[column]],
              );
            }
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
    _audit('restore','database','current-schema recovery');
    refreshFinancialSnapshot();
  }


  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    final key=encryptionHexKey;
    if(key!=null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(passphrase!=null&&passphrase.isNotEmpty){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        final escaped=passphrase.replaceAll("'","''");
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
        source=null;
      }
    }

    if(key==null&&passphrase==null){
      try{
        source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      }catch(_){
        try{source?.close();}catch(_){}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(
    String backupPath, {
    String? passphrase,
  }) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try {
      final integrity=source
          .select('PRAGMA integrity_check')
          .expand((row)=>row.keys.map((key)=>'${row[key]}'))
          .toList();
      final sqliteOk=
          integrity.length==1&&integrity.first.toLowerCase()=='ok';
      if(!sqliteOk){
        throw FormatException(
          'Backup integrity check failed: ${integrity.join('; ')}',
        );
      }

      final foreign=source.select('PRAGMA foreign_key_check');
      if(foreign.isNotEmpty){
        throw FormatException(
          'Backup foreign-key check failed with ${foreign.length} issue(s).',
        );
      }

      final version=
          (source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version!=currentDatabaseSchemaVersion){
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      final tables=source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      const required=<String>{
        'settings',
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'balance_reconciliations',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'bank_holidays',
        'sync_metadata',
        'audit_log',
      };
      if(!tables.containsAll(required)){
        final missing=required.difference(tables).toList()..sort();
        throw FormatException(
          'Backup is missing required table(s): ${missing.join(', ')}',
        );
      }

      final settingsRows=source
          .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
          .single['n'] as int? ?? 0;
      if(settingsRows!=1){
        throw const FormatException(
          'Backup settings state is incomplete.',
        );
      }

      int orphanCount(String sql)=>
          (source.select(sql).single['n'] as int?)??0;

      final orphanDebtRows=
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_repayments r '
            'LEFT JOIN debts d ON d.id=r.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_payment_changes c '
            'LEFT JOIN debts d ON d.id=c.debt_id WHERE d.id IS NULL',
          )+
          orphanCount(
            'SELECT COUNT(*) AS n FROM debt_balance_anchors a '
            'LEFT JOIN debts d ON d.id=a.debt_id WHERE d.id IS NULL',
          );
      if(orphanDebtRows!=0){
        throw FormatException(
          'Backup contains $orphanDebtRows orphaned debt record(s).',
        );
      }

      final orphanAccountEntries=orphanCount(
        'SELECT COUNT(*) AS n FROM balance_account_entries e '
        'LEFT JOIN balance_accounts a ON a.id=e.account_id '
        'WHERE e.account_id IS NOT NULL AND a.id IS NULL',
      );
      if(orphanAccountEntries!=0){
        throw FormatException(
          'Backup contains $orphanAccountEntries orphaned balance entry record(s).',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments','sync_metadata'};
      final version=(source.select('PRAGMA user_version').first['user_version'] as int?)??0;
      if(version<1||version>currentDatabaseSchemaVersion||!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      var bankingAccounts=0;
      if(tables.contains('balance_accounts')){
        final accountColumns=source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row)=>row['name'].toString())
            .toSet();
        final predicates=<String>[];
        if(accountColumns.contains('source_type')){
          predicates.add("source_type='connected'");
        }
        if(accountColumns.contains('provider_key')){
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if(accountColumns.contains('provider_account_ref')){
          predicates.add("(provider_account_ref IS NOT NULL AND provider_account_ref<>'')");
        }
        if(accountColumns.contains('connection_ref')){
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if(predicates.isNotEmpty){
          bankingAccounts=(source.select(
            'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
          ).first['n'] as int?)??0;
        }
      }
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
        'banking_accounts':bankingAccounts,
      };
    }finally{
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb,String table) {
    final exists=sourceDb.select("SELECT name FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty;
    if(!exists)return;
    final local=db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final source=sourceDb.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    final common=local.where(source.contains).toList();
    if(common.isEmpty)return;

    String q(String value)=>'"${value.replaceAll('"','""')}"';
    final columns=common.map(q).join(',');
    final placeholders=List.filled(common.length,'?').join(',');
    final rows=sourceDb.select('SELECT $columns FROM ${q(table)}');
    for(final row in rows){
      db.execute(
        'INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)',
        [for(final column in common)row[column]],
      );
    }
  }

  void _audit(String action, String entity, String details) {
    _invalidateFinancialSnapshot();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}(?: -> \d{4}-\d{2}-\d{2})?$');
    final safeDetails=entity=='setting'
        ? details
        : dateOnly.hasMatch(details)
            ? details
            : '';
    db.execute(
      'INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)',
      [action,entity,safeDetails],
    );
    db.execute(
      'DELETE FROM audit_log WHERE id NOT IN '
      '(SELECT id FROM audit_log ORDER BY id DESC LIMIT 500)',
    );
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Recovery Backup passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');

      // Recovery Backups keep durable financial history and reconnect context,
      // but exclude ephemeral live-bank state and never claim an authenticated
      // provider connection on another install/device.
      out.execute('DELETE FROM bank_pending_transactions');
      out.execute('DELETE FROM bank_sync_batches');
      out.execute('DELETE FROM bank_connection_states');
      out.execute(
        "UPDATE balance_accounts "
        "SET source_type='manual',connection_ref=NULL "
        "WHERE source_type='connected' OR connection_ref IS NOT NULL",
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key=encryptionHexKey;
    if(key==null)throw StateError('Encrypted backup requires an encrypted live database.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      out.execute("PRAGMA hexkey='$key'");
      await db.backup(out).drain();
      out.select('SELECT count(*) AS n FROM sqlite_master');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}

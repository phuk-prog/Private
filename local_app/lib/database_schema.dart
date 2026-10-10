part of 'database.dart';

/// Schema creation, sync triggers and version migrations.
extension LocalDatabaseSchema on LocalDatabase {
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
          screen_privacy_enabled INTEGER NOT NULL DEFAULT 1,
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
          last_actor_id TEXT,
          last_actor_sequence INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(entity_type,local_key)
        );

        CREATE TABLE sync_entity_versions (
          entity_uid TEXT NOT NULL,
          actor_id TEXT NOT NULL,
          actor_sequence INTEGER NOT NULL,
          PRIMARY KEY(entity_uid,actor_id)
        );

        CREATE TABLE sync_change_journal (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          change_uid TEXT NOT NULL UNIQUE,
          group_uid TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          entity_uid TEXT NOT NULL,
          local_key TEXT NOT NULL,
          operation TEXT NOT NULL
            CHECK(operation IN ('insert','update','delete')),
          origin_actor_id TEXT NOT NULL,
          actor_sequence INTEGER NOT NULL,
          base_revision INTEGER NOT NULL,
          entity_revision INTEGER NOT NULL,
          base_vector_json TEXT NOT NULL DEFAULT '{}',
          payload_version INTEGER NOT NULL DEFAULT 1,
          payload_json TEXT,
          created_at TEXT NOT NULL,
          UNIQUE(origin_actor_id,actor_sequence)
        );

        CREATE INDEX idx_sync_change_entity
          ON sync_change_journal(entity_uid,id);
        CREATE INDEX idx_sync_change_actor
          ON sync_change_journal(origin_actor_id,actor_sequence);

        CREATE TABLE sync_write_context (
          id INTEGER PRIMARY KEY CHECK(id=1),
          group_uid TEXT NOT NULL
        );

        CREATE TABLE sync_apply_context (
          id INTEGER PRIMARY KEY CHECK(id=1)
        );

        CREATE TABLE sync_incoming_receipts (
          change_uid TEXT PRIMARY KEY,
          peer_id TEXT NOT NULL,
          disposition TEXT NOT NULL
            CHECK(disposition IN ('applied','kept_local')),
          received_at TEXT NOT NULL
        );

        CREATE TABLE sync_conflicts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          peer_id TEXT NOT NULL,
          change_uid TEXT NOT NULL UNIQUE,
          group_uid TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          entity_uid TEXT NOT NULL,
          envelope_json TEXT NOT NULL,
          local_vector_json TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'unresolved'
            CHECK(status IN ('unresolved','resolved_local','resolved_remote')),
          created_at TEXT NOT NULL
        );

        CREATE TABLE sync_peers (
          peer_id TEXT PRIMARY KEY,
          display_name TEXT NOT NULL,
          identity_fingerprint TEXT NOT NULL,
          trusted INTEGER NOT NULL DEFAULT 1,
          last_successful_sync_at TEXT,
          last_attempted_sync_at TEXT,
          last_error TEXT
        );

        CREATE TABLE sync_peer_acknowledgements (
          peer_id TEXT NOT NULL REFERENCES sync_peers(peer_id) ON DELETE CASCADE,
          actor_id TEXT NOT NULL,
          actor_sequence INTEGER NOT NULL,
          updated_at TEXT NOT NULL,
          PRIMARY KEY(peer_id,actor_id)
        );

        CREATE INDEX idx_sync_conflicts_status
          ON sync_conflicts(status,created_at);
        CREATE INDEX idx_sync_receipts_peer
          ON sync_incoming_receipts(peer_id,received_at);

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

  void _createLegacySyncTriggers(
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

  void _createSyncTriggers(String table, String entityType, String keyColumn) {
    final keyNew = 'CAST(NEW.$keyColumn AS TEXT)';
    final keyOld = 'CAST(OLD.$keyColumn AS TEXT)';
    final actor = syncActorId;
    final escapedTable = table.replaceAll('"', '""');
    final columns = db
        .select('PRAGMA table_info("$escapedTable")')
        .map((row) => row['name'].toString())
        .toList(growable: false);

    String payloadSql(String alias) {
      final arguments = <String>[];
      for (final column in columns) {
        final jsonKey = column.replaceAll("'", "''");
        final sqlColumn = column.replaceAll('"', '""');
        arguments
          ..add("'$jsonKey'")
          ..add('$alias."$sqlColumn"');
      }
      return 'json_object(${arguments.join(',')})';
    }

    final payloadNew = payloadSql('NEW');
    final payloadOld = payloadSql('OLD');
    final groupSql =
        "COALESCE((SELECT group_uid FROM sync_write_context WHERE id=1),"
        "lower(hex(randomblob(16))))";
    final baseVectorSql =
        "COALESCE((SELECT json_group_object(actor_id,actor_sequence) "
        "FROM sync_entity_versions "
        "WHERE entity_uid=sync_metadata.uid),'{}')";

    db.execute('DROP TRIGGER IF EXISTS sync_${table}_insert');
    db.execute('DROP TRIGGER IF EXISTS sync_${table}_update');
    db.execute('DROP TRIGGER IF EXISTS sync_${table}_delete');

    String nextSequenceSql() =>
        "COALESCE((SELECT MAX(actor_sequence)+1 FROM sync_change_journal "
        "WHERE origin_actor_id='$actor'),1)";

    db.execute('''
      CREATE TRIGGER sync_${table}_insert AFTER INSERT ON $table
      WHEN NOT EXISTS (SELECT 1 FROM sync_apply_context WHERE id=1)
      BEGIN
        INSERT INTO sync_metadata(
          entity_type,local_key,uid,created_at,updated_at,revision,deleted,
          last_actor_id,last_actor_sequence
        ) VALUES(
          '$entityType',$keyNew,lower(hex(randomblob(16))),
          strftime('%Y-%m-%dT%H:%M:%fZ','now'),
          strftime('%Y-%m-%dT%H:%M:%fZ','now'),1,0,NULL,0
        )
        ON CONFLICT(entity_type,local_key) DO UPDATE SET
          updated_at=excluded.updated_at,
          revision=sync_metadata.revision+1,
          deleted=0;

        INSERT INTO sync_change_journal(
          change_uid,group_uid,entity_type,entity_uid,local_key,operation,
          origin_actor_id,actor_sequence,base_revision,entity_revision,
          base_vector_json,payload_version,payload_json,created_at
        )
        SELECT
          lower(hex(randomblob(16))),$groupSql,
          '$entityType',uid,$keyNew,'insert','$actor',
          ${nextSequenceSql()},revision-1,revision,$baseVectorSql,1,$payloadNew,
          strftime('%Y-%m-%dT%H:%M:%fZ','now')
        FROM sync_metadata
        WHERE entity_type='$entityType' AND local_key=$keyNew;

        UPDATE sync_metadata
        SET last_actor_id='$actor',
            last_actor_sequence=(
              SELECT actor_sequence FROM sync_change_journal
              WHERE id=last_insert_rowid()
            )
        WHERE entity_type='$entityType' AND local_key=$keyNew;

        INSERT INTO sync_entity_versions(entity_uid,actor_id,actor_sequence)
        SELECT uid,'$actor',last_actor_sequence
        FROM sync_metadata
        WHERE entity_type='$entityType' AND local_key=$keyNew
        ON CONFLICT(entity_uid,actor_id) DO UPDATE SET
          actor_sequence=excluded.actor_sequence;
      END;
    ''');

    db.execute('''
      CREATE TRIGGER sync_${table}_update AFTER UPDATE ON $table
      WHEN NOT EXISTS (SELECT 1 FROM sync_apply_context WHERE id=1)
      BEGIN
        UPDATE sync_metadata
        SET updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now'),
            revision=revision+1,
            deleted=0
        WHERE entity_type='$entityType' AND local_key=$keyNew;

        INSERT INTO sync_change_journal(
          change_uid,group_uid,entity_type,entity_uid,local_key,operation,
          origin_actor_id,actor_sequence,base_revision,entity_revision,
          base_vector_json,payload_version,payload_json,created_at
        )
        SELECT
          lower(hex(randomblob(16))),$groupSql,
          '$entityType',uid,$keyNew,'update','$actor',
          ${nextSequenceSql()},revision-1,revision,$baseVectorSql,1,$payloadNew,
          strftime('%Y-%m-%dT%H:%M:%fZ','now')
        FROM sync_metadata
        WHERE entity_type='$entityType' AND local_key=$keyNew;

        UPDATE sync_metadata
        SET last_actor_id='$actor',
            last_actor_sequence=(
              SELECT actor_sequence FROM sync_change_journal
              WHERE id=last_insert_rowid()
            )
        WHERE entity_type='$entityType' AND local_key=$keyNew;

        INSERT INTO sync_entity_versions(entity_uid,actor_id,actor_sequence)
        SELECT uid,'$actor',last_actor_sequence
        FROM sync_metadata
        WHERE entity_type='$entityType' AND local_key=$keyNew
        ON CONFLICT(entity_uid,actor_id) DO UPDATE SET
          actor_sequence=excluded.actor_sequence;
      END;
    ''');

    db.execute('''
      CREATE TRIGGER sync_${table}_delete AFTER DELETE ON $table
      WHEN NOT EXISTS (SELECT 1 FROM sync_apply_context WHERE id=1)
      BEGIN
        UPDATE sync_metadata
        SET updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now'),
            revision=revision+1,
            deleted=1
        WHERE entity_type='$entityType' AND local_key=$keyOld;

        INSERT INTO sync_change_journal(
          change_uid,group_uid,entity_type,entity_uid,local_key,operation,
          origin_actor_id,actor_sequence,base_revision,entity_revision,
          base_vector_json,payload_version,payload_json,created_at
        )
        SELECT
          lower(hex(randomblob(16))),$groupSql,
          '$entityType',uid,$keyOld,'delete','$actor',
          ${nextSequenceSql()},revision-1,revision,$baseVectorSql,1,$payloadOld,
          strftime('%Y-%m-%dT%H:%M:%fZ','now')
        FROM sync_metadata
        WHERE entity_type='$entityType' AND local_key=$keyOld;

        UPDATE sync_metadata
        SET last_actor_id='$actor',
            last_actor_sequence=(
              SELECT actor_sequence FROM sync_change_journal
              WHERE id=last_insert_rowid()
            )
        WHERE entity_type='$entityType' AND local_key=$keyOld;

        INSERT INTO sync_entity_versions(entity_uid,actor_id,actor_sequence)
        SELECT uid,'$actor',last_actor_sequence
        FROM sync_metadata
        WHERE entity_type='$entityType' AND local_key=$keyOld
        ON CONFLICT(entity_uid,actor_id) DO UPDATE SET
          actor_sequence=excluded.actor_sequence;
      END;
    ''');
  }

  void _dropAllSyncTriggers() {
    for (final spec in LocalDatabase._syncTriggerSpecs) {
      final table = spec.$1;
      db.execute('DROP TRIGGER IF EXISTS sync_${table}_insert');
      db.execute('DROP TRIGGER IF EXISTS sync_${table}_update');
      db.execute('DROP TRIGGER IF EXISTS sync_${table}_delete');
    }
  }

  void _recreateAllSyncTriggers() {
    for (final spec in LocalDatabase._syncTriggerSpecs) {
      _createSyncTriggers(spec.$1, spec.$2, spec.$3);
    }
  }

  void _migrateV1ToV2() {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        'ALTER TABLE settings ADD COLUMN bank_balance_correction_threshold_cents INTEGER NOT NULL DEFAULT 1',
      );
      db.execute(
        "ALTER TABLE one_off_transactions ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'",
      );
      db.execute(
        'ALTER TABLE one_off_transactions ADD COLUMN account_id INTEGER',
      );
      db.execute(
        'ALTER TABLE one_off_transactions ADD COLUMN external_reference TEXT',
      );
      db.execute(
        "ALTER TABLE one_off_transactions ADD COLUMN match_state TEXT NOT NULL DEFAULT 'not_applicable'",
      );
      db.execute(
        'ALTER TABLE one_off_transactions ADD COLUMN matched_recurring_payment_id INTEGER',
      );
      db.execute(
        'ALTER TABLE one_off_transactions ADD COLUMN matched_scheduled_date TEXT',
      );
      db.execute(
        "ALTER TABLE balance_anchors ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'",
      );
      db.execute(
        'ALTER TABLE balance_anchors ADD COLUMN correction_cents INTEGER',
      );
      db.execute(
        'ALTER TABLE balance_anchors ADD COLUMN source_account_id INTEGER',
      );
      db.execute(
        "ALTER TABLE balance_accounts ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'",
      );
      db.execute('ALTER TABLE balance_accounts ADD COLUMN provider_key TEXT');
      db.execute(
        'ALTER TABLE balance_accounts ADD COLUMN provider_account_ref TEXT',
      );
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
      db.execute(
        "CREATE UNIQUE INDEX idx_bank_transaction_external ON one_off_transactions(account_id,external_reference) WHERE source_type='bank' AND external_reference IS NOT NULL",
      );
      db.execute(
        'CREATE INDEX idx_balance_reconciliation_date ON balance_reconciliations(reconciliation_date)',
      );
      _createLegacySyncTriggers(
        'balance_reconciliations',
        'balance_reconciliation',
        'id',
      );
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
      db.execute(
        "ALTER TABLE one_off_transactions ADD COLUMN provider_status TEXT NOT NULL DEFAULT 'booked'",
      );
      db.execute(
        'ALTER TABLE one_off_transactions ADD COLUMN observed_at TEXT',
      );
      db.execute(
        'ALTER TABLE one_off_transactions ADD COLUMN provider_booked_at TEXT',
      );
      db.execute(
        'ALTER TABLE one_off_transactions ADD COLUMN sync_batch_id INTEGER',
      );
      db.execute('ALTER TABLE balance_anchors ADD COLUMN effective_at TEXT');
      db.execute(
        'ALTER TABLE balance_anchors ADD COLUMN source_sync_batch_id INTEGER',
      );
      db.execute(
        "ALTER TABLE balance_account_entries ADD COLUMN source_type TEXT NOT NULL DEFAULT 'manual'",
      );
      db.execute(
        'ALTER TABLE balance_account_entries ADD COLUMN source_sync_batch_id INTEGER',
      );
      db.execute(
        'ALTER TABLE balance_reconciliations ADD COLUMN effective_at TEXT',
      );
      db.execute(
        'ALTER TABLE balance_reconciliations ADD COLUMN observed_at TEXT',
      );
      db.execute(
        'ALTER TABLE balance_reconciliations ADD COLUMN sync_batch_id INTEGER',
      );
      db.execute(
        'ALTER TABLE balance_reconciliations ADD COLUMN balance_type TEXT',
      );
      db.execute(
        'ALTER TABLE balance_reconciliations ADD COLUMN provider_key TEXT',
      );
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
      db.execute(
        'CREATE INDEX idx_bank_pending_account ON bank_pending_transactions(account_id,transaction_date)',
      );
      db.execute(
        'CREATE INDEX idx_bank_sync_connection ON bank_sync_batches(connection_ref,started_at)',
      );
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
      _createLegacySyncTriggers('debt_repayments', 'debt_repayment', 'id');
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
      final settingsColumns = _columnNames(db, 'settings');
      if (!settingsColumns.contains('currency_code')) {
        db.execute(
          "ALTER TABLE settings ADD COLUMN currency_code "
          "TEXT NOT NULL DEFAULT 'GBP'",
        );
        db.execute(
          "UPDATE settings SET currency_code=CASE currency_symbol "
          "WHEN '€' THEN 'EUR' WHEN '\$' THEN 'USD' ELSE 'GBP' END "
          "WHERE id=1",
        );
      }
      db.execute('PRAGMA user_version = 6');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateV6ToV7() {
    db.execute('BEGIN IMMEDIATE');
    try {
      final syncColumns = _columnNames(db, 'sync_metadata');
      if (!syncColumns.contains('last_actor_id')) {
        db.execute('ALTER TABLE sync_metadata ADD COLUMN last_actor_id TEXT');
      }
      if (!syncColumns.contains('last_actor_sequence')) {
        db.execute(
          'ALTER TABLE sync_metadata ADD COLUMN last_actor_sequence '
          'INTEGER NOT NULL DEFAULT 0',
        );
      }
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_entity_versions (
          entity_uid TEXT NOT NULL,
          actor_id TEXT NOT NULL,
          actor_sequence INTEGER NOT NULL,
          PRIMARY KEY(entity_uid,actor_id)
        )
      ''');
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_change_journal (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          change_uid TEXT NOT NULL UNIQUE,
          group_uid TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          entity_uid TEXT NOT NULL,
          local_key TEXT NOT NULL,
          operation TEXT NOT NULL
            CHECK(operation IN ('insert','update','delete')),
          origin_actor_id TEXT NOT NULL,
          actor_sequence INTEGER NOT NULL,
          base_revision INTEGER NOT NULL,
          entity_revision INTEGER NOT NULL,
          base_vector_json TEXT NOT NULL DEFAULT '{}',
          payload_version INTEGER NOT NULL DEFAULT 1,
          payload_json TEXT,
          created_at TEXT NOT NULL,
          UNIQUE(origin_actor_id,actor_sequence)
        )
      ''');
      db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sync_change_entity '
        'ON sync_change_journal(entity_uid,id)',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sync_change_actor '
        'ON sync_change_journal(origin_actor_id,actor_sequence)',
      );
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_write_context (
          id INTEGER PRIMARY KEY CHECK(id=1),
          group_uid TEXT NOT NULL
        )
      ''');

      db.execute('''
        INSERT OR IGNORE INTO sync_entity_versions(
          entity_uid,actor_id,actor_sequence
        )
        SELECT uid,'legacy',revision
        FROM sync_metadata
      ''');
      db.execute(
        "UPDATE sync_metadata SET "
        "last_actor_id='legacy',last_actor_sequence=revision",
      );

      for (final spec in const <(String, String, String)>[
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
      ]) {
        _createSyncTriggers(spec.$1, spec.$2, spec.$3);
      }

      db.execute('PRAGMA user_version = 7');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateV7ToV8() {
    db.execute('BEGIN IMMEDIATE');
    try {
      final journalColumns = _columnNames(db, 'sync_change_journal');
      if (!journalColumns.contains('base_vector_json')) {
        db.execute(
          "ALTER TABLE sync_change_journal ADD COLUMN "
          "base_vector_json TEXT NOT NULL DEFAULT '{}'",
        );
      }
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_write_context (
          id INTEGER PRIMARY KEY CHECK(id=1),
          group_uid TEXT NOT NULL
        )
      ''');
      db.execute('DELETE FROM sync_write_context');
      _recreateAllSyncTriggers();
      db.execute('PRAGMA user_version = 8');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _migrateV8ToV9() {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_apply_context (
          id INTEGER PRIMARY KEY CHECK(id=1)
        )
      ''');
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_incoming_receipts (
          change_uid TEXT PRIMARY KEY,
          peer_id TEXT NOT NULL,
          disposition TEXT NOT NULL
            CHECK(disposition IN ('applied','kept_local')),
          received_at TEXT NOT NULL
        )
      ''');
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_conflicts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          peer_id TEXT NOT NULL,
          change_uid TEXT NOT NULL UNIQUE,
          group_uid TEXT NOT NULL,
          entity_type TEXT NOT NULL,
          entity_uid TEXT NOT NULL,
          envelope_json TEXT NOT NULL,
          local_vector_json TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'unresolved'
            CHECK(status IN ('unresolved','resolved_local','resolved_remote')),
          created_at TEXT NOT NULL
        )
      ''');
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_peers (
          peer_id TEXT PRIMARY KEY,
          display_name TEXT NOT NULL,
          identity_fingerprint TEXT NOT NULL,
          trusted INTEGER NOT NULL DEFAULT 1,
          last_successful_sync_at TEXT,
          last_attempted_sync_at TEXT,
          last_error TEXT
        )
      ''');
      db.execute('''
        CREATE TABLE IF NOT EXISTS sync_peer_acknowledgements (
          peer_id TEXT NOT NULL REFERENCES sync_peers(peer_id) ON DELETE CASCADE,
          actor_id TEXT NOT NULL,
          actor_sequence INTEGER NOT NULL,
          updated_at TEXT NOT NULL,
          PRIMARY KEY(peer_id,actor_id)
        )
      ''');
      db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sync_conflicts_status '
        'ON sync_conflicts(status,created_at)',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS idx_sync_receipts_peer '
        'ON sync_incoming_receipts(peer_id,received_at)',
      );
      db.execute('DELETE FROM sync_apply_context');
      _recreateAllSyncTriggers();
      db.execute('PRAGMA user_version = 9');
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
        case 5:
          _migrateV5ToV6();
          version = 6;
          break;
        case 6:
          _migrateV6ToV7();
          version = 7;
          break;
        case 7:
          _migrateV7ToV8();
          version = 8;
          break;
        case 8:
          _migrateV8ToV9();
          version = 9;
          break;
        default:
          throw StateError(
            'No database migration is registered from schema version $version.',
          );
      }
    }
  }
}

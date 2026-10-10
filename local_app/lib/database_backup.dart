part of 'database.dart';

/// Restore validation, backup verification and encrypted exports.
extension LocalDatabaseBackup on LocalDatabase {
  Set<String> _columnNames(Database database, String table) => database
      .select('PRAGMA table_info("$table")')
      .map((row) => row['name'].toString())
      .toSet();

  List<String> _tableSchemaSignature(Database database, String table) {
    final columns = database
        .select('PRAGMA table_info("$table")')
        .map(
          (row) =>
              '${row['cid']}|${row['name']}|${row['type']}|'
              '${row['notnull']}|${row['dflt_value']}|${row['pk']}',
        )
        .toList();

    final foreignKeys =
        database
            .select('PRAGMA foreign_key_list("$table")')
            .map(
              (row) =>
                  'fk|${row['table']}|${row['from']}|${row['to']}|'
                  '${row['on_update']}|${row['on_delete']}',
            )
            .toList()
          ..sort();

    final uniqueIndexes = <String>[];
    for (final row in database.select('PRAGMA index_list("$table")')) {
      if ((row['unique'] as int? ?? 0) != 1) continue;
      final name = row['name'].toString();
      final indexed = database
          .select('PRAGMA index_info("$name")')
          .map((indexRow) => indexRow['name'].toString())
          .join(',');
      uniqueIndexes.add('unique|$indexed');
    }
    uniqueIndexes.sort();

    return <String>[...columns, ...foreignKeys, ...uniqueIndexes];
  }

  void _requireColumns(Database source, String table, Set<String> required) {
    final tables = source.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
      [table],
    );
    if (tables.isEmpty) {
      throw FormatException('Backup is missing required table $table.');
    }
    final actual = _columnNames(source, table);
    if (!actual.containsAll(required)) {
      final missing = required.difference(actual).toList()..sort();
      throw FormatException(
        'Backup table $table is missing required column(s): '
        '${missing.join(', ')}.',
      );
    }
  }

  void _validateRestoreSource(Database source, int version) {
    final integrity = source
        .select('PRAGMA integrity_check')
        .expand((row) => row.keys.map((key) => '${row[key]}'))
        .toList();
    if (integrity.length != 1 || integrity.single.toLowerCase() != 'ok') {
      throw FormatException(
        'Backup integrity check failed: ${integrity.join('; ')}',
      );
    }
    final foreign = source.select('PRAGMA foreign_key_check');
    if (foreign.isNotEmpty) {
      throw FormatException(
        'Backup foreign-key check failed with ${foreign.length} issue(s).',
      );
    }
    if (version < 1 || version > currentDatabaseSchemaVersion) {
      throw const FormatException(
        'This backup is not from a supported Money Calendar database format.',
      );
    }

    const baseRequired = <String, Set<String>>{
      'settings': {
        'id',
        'currency_symbol',
        'date_format',
        'region',
        'layout_style',
      },
      'recurring_payments': {
        'id',
        'name',
        'amount_cents',
        'frequency',
        'active',
      },
      'payment_occurrences': {
        'id',
        'occurrence_date',
        'name',
        'amount_cents',
        'direction',
      },
      'one_off_transactions': {
        'id',
        'transaction_date',
        'name',
        'amount_cents',
        'direction',
      },
      'balance_anchors': {'id', 'anchor_date', 'total_cents'},
      'balance_accounts': {
        'id',
        'name',
        'account_type',
        'account_kind',
        'active',
      },
      'balance_account_entries': {
        'id',
        'account_id',
        'anchor_date',
        'account_type',
        'account_name',
        'account_kind',
        'amount_cents',
      },
      'debts': {
        'id',
        'name',
        'original_balance_cents',
        'default_payment_cents',
        'payment_frequency',
        'payment_start_date',
        'active',
      },
      'debt_repayments': {
        'id',
        'debt_id',
        'payment_date',
        'amount_cents',
        'status',
      },
      'debt_payment_changes': {
        'id',
        'debt_id',
        'effective_date',
        'payment_cents',
      },
      'debt_balance_anchors': {'id', 'debt_id', 'anchor_date', 'balance_cents'},
      'bank_holidays': {'holiday_date', 'name'},
      'sync_metadata': {
        'entity_type',
        'local_key',
        'uid',
        'revision',
        'deleted',
      },
    };
    for (final entry in baseRequired.entries) {
      _requireColumns(source, entry.key, entry.value);
    }

    if (version >= 2) {
      _requireColumns(source, 'balance_reconciliations', {
        'id',
        'reconciliation_date',
        'account_kind',
        'calculated_cents',
        'reported_cents',
        'correction_cents',
        'source_type',
        'applied',
      });
      _requireColumns(source, 'one_off_transactions', {
        ...baseRequired['one_off_transactions']!,
        'source_type',
        'account_id',
        'external_reference',
        'match_state',
        'matched_recurring_payment_id',
        'matched_scheduled_date',
      });
      _requireColumns(source, 'balance_anchors', {
        ...baseRequired['balance_anchors']!,
        'source_type',
        'correction_cents',
        'source_account_id',
      });
    }

    if (version >= 3) {
      _requireColumns(source, 'one_off_transactions', {
        ...baseRequired['one_off_transactions']!,
        'provider_status',
        'observed_at',
        'provider_booked_at',
        'sync_batch_id',
      });
      _requireColumns(source, 'balance_anchors', {
        ...baseRequired['balance_anchors']!,
        'effective_at',
        'source_sync_batch_id',
      });
      _requireColumns(source, 'balance_account_entries', {
        ...baseRequired['balance_account_entries']!,
        'source_type',
        'source_sync_batch_id',
      });
    }

    if (version >= 6) {
      _requireColumns(source, 'settings', {
        ...baseRequired['settings']!,
        'currency_code',
      });
    }

    if (version >= 7) {
      _requireColumns(source, 'sync_metadata', {
        'entity_type',
        'local_key',
        'uid',
        'revision',
        'deleted',
        'last_actor_id',
        'last_actor_sequence',
      });
      _requireColumns(source, 'sync_entity_versions', {
        'entity_uid',
        'actor_id',
        'actor_sequence',
      });
      _requireColumns(source, 'sync_change_journal', {
        'change_uid',
        'group_uid',
        'entity_type',
        'entity_uid',
        'local_key',
        'operation',
        'origin_actor_id',
        'actor_sequence',
        'base_revision',
        'entity_revision',
        'payload_version',
        'payload_json',
        'created_at',
      });
    }

    if (version >= 8) {
      _requireColumns(source, 'sync_change_journal', {'base_vector_json'});
      _requireColumns(source, 'sync_write_context', {'id', 'group_uid'});
    }

    if (version == currentDatabaseSchemaVersion) {
      const exactTables = <String>[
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
        'sync_entity_versions',
        'sync_change_journal',
        'sync_write_context',
        'audit_log',
      ];
      for (final table in exactTables) {
        final sourceSignature = _tableSchemaSignature(source, table);
        final liveSignature = _tableSchemaSignature(db, table);
        if (sourceSignature.join('\n') != liveSignature.join('\n')) {
          throw FormatException(
            'Current-schema backup table $table does not match the '
            'Money Calendar schema.',
          );
        }
      }
    }

    final settingsRows =
        source
                .select('SELECT COUNT(*) AS n FROM settings WHERE id=1')
                .single['n']
            as int? ??
        0;
    if (settingsRows != 1) {
      throw const FormatException('Backup settings state is incomplete.');
    }
    if (version == currentDatabaseSchemaVersion) {
      final references = LocalDatabase._financialReferenceIssues(source);
      final domain = LocalDatabase._financialDomainIssues(source);
      if (references.isNotEmpty || domain.isNotEmpty) {
        throw FormatException(
          'Backup financial validation failed: '
          '${[...references, ...domain].join('; ')}',
        );
      }
    }
  }

  void restoreFromBackup(
    String backupPath, {
    String? passphrase,
    bool restorePreferences = true,
  }) {
    final restoreDb = _openBackupDatabase(backupPath, passphrase: passphrase);
    try {
      final version =
          (restoreDb.select('PRAGMA user_version').first['user_version']
              as int?) ??
          0;
      _validateRestoreSource(restoreDb, version);

      final previousSnapshot = _financialSnapshot;
      db.execute('BEGIN');
      try {
        _dropAllSyncTriggers();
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
        db.execute('DELETE FROM sync_write_context');
        db.execute('DELETE FROM sync_change_journal');
        db.execute('DELETE FROM sync_entity_versions');
        db.execute('DELETE FROM sync_metadata');
        db.execute('DELETE FROM audit_log');

        _copyCommonColumnsFrom(restoreDb, 'sync_metadata');
        _copyCommonColumnsFrom(restoreDb, 'sync_entity_versions');
        _copyCommonColumnsFrom(restoreDb, 'sync_change_journal');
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
          _copyCommonColumnsFrom(restoreDb, table);
        }

        final sourceVersionTables = restoreDb
            .select("SELECT name FROM sqlite_master WHERE type='table'")
            .map((row) => row['name'].toString())
            .toSet();
        if (!sourceVersionTables.contains('sync_entity_versions')) {
          db.execute('''
            INSERT OR IGNORE INTO sync_entity_versions(
              entity_uid,actor_id,actor_sequence
            )
            SELECT uid,'legacy',revision FROM sync_metadata
          ''');
          db.execute(
            "UPDATE sync_metadata SET "
            "last_actor_id='legacy',last_actor_sequence=revision "
            "WHERE last_actor_id IS NULL",
          );
        }

        // Bank credentials and live consent state are deliberately not part of
        // database restore. Preserve non-secret provider/account identifiers as
        // reconnect context, but restored accounts must never appear connected.
        db.execute(
          "UPDATE balance_accounts "
          "SET source_type='manual',connection_ref=NULL "
          "WHERE source_type='connected' OR connection_ref IS NOT NULL",
        );

        if (restorePreferences) {
          const restorable = <String>[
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
          final sourceColumns = restoreDb
              .select('PRAGMA table_info(settings)')
              .map((r) => r['name'].toString())
              .toSet();
          final columns = restorable.where(sourceColumns.contains).toList();
          if (columns.isNotEmpty) {
            final rows = restoreDb.select(
              'SELECT ${columns.join(',')} FROM settings WHERE id=1',
            );
            if (rows.isNotEmpty) {
              for (final column in columns) {
                db.execute('UPDATE settings SET $column=? WHERE id=1', [
                  rows.first[column],
                ]);
              }
            }
          }
          if (!sourceColumns.contains('currency_code') &&
              sourceColumns.contains('currency_symbol')) {
            final rows = restoreDb.select(
              'SELECT currency_symbol FROM settings WHERE id=1',
            );
            if (rows.isNotEmpty) {
              final symbol = rows.first['currency_symbol']?.toString() ?? '£';
              final code = symbol == '€'
                  ? 'EUR'
                  : symbol == String.fromCharCode(36)
                  ? 'USD'
                  : 'GBP';
              db.execute(
                'UPDATE settings SET currency_code=?,currency_symbol=? WHERE id=1',
                [code, symbol],
              );
            }
          }
        }
        // Decode before committing: structurally valid SQLite values can still
        // be unusable by the app (for example text in an INTEGER money column).
        final restoredSnapshot = _validatedFinancialSnapshot('Backup');
        _recreateAllSyncTriggers();
        _auditFinancialMutation(
          'restore',
          'database',
          'current-schema recovery',
        );
        db.execute('COMMIT');
        _financialSnapshot = restoredSnapshot;
      } catch (_) {
        db.execute('ROLLBACK');
        _financialSnapshot = previousSnapshot;
        rethrow;
      }
    } finally {
      restoreDb.close();
    }
  }

  Database _openBackupDatabase(String backupPath, {String? passphrase}) {
    final file = File(backupPath);
    if (!file.existsSync()) {
      throw const FormatException('Backup file does not exist.');
    }

    Database? source;
    final key = encryptionHexKey;
    if (key != null) {
      try {
        source = sqlite3.open(backupPath, mode: OpenMode.readOnly);
        source.execute("PRAGMA hexkey='$key'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      } catch (_) {
        try {
          source?.close();
        } catch (_) {}
        source = null;
      }
    }

    if (passphrase != null && passphrase.isNotEmpty) {
      final escaped = passphrase.replaceAll("'", "''");

      // Profile v1 pins the historical sqlite3mc defaults explicitly. Try
      // that first for deterministic future compatibility.
      try {
        source = sqlite3.open(backupPath, mode: OpenMode.readOnly);
        LocalDatabase._applyRecoveryBackupProfile(source);
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        LocalDatabase._validateRecoveryBackupProfileMetadata(source);
        return source;
      } catch (_) {
        try {
          source?.close();
        } catch (_) {}
        source = null;
      }

      // Backward compatibility for Recovery Backups created before profiles
      // were recorded. These relied on the sqlite3mc defaults of that build.
      try {
        source = sqlite3.open(backupPath, mode: OpenMode.readOnly);
        source.execute("PRAGMA key='$escaped'");
        source.select('SELECT count(*) AS n FROM sqlite_master');
        LocalDatabase._validateRecoveryBackupProfileMetadata(source);
        return source;
      } catch (_) {
        try {
          source?.close();
        } catch (_) {}
        source = null;
      }
    }

    if (key == null && passphrase == null) {
      try {
        source = sqlite3.open(backupPath, mode: OpenMode.readOnly);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        return source;
      } catch (_) {
        try {
          source?.close();
        } catch (_) {}
      }
    }

    throw const FormatException(
      'Backup is encrypted with another key or is not a readable Money Calendar backup.',
    );
  }

  void verifyCreatedBackup(String backupPath, {String? passphrase}) {
    final source = _openBackupDatabase(backupPath, passphrase: passphrase);
    try {
      final version =
          (source.select('PRAGMA user_version').first['user_version']
              as int?) ??
          0;
      if (version != currentDatabaseSchemaVersion) {
        throw FormatException(
          'New backup schema $version does not match the current schema '
          '$currentDatabaseSchemaVersion.',
        );
      }

      // Reuse the same strict current-schema contract as restore rather than
      // maintaining a weaker, drifting list of backup tables.
      _validateRestoreSource(source, version);
      if (passphrase != null && passphrase.isNotEmpty) {
        LocalDatabase._validateCreatedRecoveryBackupManifest(source);
      }

      final referenceIssues = LocalDatabase._financialReferenceIssues(source);
      if (referenceIssues.isNotEmpty) {
        throw FormatException('Backup contains ${referenceIssues.join('; ')}.');
      }

      // Decode the backup independently before accepting it. SQLite can hold
      // values with unexpected dynamic types even when its structure and
      // integrity checks pass; those values must not become a recovery point.
      try {
        LocalDatabase._(
          source,
          backupPath,
          encryptionHexKey,
          syncActorId,
        )._loadFinancialSnapshot();
      } catch (_) {
        throw const FormatException(
          'Backup financial records could not be read safely.',
        );
      }
    } finally {
      source.close();
    }
  }

  Map<String, int> inspectBackupCounts(
    String backupPath, {
    String? passphrase,
  }) {
    final source = _openBackupDatabase(backupPath, passphrase: passphrase);
    try {
      final tables = source
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((r) => r['name'].toString())
          .toSet();
      const required = {
        'settings',
        'recurring_payments',
        'balance_anchors',
        'debts',
        'debt_repayments',
        'sync_metadata',
      };
      final version =
          (source.select('PRAGMA user_version').first['user_version']
              as int?) ??
          0;
      if (version < 1 ||
          version > currentDatabaseSchemaVersion ||
          !tables.containsAll(required))
        throw const FormatException(
          'This is not a valid Money Calendar backup.',
        );
      _validateRestoreSource(source, version);
      int count(String table) =>
          (source.select('SELECT COUNT(*) AS n FROM $table').first['n']
              as int?) ??
          0;
      int safeCount(String table) => tables.contains(table) ? count(table) : 0;
      var bankingAccounts = 0;
      if (tables.contains('balance_accounts')) {
        final accountColumns = source
            .select('PRAGMA table_info(balance_accounts)')
            .map((row) => row['name'].toString())
            .toSet();
        final predicates = <String>[];
        if (accountColumns.contains('source_type')) {
          predicates.add("source_type='connected'");
        }
        if (accountColumns.contains('provider_key')) {
          predicates.add("(provider_key IS NOT NULL AND provider_key<>'')");
        }
        if (accountColumns.contains('provider_account_ref')) {
          predicates.add(
            "(provider_account_ref IS NOT NULL AND provider_account_ref<>'')",
          );
        }
        if (accountColumns.contains('connection_ref')) {
          predicates.add("(connection_ref IS NOT NULL AND connection_ref<>'')");
        }
        if (predicates.isNotEmpty) {
          bankingAccounts =
              (source
                      .select(
                        'SELECT COUNT(*) AS n FROM balance_accounts WHERE ${predicates.join(' OR ')}',
                      )
                      .first['n']
                  as int?) ??
              0;
        }
      }
      return {
        'schema_version': version,
        'recurring': count('recurring_payments'),
        'payment_occurrences': safeCount('payment_occurrences'),
        'one_offs': safeCount('one_off_transactions'),
        'balances': count('balance_anchors'),
        'accounts': safeCount('balance_accounts'),
        'account_entries': safeCount('balance_account_entries'),
        'reconciliations': safeCount('balance_reconciliations'),
        'debts': count('debts'),
        'repayments': count('debt_repayments'),
        'debt_payment_changes': safeCount('debt_payment_changes'),
        'debt_balance_anchors': safeCount('debt_balance_anchors'),
        'holidays': safeCount('bank_holidays'),
        'banking_accounts': bankingAccounts,
      };
    } finally {
      source.close();
    }
  }

  void _copyCommonColumnsFrom(Database sourceDb, String table) {
    final exists = sourceDb.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
      [table],
    ).isNotEmpty;
    if (!exists) return;
    final local = db
        .select('PRAGMA table_info($table)')
        .map((r) => r['name'].toString())
        .toSet();
    final source = sourceDb
        .select('PRAGMA table_info($table)')
        .map((r) => r['name'].toString())
        .toSet();
    final common = local.where(source.contains).toList();
    if (common.isEmpty) return;

    String q(String value) => '"${value.replaceAll('"', '""')}"';
    final columns = common.map(q).join(',');
    final placeholders = List.filled(common.length, '?').join(',');
    final rows = sourceDb.select('SELECT $columns FROM ${q(table)}');
    for (final row in rows) {
      db.execute('INSERT INTO ${q(table)} ($columns) VALUES ($placeholders)', [
        for (final column in common) row[column],
      ]);
    }
  }

  Future<void> exportPortableCopy(String targetPath, String passphrase) async {
    if (passphrase.runes.length <
        LocalDatabase.recoveryBackupMinimumPassphraseCharacters) {
      throw const FormatException(
        'Recovery Backup passphrase must be at least 15 characters.',
      );
    }
    final target = File(targetPath);
    if (await target.exists()) await target.delete();
    final out = sqlite3.open(targetPath);
    try {
      LocalDatabase._applyRecoveryBackupProfile(out);
      final escaped = passphrase.replaceAll("'", "''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute(
        'UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 '
        'WHERE id=1',
      );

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

      out.execute('''
        CREATE TABLE recovery_backup_metadata (
          id INTEGER PRIMARY KEY CHECK(id=1),
          profile_version INTEGER NOT NULL,
          cipher TEXT NOT NULL,
          kdf_iter INTEGER NOT NULL,
          legacy_mode INTEGER NOT NULL,
          plaintext_header_size INTEGER NOT NULL,
          manifest_version INTEGER NOT NULL,
          app_version TEXT NOT NULL,
          build_code INTEGER NOT NULL,
          package_id TEXT NOT NULL,
          schema_version INTEGER NOT NULL,
          excludes_pin_verifier INTEGER NOT NULL,
          excludes_live_banking INTEGER NOT NULL,
          created_at TEXT NOT NULL
        )
      ''');
      out.execute(
        'INSERT INTO recovery_backup_metadata('
        'id,profile_version,cipher,kdf_iter,legacy_mode,'
        'plaintext_header_size,manifest_version,app_version,build_code,'
        'package_id,schema_version,excludes_pin_verifier,'
        'excludes_live_banking,created_at'
        ') VALUES(1,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          LocalDatabase.recoveryBackupProfileVersion,
          LocalDatabase.recoveryBackupCipher,
          LocalDatabase.recoveryBackupKdfIterations,
          LocalDatabase.recoveryBackupLegacyMode,
          LocalDatabase.recoveryBackupPlaintextHeaderSize,
          LocalDatabase.recoveryBackupManifestVersion,
          appDisplayVersion,
          appBuildCode,
          androidPackageId,
          currentDatabaseSchemaVersion,
          1,
          1,
          DateTime.now().toUtc().toIso8601String(),
        ],
      );

      out.select('SELECT count(*) AS n FROM sqlite_master');
    } finally {
      out.close();
    }
  }

  Future<void> exportEncryptedCopy(String targetPath) async {
    final key = encryptionHexKey;
    if (key == null) {
      throw StateError('Encrypted backup requires an encrypted live database.');
    }
    final sourcePath = path;
    await Isolate.run<void>(() async {
      final target = File(targetPath);
      if (await target.exists()) await target.delete();
      final source = sqlite3.open(sourcePath, mode: OpenMode.readOnly);
      Database? out;
      try {
        LocalDatabase._applyDatabaseKey(source, key);
        source.select('SELECT count(*) AS n FROM sqlite_master');
        out = sqlite3.open(targetPath);
        LocalDatabase._applyDatabaseKey(out, key);
        await source.backup(out).drain();
        out.select('SELECT count(*) AS n FROM sqlite_master');
      } finally {
        try {
          out?.close();
        } catch (_) {}
        source.close();
      }
    });
  }
}

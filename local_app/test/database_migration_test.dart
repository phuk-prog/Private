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

  test('schema 8 migrates sync apply/conflict state to schema 9', () async {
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
    expect(migrated.schemaVersion, 9);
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
  });
}

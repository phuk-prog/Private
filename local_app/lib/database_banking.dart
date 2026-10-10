part of 'database.dart';

/// Read-only connected banking: matches, reconciliations, pending rows and connections.
extension LocalDatabaseBanking on LocalDatabase {
  OneOffTransaction? bankTransactionByExternalReference(
    int accountId,
    String externalReference,
  ) {
    for (final tx in oneOffs()) {
      if (tx.sourceType == 'bank' &&
          tx.accountId == accountId &&
          tx.externalReference == externalReference)
        return tx;
    }
    return null;
  }

  void setBankTransactionMatch(
    int transactionId, {
    required String matchState,
    int? recurringPaymentId,
    DateTime? scheduledDate,
  }) {
    db.execute(
      "UPDATE one_off_transactions SET match_state=?,matched_recurring_payment_id=?,matched_scheduled_date=? WHERE id=? AND source_type='bank'",
      [
        matchState,
        recurringPaymentId,
        scheduledDate == null ? null : _date(scheduledDate),
        transactionId,
      ],
    );
    _auditFinancialMutation(
      'update',
      'bank_transaction_match',
      transactionId.toString(),
    );
  }

  int recordBalanceReconciliation(BalanceReconciliationRecord record) {
    db.execute(
      'INSERT INTO balance_reconciliations(reconciliation_date,account_id,account_kind,calculated_cents,reported_cents,correction_cents,source_type,applied,note,effective_at,observed_at,sync_batch_id,balance_type,provider_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        _date(record.date),
        record.accountId,
        record.accountKind,
        record.calculatedCents,
        record.reportedCents,
        record.correctionCents,
        record.sourceType,
        record.applied ? 1 : 0,
        record.note,
        _timestamp(record.effectiveAt),
        _timestamp(record.observedAt),
        record.syncBatchId,
        record.balanceType,
        record.providerKey,
      ],
    );
    final id = db.lastInsertRowId;
    _auditFinancialMutation(
      'insert',
      'balance_reconciliation',
      _date(record.date),
    );
    return id;
  }

  List<BalanceReconciliationRecord> balanceReconciliations({int? accountId}) {
    final rows = accountId == null
        ? db.select(
            'SELECT * FROM balance_reconciliations ORDER BY reconciliation_date,id',
          )
        : db.select(
            'SELECT * FROM balance_reconciliations WHERE account_id=? ORDER BY reconciliation_date,id',
            [accountId],
          );
    return rows
        .map(
          (row) => BalanceReconciliationRecord(
            id: row['id'] as int,
            date: _parseDate(row['reconciliation_date']),
            accountId: row['account_id'] as int?,
            accountKind: row['account_kind'] as String,
            calculatedCents: row['calculated_cents'] as int,
            reportedCents: row['reported_cents'] as int,
            correctionCents: row['correction_cents'] as int,
            sourceType: (row['source_type'] as String?) ?? 'bank',
            applied: (row['applied'] as int) == 1,
            note: row['note'] as String?,
            createdAt: row['created_at'] == null
                ? null
                : DateTime.tryParse(row['created_at'].toString()),
            effectiveAt: _parseTimestamp(row['effective_at']),
            observedAt: _parseTimestamp(row['observed_at']),
            syncBatchId: row['sync_batch_id'] as int?,
            balanceType: row['balance_type'] as String?,
            providerKey: row['provider_key'] as String?,
          ),
        )
        .toList(growable: false);
  }

  List<BankPendingTransaction> bankPendingTransactions({int? accountId}) {
    final rows = accountId == null
        ? db.select(
            'SELECT * FROM bank_pending_transactions ORDER BY transaction_date,id',
          )
        : db.select(
            'SELECT * FROM bank_pending_transactions WHERE account_id=? ORDER BY transaction_date,id',
            [accountId],
          );
    return rows
        .map(
          (row) => BankPendingTransaction(
            id: row['id'] as int,
            accountId: row['account_id'] as int,
            externalReference: row['external_reference'] as String,
            date: _parseDate(row['transaction_date']),
            name: row['name'] as String,
            amountCents: row['amount_cents'] as int,
            direction: row['direction'] as String,
            category: (row['category'] as String?) ?? 'Other',
            iconKey: (row['icon_key'] as String?) ?? 'repeat',
            observedAt: _parseTimestamp(row['observed_at'])!,
            providerUpdatedAt: _parseTimestamp(row['provider_updated_at']),
            syncBatchId: row['sync_batch_id'] as int?,
            providerStatus: (row['provider_status'] as String?) ?? 'pending',
          ),
        )
        .toList(growable: false);
  }

  void upsertBankPendingTransaction(BankPendingTransaction transaction) {
    validatePaymentAmountDirection(
      transaction.amountCents,
      transaction.direction,
    );
    db.execute(
      '''INSERT INTO bank_pending_transactions(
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
      provider_status=excluded.provider_status''',
      [
        transaction.accountId,
        transaction.externalReference,
        _date(transaction.date),
        transaction.name,
        transaction.amountCents,
        transaction.direction,
        transaction.category,
        transaction.iconKey,
        _timestamp(transaction.observedAt),
        _timestamp(transaction.providerUpdatedAt),
        transaction.syncBatchId,
        transaction.providerStatus,
      ],
    );
  }

  void deleteBankPendingTransaction(int accountId, String externalReference) {
    db.execute(
      'DELETE FROM bank_pending_transactions WHERE account_id=? AND external_reference=?',
      [accountId, externalReference],
    );
  }

  int deleteStaleBankPendingTransactions(DateTime observedBefore) {
    final cutoff = _timestamp(observedBefore)!;
    final count =
        (db.select(
              'SELECT COUNT(*) AS n FROM bank_pending_transactions WHERE observed_at<?',
              [cutoff],
            ).first['n']
            as int?) ??
        0;
    if (count > 0) {
      db.execute('DELETE FROM bank_pending_transactions WHERE observed_at<?', [
        cutoff,
      ]);
    }
    return count;
  }

  List<BankConnectionState> bankConnectionStates() {
    return db
        .select(
          'SELECT * FROM bank_connection_states ORDER BY provider_key,connection_ref',
        )
        .map(
          (row) => BankConnectionState(
            connectionRef: row['connection_ref'] as String,
            providerKey: row['provider_key'] as String,
            status: (row['status'] as String?) ?? 'active',
            consentExpiresAt: _parseTimestamp(row['consent_expires_at']),
            lastSuccessfulSyncAt: _parseTimestamp(
              row['last_successful_sync_at'],
            ),
            nextRetryAt: _parseTimestamp(row['next_retry_at']),
            failureCount: (row['failure_count'] as int?) ?? 0,
            lastErrorCode: row['last_error_code'] as String?,
            disconnectedAt: _parseTimestamp(row['disconnected_at']),
          ),
        )
        .toList(growable: false);
  }

  BankConnectionState? bankConnectionState(String connectionRef) {
    final rows = db.select(
      'SELECT * FROM bank_connection_states WHERE connection_ref=?',
      [connectionRef],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return BankConnectionState(
      connectionRef: row['connection_ref'] as String,
      providerKey: row['provider_key'] as String,
      status: (row['status'] as String?) ?? 'active',
      consentExpiresAt: _parseTimestamp(row['consent_expires_at']),
      lastSuccessfulSyncAt: _parseTimestamp(row['last_successful_sync_at']),
      nextRetryAt: _parseTimestamp(row['next_retry_at']),
      failureCount: (row['failure_count'] as int?) ?? 0,
      lastErrorCode: row['last_error_code'] as String?,
      disconnectedAt: _parseTimestamp(row['disconnected_at']),
    );
  }

  void upsertBankConnectionState(BankConnectionState state) {
    db.execute(
      '''INSERT INTO bank_connection_states(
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
      disconnected_at=excluded.disconnected_at''',
      [
        state.connectionRef,
        state.providerKey,
        state.status,
        _timestamp(state.consentExpiresAt),
        _timestamp(state.lastSuccessfulSyncAt),
        _timestamp(state.nextRetryAt),
        state.failureCount,
        state.lastErrorCode,
        _timestamp(state.disconnectedAt),
      ],
    );
  }

  int createBankSyncBatch(BankSyncBatch batch) {
    db.execute(
      '''INSERT INTO bank_sync_batches(
      provider_key,connection_ref,started_at,completed_at,status,retry_count,
      next_retry_at,error_code
    ) VALUES(?,?,?,?,?,?,?,?)''',
      [
        batch.providerKey,
        batch.connectionRef,
        _timestamp(batch.startedAt),
        _timestamp(batch.completedAt),
        batch.status,
        batch.retryCount,
        _timestamp(batch.nextRetryAt),
        batch.errorCode,
      ],
    );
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
    db.execute(
      '''UPDATE bank_sync_batches
      SET status=?,completed_at=?,retry_count=COALESCE(?,retry_count),
          next_retry_at=?,error_code=?
      WHERE id=?''',
      [
        status,
        _timestamp(completedAt),
        retryCount,
        _timestamp(nextRetryAt),
        errorCode,
        id,
      ],
    );
  }

  void disconnectBankConnection(
    String connectionRef, {
    bool deleteImportedHistory = false,
    DateTime? disconnectedAt,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final accountRows = db.select(
        'SELECT id,provider_key,linked_debt_id FROM balance_accounts WHERE connection_ref=?',
        [connectionRef],
      );
      final accountIds = accountRows.map((row) => row['id'] as int).toList();
      final linkedDebtIds = accountRows
          .map((row) => row['linked_debt_id'] as int?)
          .whereType<int>()
          .toSet()
          .toList();
      final providerKeys = accountRows
          .map((row) => row['provider_key'] as String?)
          .whereType<String>()
          .where((value) => value.isNotEmpty)
          .toSet();
      final batchIds = db
          .select('SELECT id FROM bank_sync_batches WHERE connection_ref=?', [
            connectionRef,
          ])
          .map((row) => row['id'] as int)
          .toList();

      if (accountIds.isNotEmpty) {
        final marks = List.filled(accountIds.length, '?').join(',');
        db.execute(
          'DELETE FROM bank_pending_transactions WHERE account_id IN (' +
              marks +
              ')',
          accountIds,
        );

        if (deleteImportedHistory) {
          db.execute(
            "DELETE FROM one_off_transactions WHERE source_type='bank' AND account_id IN (" +
                marks +
                ')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_reconciliations WHERE source_type='bank' AND account_id IN (" +
                marks +
                ')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_account_entries WHERE source_type='bank' AND account_id IN (" +
                marks +
                ')',
            accountIds,
          );
          db.execute(
            "DELETE FROM balance_anchors WHERE source_type='bank' AND source_account_id IN (" +
                marks +
                ')',
            accountIds,
          );
        }
      }

      if (deleteImportedHistory && batchIds.isNotEmpty) {
        final marks = List.filled(batchIds.length, '?').join(',');
        db.execute(
          "DELETE FROM balance_anchors WHERE source_type='bank' AND source_sync_batch_id IN (" +
              marks +
              ')',
          batchIds,
        );
        db.execute(
          "DELETE FROM balance_reconciliations WHERE source_type='bank' AND sync_batch_id IN (" +
              marks +
              ')',
          batchIds,
        );
      }

      if (deleteImportedHistory && linkedDebtIds.isNotEmpty) {
        final marks = List.filled(linkedDebtIds.length, '?').join(',');
        db.execute(
          "DELETE FROM debt_balance_anchors WHERE note='Connected bank balance correction' AND debt_id IN (" +
              marks +
              ')',
          linkedDebtIds,
        );
      }

      db.execute(
        "UPDATE balance_accounts SET source_type='manual',provider_key=NULL,"
        "provider_account_ref=NULL,connection_ref=NULL WHERE connection_ref=?",
        [connectionRef],
      );
      db.execute('DELETE FROM bank_sync_batches WHERE connection_ref=?', [
        connectionRef,
      ]);

      final when = _timestamp(disconnectedAt ?? DateTime.now().toUtc());
      final stateRows = db.select(
        'SELECT provider_key FROM bank_connection_states WHERE connection_ref=?',
        [connectionRef],
      );
      if (stateRows.isEmpty) {
        final providerKey = providerKeys.isEmpty
            ? 'unknown'
            : providerKeys.first;
        db.execute(
          '''INSERT INTO bank_connection_states(
            connection_ref,provider_key,status,next_retry_at,failure_count,
            last_error_code,disconnected_at
          ) VALUES(?,?,'disconnected',NULL,0,NULL,?)''',
          [connectionRef, providerKey, when],
        );
      } else {
        db.execute(
          '''UPDATE bank_connection_states
            SET status='disconnected',next_retry_at=NULL,failure_count=0,
                last_error_code=NULL,disconnected_at=?
            WHERE connection_ref=?''',
          [when, connectionRef],
        );
      }

      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _auditFinancialMutation('update', 'bank_connection', connectionRef);
  }
}

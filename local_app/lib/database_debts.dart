part of 'database.dart';

/// Debts, repayments, payment changes and debt balance anchors.
extension LocalDatabaseDebts on LocalDatabase {
  int insertDebt(
    String name,
    int originalBalanceCents,
    int defaultPaymentCents, {
    String paymentFrequency = 'monthly',
    required DateTime paymentStartDate,
    int? customEvery,
    String? customUnit,
  }) {
    db.execute(
      'INSERT INTO debts(name,original_balance_cents,default_payment_cents,payment_frequency,payment_start_date,custom_every,custom_unit,active) VALUES(?,?,?,?,?,?,?,1)',
      [
        name,
        originalBalanceCents,
        defaultPaymentCents,
        paymentFrequency,
        _date(paymentStartDate),
        customEvery,
        customUnit,
      ],
    );
    final id = db.lastInsertRowId;
    _auditFinancialMutation('insert', 'debt', name);
    return id;
  }

  bool debtHasFinancialHistory(int debtId) {
    final row = db
        .select(
          '''SELECT (
        (SELECT COUNT(*) FROM debt_repayments WHERE debt_id=?) +
        (SELECT COUNT(*) FROM debt_payment_changes WHERE debt_id=?) +
        (SELECT COUNT(*) FROM debt_balance_anchors WHERE debt_id=?)
      ) AS n''',
          [debtId, debtId, debtId],
        )
        .single;
    return ((row['n'] as int?) ?? 0) > 0;
  }

  void updateDebt(Debt d) {
    final id = d.id;
    if (id == null) return;
    final current = db.select(
      'SELECT original_balance_cents FROM debts WHERE id=?',
      [id],
    );
    if (current.isEmpty) throw StateError('Debt no longer exists.');
    final original = debtHasFinancialHistory(id)
        ? current.single['original_balance_cents'] as int
        : d.originalBalanceCents;
    db.execute(
      'UPDATE debts SET name=?,original_balance_cents=?,default_payment_cents=?,'
      'payment_frequency=?,payment_start_date=?,custom_every=?,custom_unit=?,'
      'active=? WHERE id=?',
      [
        d.name,
        original,
        d.defaultPaymentCents,
        d.paymentFrequency,
        _date(d.paymentStartDate),
        d.customEvery,
        d.customUnit,
        d.active ? 1 : 0,
        id,
      ],
    );
    _auditFinancialMutation('update', 'debt', id.toString());
  }

  int insertRepayment(
    int debtId,
    DateTime date,
    int amountCents, {
    String status = 'recorded',
  }) {
    db.execute(
      'INSERT INTO debt_repayments('
      'debt_id,payment_date,amount_cents,status'
      ') VALUES(?,?,?,?)',
      [debtId, _date(date), amountCents, status],
    );
    final id = db.lastInsertRowId;
    _auditFinancialMutation('insert', 'debt_repayment', id.toString());
    return id;
  }

  void updateRepayment(
    int repaymentId, {
    required DateTime date,
    required int amountCents,
    required String status,
  }) {
    db.execute(
      'UPDATE debt_repayments SET '
      'payment_date=?,amount_cents=?,status=? WHERE id=?',
      [_date(date), amountCents, status, repaymentId],
    );
    _auditFinancialMutation('update', 'debt_repayment', repaymentId.toString());
  }

  void deleteRepaymentById(int repaymentId) {
    db.execute('DELETE FROM debt_repayments WHERE id=?', [repaymentId]);
    _auditFinancialMutation('delete', 'debt_repayment', repaymentId.toString());
  }

  void upsertDebtPaymentChange(
    int debtId,
    DateTime effectiveDate,
    int paymentCents,
  ) {
    final dateKey = _date(effectiveDate);
    final resurrectionId = _resurrectionIdForDebtPaymentChange(debtId, dateKey);
    db.execute(
      'INSERT INTO debt_payment_changes('
      'id,debt_id,effective_date,payment_cents'
      ') VALUES(?,?,?,?) '
      'ON CONFLICT(debt_id,effective_date) DO UPDATE SET '
      'payment_cents=excluded.payment_cents',
      [resurrectionId, debtId, dateKey, paymentCents],
    );
    _auditFinancialMutation('update', 'debt_payment_change', debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute(
      'DELETE FROM debt_payment_changes '
      'WHERE debt_id=? AND effective_date=?',
      [debtId, _date(effectiveDate)],
    );
    _auditFinancialMutation('delete', 'debt_payment_change', debtId.toString());
  }

  void upsertDebtBalanceAnchor(
    int debtId,
    DateTime date,
    int balanceCents, {
    String? note,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try {
      _beginSyncWriteGroup();
      _upsertDebtBalanceAnchorRow(debtId, date, balanceCents, note: note);
      db.execute(
        'UPDATE balance_account_entries SET amount_cents=? '
        'WHERE anchor_date=? AND account_id IN '
        '(SELECT id FROM balance_accounts '
        'WHERE linked_debt_id=? AND active=1)',
        [-balanceCents.abs(), _date(date), debtId],
      );
      _auditFinancialMutation(
        'update',
        'debt_balance_anchor',
        debtId.toString(),
      );
      _endSyncWriteGroup();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void deleteDebtBalanceAnchor(int debtId, DateTime date) {
    db.execute(
      'DELETE FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId, _date(date)],
    );
    _auditFinancialMutation('delete', 'debt_balance_anchor', debtId.toString());
  }

  DeletedDebtSnapshot deleteDebtForUndo(int id) {
    final debt = debts().firstWhere(
      (item) => item.id == id,
      orElse: () => throw StateError('Debt does not exist.'),
    );
    final linkedAccountIds = db
        .select(
          'SELECT id FROM balance_accounts '
          'WHERE linked_debt_id=? ORDER BY id',
          [id],
        )
        .map((row) => row['id'] as int)
        .toList(growable: false);

    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        'UPDATE balance_accounts SET linked_debt_id=NULL '
        'WHERE linked_debt_id=?',
        [id],
      );
      db.execute('DELETE FROM debt_repayments WHERE debt_id=?', [id]);
      db.execute('DELETE FROM debt_payment_changes WHERE debt_id=?', [id]);
      db.execute('DELETE FROM debt_balance_anchors WHERE debt_id=?', [id]);
      db.execute('DELETE FROM debts WHERE id=?', [id]);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _auditFinancialMutation('delete', 'debt', id.toString());
    return DeletedDebtSnapshot(debt: debt, linkedAccountIds: linkedAccountIds);
  }

  void restoreDeletedDebt(DeletedDebtSnapshot snapshot) {
    final debt = snapshot.debt;
    final id = debt.id;
    if (id == null) {
      throw ArgumentError('Deleted debt snapshot has no stable id.');
    }
    if (db.select('SELECT 1 FROM debts WHERE id=?', [id]).isNotEmpty) {
      throw StateError('Debt identity is already in use.');
    }

    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        '''INSERT INTO debts(
          id,name,original_balance_cents,default_payment_cents,
          payment_frequency,payment_start_date,custom_every,custom_unit,active
        ) VALUES(?,?,?,?,?,?,?,?,?)''',
        [
          id,
          debt.name,
          debt.originalBalanceCents,
          debt.defaultPaymentCents,
          debt.paymentFrequency,
          _date(debt.paymentStartDate),
          debt.customEvery,
          debt.customUnit,
          debt.active ? 1 : 0,
        ],
      );

      for (final repayment in debt.repayments) {
        final repaymentId = repayment.id;
        if (repaymentId == null) {
          throw StateError('Deleted repayment has no stable id.');
        }
        db.execute(
          '''INSERT INTO debt_repayments(
            id,debt_id,payment_date,amount_cents,status
          ) VALUES(?,?,?,?,?)''',
          [
            repaymentId,
            id,
            _date(repayment.date),
            repayment.amountCents,
            repayment.status,
          ],
        );
      }

      for (final change in debt.paymentChanges) {
        final changeId = change.id;
        if (changeId == null) {
          throw StateError('Deleted payment change has no stable id.');
        }
        db.execute(
          '''INSERT INTO debt_payment_changes(
            id,debt_id,effective_date,payment_cents
          ) VALUES(?,?,?,?)''',
          [changeId, id, _date(change.effectiveDate), change.paymentCents],
        );
      }

      for (final anchor in debt.balanceAnchors) {
        final anchorId = anchor.id;
        if (anchorId == null) {
          throw StateError('Deleted debt balance anchor has no stable id.');
        }
        db.execute(
          '''INSERT INTO debt_balance_anchors(
            id,debt_id,anchor_date,balance_cents,note
          ) VALUES(?,?,?,?,?)''',
          [anchorId, id, _date(anchor.date), anchor.balanceCents, anchor.note],
        );
      }

      for (final accountId in snapshot.linkedAccountIds) {
        db.execute(
          'UPDATE balance_accounts SET linked_debt_id=? '
          'WHERE id=? AND linked_debt_id IS NULL',
          [id, accountId],
        );
      }

      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _auditFinancialMutation('restore', 'debt', id.toString());
  }

  void deleteDebt(int id) {
    deleteDebtForUndo(id);
  }
}

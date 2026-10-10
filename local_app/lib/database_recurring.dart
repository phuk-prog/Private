part of 'database.dart';

/// Recurring payments, frozen history and holidays.
extension LocalDatabaseRecurring on LocalDatabase {
  void addRecurring(RecurringPayment r) {
    validatePaymentAmountDirection(r.amountCents, r.direction);
    db.execute(
      '''INSERT INTO recurring_payments(name,amount_cents,direction,category,icon_key,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active,frozen_through)
      VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
      [
        r.name,
        r.amountCents,
        r.direction,
        r.category,
        r.iconKey,
        r.frequency,
        r.dueDay,
        r.startDate == null ? null : _date(r.startDate!),
        r.endDate == null ? null : _date(r.endDate!),
        r.workingDayRule,
        r.customEvery,
        r.customUnit,
        r.active ? 1 : 0,
        r.frozenThrough == null ? null : _date(r.frozenThrough!),
      ],
    );
    _auditFinancialMutation('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null)
      throw ArgumentError('Recurring payment id is required for update');
    validatePaymentAmountDirection(r.amountCents, r.direction);
    db.execute(
      '''UPDATE recurring_payments
      SET name=?, amount_cents=?, direction=?, category=?, icon_key=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?, frozen_through=?
      WHERE id=?''',
      [
        r.name,
        r.amountCents,
        r.direction,
        r.category,
        r.iconKey,
        r.frequency,
        r.dueDay,
        r.startDate == null ? null : _date(r.startDate!),
        r.endDate == null ? null : _date(r.endDate!),
        r.workingDayRule,
        r.customEvery,
        r.customUnit,
        r.active ? 1 : 0,
        r.frozenThrough == null ? null : _date(r.frozenThrough!),
        r.id,
      ],
    );
    _auditFinancialMutation('update', 'recurring_payment', r.name);
  }

  void _insertFrozenRecurringOccurrences(
    int recurringId,
    Iterable<PaymentOccurrence> occurrences,
  ) {
    for (final occurrence in occurrences) {
      validatePaymentAmountDirection(
        occurrence.amountCents,
        occurrence.direction,
      );
      db.execute(
        '''INSERT OR IGNORE INTO payment_occurrences(
          recurring_payment_id,occurrence_date,name,amount_cents,
          direction,category,icon_key
        ) VALUES(?,?,?,?,?,?,?)''',
        [
          recurringId,
          _date(occurrence.date),
          occurrence.name,
          occurrence.amountCents,
          occurrence.direction,
          occurrence.category,
          occurrence.iconKey,
        ],
      );
    }
  }

  void freezeRecurringHistory(
    RecurringPayment recurring,
    Iterable<PaymentOccurrence> occurrences,
    DateTime through,
  ) {
    final id = recurring.id;
    if (id == null) return;
    db.execute('BEGIN IMMEDIATE');
    try {
      _insertFrozenRecurringOccurrences(id, occurrences);
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?', [
        _date(through),
        id,
      ]);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _invalidateFinancialSnapshot();
    _auditFinancialMutation(
      'freeze',
      'recurring_payment',
      id.toString() + ' through ' + _date(through),
    );
  }

  void updateRecurringWithFrozenHistory(
    RecurringPayment original,
    RecurringPayment updated,
    Iterable<PaymentOccurrence> occurrences,
    DateTime through,
  ) {
    final id = updated.id;
    if (original.id != id) {
      throw ArgumentError(
        'Recurring update must preserve the original identity',
      );
    }
    if (id == null) throw ArgumentError('Recurring payment id is required');
    validatePaymentAmountDirection(updated.amountCents, updated.direction);
    db.execute('BEGIN IMMEDIATE');
    try {
      _insertFrozenRecurringOccurrences(id, occurrences);
      db.execute(
        '''UPDATE recurring_payments
           SET name=?,amount_cents=?,direction=?,category=?,icon_key=?,
               frequency=?,due_day=?,start_date=?,end_date=?,
               working_day_rule=?,custom_every=?,custom_unit=?,active=?,
               frozen_through=?
           WHERE id=?''',
        [
          updated.name,
          updated.amountCents,
          updated.direction,
          updated.category,
          updated.iconKey,
          updated.frequency,
          updated.dueDay,
          updated.startDate == null ? null : _date(updated.startDate!),
          updated.endDate == null ? null : _date(updated.endDate!),
          updated.workingDayRule,
          updated.customEvery,
          updated.customUnit,
          updated.active ? 1 : 0,
          _date(through),
          id,
        ],
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _invalidateFinancialSnapshot();
    _auditFinancialMutation('update', 'recurring_payment', id.toString());
  }

  List<int> deleteRecurringWithFrozenHistory(
    RecurringPayment recurring,
    Iterable<PaymentOccurrence> occurrences,
    DateTime through,
  ) {
    final id = recurring.id;
    if (id == null) throw ArgumentError('Recurring payment id is required');
    final occurrenceIds = <int>[];
    db.execute('BEGIN IMMEDIATE');
    try {
      _insertFrozenRecurringOccurrences(id, occurrences);
      db.execute('UPDATE recurring_payments SET frozen_through=? WHERE id=?', [
        _date(through),
        id,
      ]);
      occurrenceIds.addAll(
        db
            .select(
              'SELECT id FROM payment_occurrences '
              'WHERE recurring_payment_id=? ORDER BY id',
              [id],
            )
            .map((row) => row['id'] as int),
      );
      // Keep historical occurrences linked to the original logical recurring
      // identity. There is intentionally no foreign-key constraint here: the
      // source rule may be deleted while its immutable history remains.
      db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _invalidateFinancialSnapshot();
    _auditFinancialMutation('delete', 'recurring_payment', id.toString());
    return occurrenceIds;
  }

  void restoreRecurring(RecurringPayment recurring) {
    restoreDeletedRecurring(recurring, occurrenceIds: const <int>[]);
  }

  void restoreDeletedRecurring(
    RecurringPayment recurring, {
    required Iterable<int> occurrenceIds,
  }) {
    final id = recurring.id;
    if (id == null) throw ArgumentError('Recurring payment id is required');
    validatePaymentAmountDirection(recurring.amountCents, recurring.direction);
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        '''INSERT INTO recurring_payments(
          id,name,amount_cents,direction,category,icon_key,frequency,due_day,
          start_date,end_date,working_day_rule,custom_every,custom_unit,
          active,frozen_through
        ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
        [
          id,
          recurring.name,
          recurring.amountCents,
          recurring.direction,
          recurring.category,
          recurring.iconKey,
          recurring.frequency,
          recurring.dueDay,
          recurring.startDate == null ? null : _date(recurring.startDate!),
          recurring.endDate == null ? null : _date(recurring.endDate!),
          recurring.workingDayRule,
          recurring.customEvery,
          recurring.customUnit,
          recurring.active ? 1 : 0,
          recurring.frozenThrough == null
              ? null
              : _date(recurring.frozenThrough!),
        ],
      );
      for (final occurrenceId in occurrenceIds) {
        db.execute(
          'UPDATE payment_occurrences SET recurring_payment_id=? WHERE id=? '
          'AND recurring_payment_id IS NULL',
          [id, occurrenceId],
        );
      }

      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _invalidateFinancialSnapshot();
    _auditFinancialMutation('restore', 'recurring_payment', id.toString());
  }

  void insertHoliday(DateTime d, String name) {
    db.execute(
      'INSERT INTO bank_holidays(holiday_date,name) VALUES(?,?) '
      'ON CONFLICT(holiday_date) DO UPDATE SET name=excluded.name',
      [_date(d), name],
    );
    _invalidateFinancialSnapshot();
  }
}

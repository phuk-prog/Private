import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'models.dart';

String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime _parseDate(Object? v) => DateTime.parse(v.toString());

class LocalDatabase {
  final Database db;
  final String path;

  LocalDatabase._(this.db, this.path);

  static Future<LocalDatabase> open() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final path = '${dir.path}${Platform.pathSeparator}money_calendar.sqlite';
    final db = sqlite3.open(path);
    db.execute('PRAGMA foreign_keys = ON');
    final store = LocalDatabase._(db, path);
    store._migrate();
    return store;
  }

  void _migrate() {
    db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        id INTEGER PRIMARY KEY CHECK(id=1),
        low_balance_threshold_cents INTEGER NOT NULL DEFAULT 10000,
        imported_from_excel INTEGER NOT NULL DEFAULT 0
      );
      INSERT OR IGNORE INTO settings(id) VALUES(1);

      CREATE TABLE IF NOT EXISTS recurring_payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        frequency TEXT NOT NULL,
        due_day INTEGER,
        start_date TEXT,
        end_date TEXT,
        working_day_rule TEXT NOT NULL DEFAULT 'exact',
        active INTEGER NOT NULL DEFAULT 1
      );

      CREATE TABLE IF NOT EXISTS one_off_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        transaction_date TEXT NOT NULL,
        name TEXT NOT NULL,
        amount_cents INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS balance_anchors (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        anchor_date TEXT NOT NULL UNIQUE,
        total_cents INTEGER NOT NULL,
        note TEXT
      );

      CREATE TABLE IF NOT EXISTS debts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        original_balance_cents INTEGER NOT NULL,
        default_payment_cents INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1
      );

      CREATE TABLE IF NOT EXISTS debt_repayments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        debt_id INTEGER NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
        payment_date TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'planned'
      );

      CREATE TABLE IF NOT EXISTS bank_holidays (
        holiday_date TEXT PRIMARY KEY,
        name TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS audit_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        action TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        details TEXT
      );
    ''');
  }

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
      db.execute('DELETE FROM debt_repayments');
      db.execute('DELETE FROM debts');
      db.execute('DELETE FROM balance_anchors');
      db.execute('DELETE FROM one_off_transactions');
      db.execute('DELETE FROM recurring_payments');
      db.execute('DELETE FROM bank_holidays');
      db.execute('UPDATE settings SET imported_from_excel=0 WHERE id=1');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<RecurringPayment> recurringPayments() => db.select('SELECT * FROM recurring_payments ORDER BY name').map((r) => RecurringPayment(
    id: r['id'] as int,
    name: r['name'] as String,
    amountCents: r['amount_cents'] as int,
    frequency: r['frequency'] as String,
    dueDay: r['due_day'] as int?,
    startDate: r['start_date'] == null ? null : _parseDate(r['start_date']),
    endDate: r['end_date'] == null ? null : _parseDate(r['end_date']),
    workingDayRule: r['working_day_rule'] as String,
    active: (r['active'] as int) == 1,
  )).toList();

  List<OneOffTransaction> oneOffs() => db.select('SELECT * FROM one_off_transactions ORDER BY transaction_date').map((r) => OneOffTransaction(
    id: r['id'] as int,
    date: _parseDate(r['transaction_date']),
    name: r['name'] as String,
    amountCents: r['amount_cents'] as int,
  )).toList();

  List<BalanceAnchor> anchors() => db.select('SELECT * FROM balance_anchors ORDER BY anchor_date').map((r) => BalanceAnchor(
    id: r['id'] as int,
    date: _parseDate(r['anchor_date']),
    totalCents: r['total_cents'] as int,
    note: r['note'] as String?,
  )).toList();

  Set<DateTime> holidays() => db.select('SELECT holiday_date FROM bank_holidays').map((r) => _parseDate(r['holiday_date'])).toSet();

  List<Debt> debts() {
    final result = <Debt>[];
    for (final r in db.select('SELECT * FROM debts ORDER BY id')) {
      final debtId = r['id'] as int;
      final repayments = db.select('SELECT * FROM debt_repayments WHERE debt_id=? ORDER BY payment_date,id', [debtId]).map((p) => DebtRepayment(
        id: p['id'] as int,
        date: _parseDate(p['payment_date']),
        amountCents: p['amount_cents'] as int,
        status: p['status'] as String,
      )).toList();
      result.add(Debt(
        id: debtId,
        name: r['name'] as String,
        originalBalanceCents: r['original_balance_cents'] as int,
        defaultPaymentCents: r['default_payment_cents'] as int,
        active: (r['active'] as int) == 1,
        repayments: repayments,
      ));
    }
    return result;
  }

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note) VALUES(?,?,?)', [_date(a.date), a.totalCents, a.note]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents) VALUES(?,?,?)', [_date(t.date), t.name, t.amountCents]);
    _audit('insert', 'one_off', t.name);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,frequency,due_day,start_date,end_date,working_day_rule,active)
      VALUES(?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.active ? 1 : 0]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, active=?
      WHERE id=?''', [r.name, r.amountCents, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.active ? 1 : 0, r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void insertHoliday(DateTime d, String name) => db.execute('INSERT OR REPLACE INTO bank_holidays(holiday_date,name) VALUES(?,?)', [_date(d), name]);

  int insertDebt(String name, int originalBalanceCents, int defaultPaymentCents) {
    db.execute('INSERT INTO debts(name,original_balance_cents,default_payment_cents,active) VALUES(?,?,?,1)', [name, originalBalanceCents, defaultPaymentCents]);
    return db.lastInsertRowId;
  }

  void insertRepayment(int debtId, DateTime date, int amountCents, {String status = 'planned'}) {
    db.execute('INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)', [debtId, _date(date), amountCents, status]);
  }

  void deleteRecurring(int id) {
    db.execute('DELETE FROM recurring_payments WHERE id=?', [id]);
    _audit('delete', 'recurring_payment', '$id');
  }

  void restoreFromBackup(String backupPath) {
    db.execute('ATTACH DATABASE ? AS restore_db', [backupPath]);
    db.execute('BEGIN');
    try {
      db.execute('DELETE FROM debt_repayments');
      db.execute('DELETE FROM debts');
      db.execute('DELETE FROM balance_anchors');
      db.execute('DELETE FROM one_off_transactions');
      db.execute('DELETE FROM recurring_payments');
      db.execute('DELETE FROM bank_holidays');
      db.execute('DELETE FROM audit_log');

      db.execute('INSERT INTO recurring_payments SELECT * FROM restore_db.recurring_payments');
      db.execute('INSERT INTO one_off_transactions SELECT * FROM restore_db.one_off_transactions');
      db.execute('INSERT INTO balance_anchors SELECT * FROM restore_db.balance_anchors');
      db.execute('INSERT INTO debts SELECT * FROM restore_db.debts');
      db.execute('INSERT INTO debt_repayments SELECT * FROM restore_db.debt_repayments');
      db.execute('INSERT INTO bank_holidays SELECT * FROM restore_db.bank_holidays');
      db.execute('INSERT INTO audit_log SELECT * FROM restore_db.audit_log');

      final restoredSettings = db.select('SELECT low_balance_threshold_cents, imported_from_excel FROM restore_db.settings WHERE id=1');
      if (restoredSettings.isNotEmpty) {
        db.execute(
          'UPDATE settings SET low_balance_threshold_cents=?, imported_from_excel=? WHERE id=1',
          [restoredSettings.first['low_balance_threshold_cents'], restoredSettings.first['imported_from_excel']],
        );
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      db.execute('DETACH DATABASE restore_db');
    }
    _audit('restore', 'database', backupPath);
  }

  void _audit(String action, String entity, String details) {
    db.execute('INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)', [action, entity, details]);
  }

  void close() => db.dispose();
}

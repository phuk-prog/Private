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

  static Future<LocalDatabase> open({String? encryptionHexKey}) async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final path = '${dir.path}${Platform.pathSeparator}money_calendar.sqlite';
    return openAtPath(path,encryptionHexKey:encryptionHexKey);
  }

  static Future<LocalDatabase> openAtPath(String path,{String? encryptionHexKey}) async {
    final source=File(path);
    await source.parent.create(recursive:true);
    final rollback=File('${source.parent.path}${Platform.pathSeparator}money_calendar.pre_migration.sqlite');
    if(await source.exists()){
      try{
        if(await rollback.exists())await rollback.delete();
        await source.copy(rollback.path);
      }catch(_){}
    }

    Database? opened;
    try{
      opened=sqlite3.open(path);
      if(encryptionHexKey!=null){
        final existed=await source.exists() && await source.length()>0;
        if(!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(encryptionHexKey)){
          throw const FormatException('Invalid database encryption key.');
        }

        opened.execute("PRAGMA hexkey='$encryptionHexKey'");
        if(existed){
          try{
            opened.select('SELECT count(*) AS n FROM sqlite_master');
          }catch(_){
            opened.close();
            opened=sqlite3.open(path);
            try{
              opened.select('SELECT count(*) AS n FROM sqlite_master');
            }catch(_){
              throw StateError('The local database is encrypted but its device key is unavailable.');
            }

            opened.execute('PRAGMA journal_mode=DELETE');
            opened.execute("PRAGMA hexrekey='$encryptionHexKey'");
            opened.close();

            opened=sqlite3.open(path);
            opened.execute("PRAGMA hexkey='$encryptionHexKey'");
            opened.select('SELECT count(*) AS n FROM sqlite_master');
          }
        }
      }

      opened.execute('PRAGMA foreign_keys = ON');
      final store=LocalDatabase._(opened,path);
      store._migrate();
      return store;
    }catch(_){
      try{opened?.close();}catch(_){}
      if(await rollback.exists()){
        try{await rollback.copy(path);}catch(_){}
      }
      rethrow;
    }
  }

  void _migrate() {
    db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        id INTEGER PRIMARY KEY CHECK(id=1),
        low_balance_threshold_cents INTEGER NOT NULL DEFAULT 10000,
        imported_from_excel INTEGER NOT NULL DEFAULT 0,
        pin_hash TEXT,
        pin_salt TEXT,
        lock_timeout_seconds INTEGER NOT NULL DEFAULT 0,
        currency_symbol TEXT NOT NULL DEFAULT '£',
        date_format TEXT NOT NULL DEFAULT 'DD/MM/YYYY',
        region TEXT NOT NULL DEFAULT 'england_wales',
        layout_style INTEGER NOT NULL DEFAULT 0,
        last_backup_at TEXT,
        last_sync_at TEXT,
        last_sync_device TEXT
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
        custom_every INTEGER,
        custom_unit TEXT,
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

      CREATE TABLE IF NOT EXISTS balance_account_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        anchor_date TEXT NOT NULL,
        account_type TEXT NOT NULL,
        account_name TEXT NOT NULL,
        amount_cents INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS debts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        original_balance_cents INTEGER NOT NULL,
        default_payment_cents INTEGER NOT NULL DEFAULT 0,
        payment_frequency TEXT NOT NULL DEFAULT 'monthly',
        payment_start_date TEXT,
        custom_every INTEGER,
        custom_unit TEXT,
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
    _addColumnIfMissing('settings','pin_hash','TEXT');
    _addColumnIfMissing('settings','pin_salt','TEXT');
    _addColumnIfMissing('settings','lock_timeout_seconds','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','currency_symbol',"TEXT NOT NULL DEFAULT '£'");
    _addColumnIfMissing('settings','date_format',"TEXT NOT NULL DEFAULT 'DD/MM/YYYY'");
    _addColumnIfMissing('settings','region',"TEXT NOT NULL DEFAULT 'england_wales'");
    _addColumnIfMissing('settings','layout_style','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','last_backup_at','TEXT');
    _addColumnIfMissing('settings','last_sync_at','TEXT');
    _addColumnIfMissing('settings','last_sync_device','TEXT');
    _addColumnIfMissing('recurring_payments','custom_every','INTEGER');
    _addColumnIfMissing('recurring_payments','custom_unit','TEXT');
    _addColumnIfMissing('debts','payment_frequency',"TEXT NOT NULL DEFAULT 'monthly'");
    _addColumnIfMissing('debts','payment_start_date','TEXT');
    _addColumnIfMissing('debts','custom_every','INTEGER');
    _addColumnIfMissing('debts','custom_unit','TEXT');

    // Keep lookups fast as history grows and prevent duplicate debt overrides.
    db.execute('DELETE FROM debt_repayments WHERE id NOT IN (SELECT MAX(id) FROM debt_repayments GROUP BY debt_id,payment_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_recurring_active_name ON recurring_payments(active,name)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_one_off_date ON one_off_transactions(transaction_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_anchor_date ON balance_anchors(anchor_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_account_anchor_date ON balance_account_entries(anchor_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_active ON debts(active)');
    db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_debt_payment_unique ON debt_repayments(debt_id,payment_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_payment_date ON debt_repayments(payment_date)');
  }

  void _addColumnIfMissing(String table, String column, String definition) {
    final names = db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    if (!names.contains(column)) db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
  }

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  bool get pinEnabled => (db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?)?.isNotEmpty == true;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPin(String hash, String salt) { db.execute('UPDATE settings SET pin_hash=?,pin_salt=? WHERE id=1',[hash,salt]); _audit('update','security','pin_enabled'); }
  void clearPin() { db.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
      db.execute('DELETE FROM debt_repayments');
      db.execute('DELETE FROM debts');
      db.execute('DELETE FROM balance_account_entries');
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
    customEvery: r['custom_every'] as int?,
    customUnit: r['custom_unit'] as String?,
    active: (r['active'] as int) == 1,
  )).toList();

  List<OneOffTransaction> oneOffs() => db.select('SELECT * FROM one_off_transactions ORDER BY transaction_date').map((r) => OneOffTransaction(
    id: r['id'] as int,
    date: _parseDate(r['transaction_date']),
    name: r['name'] as String,
    amountCents: r['amount_cents'] as int,
  )).toList();

  bool hasAnchorOn(DateTime date) => db.select('SELECT 1 FROM balance_anchors WHERE anchor_date=? LIMIT 1',[_date(date)]).isNotEmpty;

  List<BalanceAnchor> anchors() => db.select('SELECT * FROM balance_anchors ORDER BY anchor_date').map((r) => BalanceAnchor(
    id: r['id'] as int,
    date: _parseDate(r['anchor_date']),
    totalCents: r['total_cents'] as int,
    note: r['note'] as String?,
  )).toList();

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) => db.select(
    'SELECT * FROM balance_account_entries WHERE anchor_date=? ORDER BY id', [_date(date)]
  ).map((r) => BalanceAccountEntry(
    id: r['id'] as int,
    date: _parseDate(r['anchor_date']),
    accountType: r['account_type'] as String,
    accountName: r['account_name'] as String,
    amountCents: r['amount_cents'] as int,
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
        paymentFrequency: (r['payment_frequency'] as String?) ?? 'monthly',
        paymentStartDate: r['payment_start_date'] == null ? (repayments.isNotEmpty ? repayments.first.date : DateTime.now()) : _parseDate(r['payment_start_date']),
        customEvery: r['custom_every'] as int?,
        customUnit: r['custom_unit'] as String?,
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

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries) {
    final total = entries.fold<int>(0,(sum,e)=>sum+e.amountCents);
    db.execute('BEGIN');
    try {
      db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note) VALUES(?,?,?)',[_date(date),total,'Combined account balance']);
      db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
      for(final e in entries) {
        db.execute('INSERT INTO balance_account_entries(anchor_date,account_type,account_name,amount_cents) VALUES(?,?,?,?)',[_date(date),e.accountType,e.accountName,e.amountCents]);
      }
      db.execute('COMMIT');
    } catch (_) { db.execute('ROLLBACK'); rethrow; }
    _audit('insert','balance_check',_date(date));
  }

  void addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents) VALUES(?,?,?)', [_date(t.date), t.name, t.amountCents]);
    _audit('insert', 'one_off', t.name);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active)
      VALUES(?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?
      WHERE id=?''', [r.name, r.amountCents, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void insertHoliday(DateTime d, String name) => db.execute('INSERT OR REPLACE INTO bank_holidays(holiday_date,name) VALUES(?,?)', [_date(d), name]);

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

  void upsertRepayment(int debtId, DateTime date, int amountCents, {String status='override'}) {
    db.execute('DELETE FROM debt_repayments WHERE debt_id=? AND payment_date=?',[debtId,_date(date)]);
    db.execute('INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',[debtId,_date(date),amountCents,status]);
  }
  void insertRepayment(int debtId, DateTime date, int amountCents, {String status='override'}) => upsertRepayment(debtId,date,amountCents,status:status);
  void deleteRepayment(int debtId, DateTime date) => db.execute('DELETE FROM debt_repayments WHERE debt_id=? AND payment_date=?',[debtId,_date(date)]);
  void deleteDebt(int id) { db.execute('DELETE FROM debts WHERE id=?',[id]); _audit('delete','debt','$id'); }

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
      db.execute('DELETE FROM balance_account_entries');
      db.execute('DELETE FROM balance_anchors');
      db.execute('DELETE FROM one_off_transactions');
      db.execute('DELETE FROM recurring_payments');
      db.execute('DELETE FROM bank_holidays');
      db.execute('DELETE FROM audit_log');

      for (final table in [
        'recurring_payments',
        'one_off_transactions',
        'balance_anchors',
        'balance_account_entries',
        'debts',
        'debt_repayments',
        'bank_holidays',
        'audit_log'
      ]) {
        _copyCommonColumns(table);
      }

      final sourceSettings=db.select('PRAGMA restore_db.table_info(settings)').map((r)=>r['name'].toString()).toSet();
      final restorable=<String>[
        'low_balance_threshold_cents','imported_from_excel','currency_symbol','date_format','region','layout_style'
      ].where(sourceSettings.contains).toList();
      if(restorable.isNotEmpty){
        final row=db.select('SELECT ${restorable.join(',')} FROM restore_db.settings WHERE id=1');
        if(row.isNotEmpty){
          for(final column in restorable){
            db.execute('UPDATE settings SET $column=? WHERE id=1',[row.first[column]]);
          }
        }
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

  void _copyCommonColumns(String table) {
    final exists = db.select("SELECT name FROM restore_db.sqlite_master WHERE type='table' AND name=?", [table]).isNotEmpty;
    if (!exists) return;
    final local = db.select('PRAGMA table_info($table)').map((r) => r['name'].toString()).toSet();
    final source = db.select('PRAGMA restore_db.table_info($table)').map((r) => r['name'].toString()).toSet();
    final common = local.where(source.contains).toList();
    if (common.isEmpty) return;
    String q(String value) => '"${value.replaceAll('"', '""')}"';
    final columns = common.map(q).join(',');
    db.execute('INSERT INTO ${q(table)} ($columns) SELECT $columns FROM restore_db.${q(table)}');
  }

  void _audit(String action, String entity, String details) {
    db.execute('INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)', [action, entity, details]);
  }

  Future<void> exportPortableCopy(String targetPath) async {
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      await db.backup(out).drain<void>();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL WHERE id=1');
    }finally{
      out.close();
    }
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}
).hasMatch(encryptionHexKey))throw const FormatException('Invalid database encryption key.');
        opened.execute("PRAGMA hexkey='$encryptionHexKey'");
        if(existed){
          try{
            opened.select('SELECT count(*) AS n FROM sqlite_master');
          }catch(_){
            // Existing v0.3 databases are plaintext. Re-open without a key,
            // verify them, then encrypt in-place with the protected device key.
            opened.close();
            opened=sqlite3.open(path);
            try{
              opened.select('SELECT count(*) AS n FROM sqlite_master');
            }catch(e){
              throw StateError('The local database is encrypted but its device key is unavailable.');
            }
            opened.execute('PRAGMA journal_mode=DELETE');
            opened.execute("PRAGMA hexrekey='$encryptionHexKey'");
            opened.close();
            opened=sqlite3.open(path);
            opened.execute("PRAGMA hexkey='$encryptionHexKey'");
            opened.select('SELECT count(*) AS n FROM sqlite_master');
          }
        }
      }
      opened.execute('PRAGMA foreign_keys = ON');
      final store = LocalDatabase._(opened, path);
      store._migrate();
      return store;
    }catch(e){
      try{opened?.close();}catch(_){}
      if(await rollback.exists()){
        try{await rollback.copy(path);}catch(_){}
      }
      rethrow;
    }
  }

  void _migrate() {
    db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        id INTEGER PRIMARY KEY CHECK(id=1),
        low_balance_threshold_cents INTEGER NOT NULL DEFAULT 10000,
        imported_from_excel INTEGER NOT NULL DEFAULT 0,
        pin_hash TEXT,
        pin_salt TEXT,
        lock_timeout_seconds INTEGER NOT NULL DEFAULT 0,
        currency_symbol TEXT NOT NULL DEFAULT '£',
        date_format TEXT NOT NULL DEFAULT 'DD/MM/YYYY',
        region TEXT NOT NULL DEFAULT 'england_wales',
        layout_style INTEGER NOT NULL DEFAULT 0,
        last_backup_at TEXT,
        last_sync_at TEXT,
        last_sync_device TEXT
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
        custom_every INTEGER,
        custom_unit TEXT,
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

      CREATE TABLE IF NOT EXISTS balance_account_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        anchor_date TEXT NOT NULL,
        account_type TEXT NOT NULL,
        account_name TEXT NOT NULL,
        amount_cents INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS debts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        original_balance_cents INTEGER NOT NULL,
        default_payment_cents INTEGER NOT NULL DEFAULT 0,
        payment_frequency TEXT NOT NULL DEFAULT 'monthly',
        payment_start_date TEXT,
        custom_every INTEGER,
        custom_unit TEXT,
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
    _addColumnIfMissing('settings','pin_hash','TEXT');
    _addColumnIfMissing('settings','pin_salt','TEXT');
    _addColumnIfMissing('settings','lock_timeout_seconds','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','currency_symbol',"TEXT NOT NULL DEFAULT '£'");
    _addColumnIfMissing('settings','date_format',"TEXT NOT NULL DEFAULT 'DD/MM/YYYY'");
    _addColumnIfMissing('settings','region',"TEXT NOT NULL DEFAULT 'england_wales'");
    _addColumnIfMissing('settings','layout_style','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','last_backup_at','TEXT');
    _addColumnIfMissing('settings','last_sync_at','TEXT');
    _addColumnIfMissing('settings','last_sync_device','TEXT');
    _addColumnIfMissing('recurring_payments','custom_every','INTEGER');
    _addColumnIfMissing('recurring_payments','custom_unit','TEXT');
    _addColumnIfMissing('debts','payment_frequency',"TEXT NOT NULL DEFAULT 'monthly'");
    _addColumnIfMissing('debts','payment_start_date','TEXT');
    _addColumnIfMissing('debts','custom_every','INTEGER');
    _addColumnIfMissing('debts','custom_unit','TEXT');

    // Keep lookups fast as history grows and prevent duplicate debt overrides.
    db.execute('DELETE FROM debt_repayments WHERE id NOT IN (SELECT MAX(id) FROM debt_repayments GROUP BY debt_id,payment_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_recurring_active_name ON recurring_payments(active,name)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_one_off_date ON one_off_transactions(transaction_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_anchor_date ON balance_anchors(anchor_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_account_anchor_date ON balance_account_entries(anchor_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_active ON debts(active)');
    db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_debt_payment_unique ON debt_repayments(debt_id,payment_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_payment_date ON debt_repayments(payment_date)');
  }

  void _addColumnIfMissing(String table, String column, String definition) {
    final names = db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    if (!names.contains(column)) db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
  }

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  bool get pinEnabled => (db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?)?.isNotEmpty == true;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPin(String hash, String salt) { db.execute('UPDATE settings SET pin_hash=?,pin_salt=? WHERE id=1',[hash,salt]); _audit('update','security','pin_enabled'); }
  void clearPin() { db.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  String get currencySymbol => (db.select('SELECT currency_symbol FROM settings WHERE id=1').first['currency_symbol'] as String?) ?? '£';
  void setCurrencySymbol(String value) { db.execute('UPDATE settings SET currency_symbol=? WHERE id=1',[value]); _audit('update','setting','currency=$value'); }
  String get dateFormat => (db.select('SELECT date_format FROM settings WHERE id=1').first['date_format'] as String?) ?? 'DD/MM/YYYY';
  void setDateFormat(String value) { db.execute('UPDATE settings SET date_format=? WHERE id=1',[value]); _audit('update','setting','date_format=$value'); }
  String get region => (db.select('SELECT region FROM settings WHERE id=1').first['region'] as String?) ?? 'england_wales';
  void setRegion(String value) { db.execute('UPDATE settings SET region=? WHERE id=1',[value]); _audit('update','setting','region=$value'); }
  int get layoutStyle => (db.select('SELECT layout_style FROM settings WHERE id=1').first['layout_style'] as int?) ?? 0;
  void setLayoutStyle(int value) { db.execute('UPDATE settings SET layout_style=? WHERE id=1',[value]); _audit('update','setting','layout_style=$value'); }
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
  DateTime? get lastSyncAt { final v=db.select('SELECT last_sync_at FROM settings WHERE id=1').first['last_sync_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  String? get lastSyncDevice => db.select('SELECT last_sync_device FROM settings WHERE id=1').first['last_sync_device'] as String?;
  void setLastSync(DateTime value,String device){db.execute('UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',[value.toIso8601String(),device]);_audit('update','sync',device);}

  void clearFinancialData() {
    db.execute('BEGIN');
    try {
      db.execute('DELETE FROM debt_repayments');
      db.execute('DELETE FROM debts');
      db.execute('DELETE FROM balance_account_entries');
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
    customEvery: r['custom_every'] as int?,
    customUnit: r['custom_unit'] as String?,
    active: (r['active'] as int) == 1,
  )).toList();

  List<OneOffTransaction> oneOffs() => db.select('SELECT * FROM one_off_transactions ORDER BY transaction_date').map((r) => OneOffTransaction(
    id: r['id'] as int,
    date: _parseDate(r['transaction_date']),
    name: r['name'] as String,
    amountCents: r['amount_cents'] as int,
  )).toList();

  bool hasAnchorOn(DateTime date) => db.select('SELECT 1 FROM balance_anchors WHERE anchor_date=? LIMIT 1',[_date(date)]).isNotEmpty;

  List<BalanceAnchor> anchors() => db.select('SELECT * FROM balance_anchors ORDER BY anchor_date').map((r) => BalanceAnchor(
    id: r['id'] as int,
    date: _parseDate(r['anchor_date']),
    totalCents: r['total_cents'] as int,
    note: r['note'] as String?,
  )).toList();

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) => db.select(
    'SELECT * FROM balance_account_entries WHERE anchor_date=? ORDER BY id', [_date(date)]
  ).map((r) => BalanceAccountEntry(
    id: r['id'] as int,
    date: _parseDate(r['anchor_date']),
    accountType: r['account_type'] as String,
    accountName: r['account_name'] as String,
    amountCents: r['amount_cents'] as int,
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
        paymentFrequency: (r['payment_frequency'] as String?) ?? 'monthly',
        paymentStartDate: r['payment_start_date'] == null ? (repayments.isNotEmpty ? repayments.first.date : DateTime.now()) : _parseDate(r['payment_start_date']),
        customEvery: r['custom_every'] as int?,
        customUnit: r['custom_unit'] as String?,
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

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries) {
    final total = entries.fold<int>(0,(sum,e)=>sum+e.amountCents);
    db.execute('BEGIN');
    try {
      db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note) VALUES(?,?,?)',[_date(date),total,'Combined account balance']);
      db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
      for(final e in entries) {
        db.execute('INSERT INTO balance_account_entries(anchor_date,account_type,account_name,amount_cents) VALUES(?,?,?,?)',[_date(date),e.accountType,e.accountName,e.amountCents]);
      }
      db.execute('COMMIT');
    } catch (_) { db.execute('ROLLBACK'); rethrow; }
    _audit('insert','balance_check',_date(date));
  }

  void addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents) VALUES(?,?,?)', [_date(t.date), t.name, t.amountCents]);
    _audit('insert', 'one_off', t.name);
  }

  void addRecurring(RecurringPayment r) {
    db.execute('''INSERT INTO recurring_payments(name,amount_cents,frequency,due_day,start_date,end_date,working_day_rule,custom_every,custom_unit,active)
      VALUES(?,?,?,?,?,?,?,?,?,?)''', [r.name, r.amountCents, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0]);
    _audit('insert', 'recurring_payment', r.name);
  }

  void updateRecurring(RecurringPayment r) {
    if (r.id == null) throw ArgumentError('Recurring payment id is required for update');
    db.execute('''UPDATE recurring_payments
      SET name=?, amount_cents=?, frequency=?, due_day=?, start_date=?, end_date=?, working_day_rule=?, custom_every=?, custom_unit=?, active=?
      WHERE id=?''', [r.name, r.amountCents, r.frequency, r.dueDay, r.startDate == null ? null : _date(r.startDate!), r.endDate == null ? null : _date(r.endDate!), r.workingDayRule, r.customEvery, r.customUnit, r.active ? 1 : 0, r.id]);
    _audit('update', 'recurring_payment', r.name);
  }

  void insertHoliday(DateTime d, String name) => db.execute('INSERT OR REPLACE INTO bank_holidays(holiday_date,name) VALUES(?,?)', [_date(d), name]);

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

  void upsertRepayment(int debtId, DateTime date, int amountCents, {String status='override'}) {
    db.execute('DELETE FROM debt_repayments WHERE debt_id=? AND payment_date=?',[debtId,_date(date)]);
    db.execute('INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',[debtId,_date(date),amountCents,status]);
  }
  void insertRepayment(int debtId, DateTime date, int amountCents, {String status='override'}) => upsertRepayment(debtId,date,amountCents,status:status);
  void deleteRepayment(int debtId, DateTime date) => db.execute('DELETE FROM debt_repayments WHERE debt_id=? AND payment_date=?',[debtId,_date(date)]);
  void deleteDebt(int id) { db.execute('DELETE FROM debts WHERE id=?',[id]); _audit('delete','debt','$id'); }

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
      db.execute('DELETE FROM balance_account_entries');
      db.execute('DELETE FROM balance_anchors');
      db.execute('DELETE FROM one_off_transactions');
      db.execute('DELETE FROM recurring_payments');
      db.execute('DELETE FROM bank_holidays');
      db.execute('DELETE FROM audit_log');

      for (final table in [
        'recurring_payments',
        'one_off_transactions',
        'balance_anchors',
        'balance_account_entries',
        'debts',
        'debt_repayments',
        'bank_holidays',
        'audit_log'
      ]) {
        _copyCommonColumns(table);
      }

      final sourceSettings=db.select('PRAGMA restore_db.table_info(settings)').map((r)=>r['name'].toString()).toSet();
      final restorable=<String>[
        'low_balance_threshold_cents','imported_from_excel','currency_symbol','date_format','region','layout_style'
      ].where(sourceSettings.contains).toList();
      if(restorable.isNotEmpty){
        final row=db.select('SELECT ${restorable.join(',')} FROM restore_db.settings WHERE id=1');
        if(row.isNotEmpty){
          for(final column in restorable){
            db.execute('UPDATE settings SET $column=? WHERE id=1',[row.first[column]]);
          }
        }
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

  void _copyCommonColumns(String table) {
    final exists = db.select("SELECT name FROM restore_db.sqlite_master WHERE type='table' AND name=?", [table]).isNotEmpty;
    if (!exists) return;
    final local = db.select('PRAGMA table_info($table)').map((r) => r['name'].toString()).toSet();
    final source = db.select('PRAGMA restore_db.table_info($table)').map((r) => r['name'].toString()).toSet();
    final common = local.where(source.contains).toList();
    if (common.isEmpty) return;
    String q(String value) => '"${value.replaceAll('"', '""')}"';
    final columns = common.map(q).join(',');
    db.execute('INSERT INTO ${q(table)} ($columns) SELECT $columns FROM restore_db.${q(table)}');
  }

  void _audit(String action, String entity, String details) {
    db.execute('INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)', [action, entity, details]);
  }

  List<Map<String,Object?>> recentAudit({int limit=100}) => db.select('SELECT created_at,action,entity_type,details FROM audit_log ORDER BY id DESC LIMIT ?',[limit]).map((r)=>Map<String,Object?>.from(r)).toList();

  void close() => db.dispose();
}

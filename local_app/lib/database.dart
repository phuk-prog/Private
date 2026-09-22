import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'models.dart';

String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime _parseDate(Object? v) => DateTime.parse(v.toString());

class LocalDatabase {
  final Database db;
  final String path;
  final String? encryptionHexKey;

  LocalDatabase._(this.db, this.path, this.encryptionHexKey);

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
      final store=LocalDatabase._(opened,path,encryptionHexKey);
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
        pin_enabled INTEGER NOT NULL DEFAULT 0,
        lock_timeout_seconds INTEGER NOT NULL DEFAULT 0,
        screen_privacy_enabled INTEGER NOT NULL DEFAULT 1,
        currency_symbol TEXT NOT NULL DEFAULT '£',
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
        last_backup_at TEXT,
        last_successful_startup TEXT,
        last_sync_at TEXT,
        last_sync_device TEXT
      );
      INSERT OR IGNORE INTO settings(id) VALUES(1);

      CREATE TABLE IF NOT EXISTS recurring_payments (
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

      CREATE TABLE IF NOT EXISTS payment_occurrences (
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

      CREATE TABLE IF NOT EXISTS one_off_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        transaction_date TEXT NOT NULL,
        name TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        direction TEXT NOT NULL DEFAULT 'out',
        category TEXT NOT NULL DEFAULT 'Other',
        icon_key TEXT NOT NULL DEFAULT 'repeat'
      );

      CREATE TABLE IF NOT EXISTS balance_anchors (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        anchor_date TEXT NOT NULL UNIQUE,
        total_cents INTEGER NOT NULL,
        note TEXT
      );

      CREATE TABLE IF NOT EXISTS balance_accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        account_type TEXT NOT NULL,
        account_kind TEXT NOT NULL DEFAULT 'cash',
        linked_debt_id INTEGER,
        active INTEGER NOT NULL DEFAULT 1
      );

      CREATE TABLE IF NOT EXISTS balance_account_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER,
        anchor_date TEXT NOT NULL,
        account_type TEXT NOT NULL,
        account_name TEXT NOT NULL,
        account_kind TEXT NOT NULL DEFAULT 'cash',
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
        status TEXT NOT NULL DEFAULT 'recorded'
      );

      CREATE TABLE IF NOT EXISTS debt_payment_changes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        debt_id INTEGER NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
        effective_date TEXT NOT NULL,
        payment_cents INTEGER NOT NULL,
        UNIQUE(debt_id,effective_date)
      );

      CREATE TABLE IF NOT EXISTS debt_balance_anchors (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        debt_id INTEGER NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
        anchor_date TEXT NOT NULL,
        balance_cents INTEGER NOT NULL,
        note TEXT,
        UNIQUE(debt_id,anchor_date)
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
    _addColumnIfMissing('settings','pin_enabled','INTEGER NOT NULL DEFAULT 0');
    db.execute("UPDATE settings SET pin_enabled=1 WHERE id=1 AND pin_hash IS NOT NULL AND pin_hash<>''");
    _addColumnIfMissing('settings','lock_timeout_seconds','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','screen_privacy_enabled','INTEGER NOT NULL DEFAULT 1');
    _addColumnIfMissing('settings','currency_symbol',"TEXT NOT NULL DEFAULT '£'");
    _addColumnIfMissing('settings','date_format',"TEXT NOT NULL DEFAULT 'DD/MM/YYYY'");
    _addColumnIfMissing('settings','region',"TEXT NOT NULL DEFAULT 'england_wales'");
    _addColumnIfMissing('settings','layout_style','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','theme_mode',"TEXT NOT NULL DEFAULT 'dark'");
    _addColumnIfMissing('settings','brightness_level','INTEGER NOT NULL DEFAULT 1');
    _addColumnIfMissing('settings','text_size',"TEXT NOT NULL DEFAULT 'normal'");
    _addColumnIfMissing('settings','layout_density',"TEXT NOT NULL DEFAULT 'comfortable'");
    _addColumnIfMissing('settings','accent_color',"TEXT NOT NULL DEFAULT 'teal'");
    _addColumnIfMissing('settings','high_contrast','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','reduce_animation','INTEGER NOT NULL DEFAULT 0');
    _addColumnIfMissing('settings','update_channel',"TEXT NOT NULL DEFAULT 'stable'");
    _addColumnIfMissing('settings','backup_reminder_days','INTEGER NOT NULL DEFAULT 30');
    _addColumnIfMissing('settings','last_backup_at','TEXT');
    _addColumnIfMissing('settings','last_successful_startup','TEXT');
    _addColumnIfMissing('settings','last_sync_at','TEXT');
    _addColumnIfMissing('settings','last_sync_device','TEXT');
    _addColumnIfMissing('recurring_payments','direction',"TEXT NOT NULL DEFAULT 'out'");
    _addColumnIfMissing('recurring_payments','category',"TEXT NOT NULL DEFAULT 'Other'");
    _addColumnIfMissing('recurring_payments','icon_key',"TEXT NOT NULL DEFAULT 'repeat'");
    _addColumnIfMissing('recurring_payments','custom_every','INTEGER');
    _addColumnIfMissing('recurring_payments','custom_unit','TEXT');
    _addColumnIfMissing('recurring_payments','frozen_through','TEXT');
    db.execute("UPDATE recurring_payments SET direction=CASE WHEN amount_cents>=0 THEN 'in' ELSE 'out' END");
    _addColumnIfMissing('one_off_transactions','direction',"TEXT NOT NULL DEFAULT 'out'");
    _addColumnIfMissing('one_off_transactions','category',"TEXT NOT NULL DEFAULT 'Other'");
    _addColumnIfMissing('one_off_transactions','icon_key',"TEXT NOT NULL DEFAULT 'repeat'");
    db.execute("UPDATE one_off_transactions SET direction=CASE WHEN amount_cents>=0 THEN 'in' ELSE 'out' END");
    _addColumnIfMissing('balance_account_entries','account_id','INTEGER');
    _addColumnIfMissing('balance_account_entries','account_kind',"TEXT NOT NULL DEFAULT 'cash'");
    _addColumnIfMissing('debts','payment_frequency',"TEXT NOT NULL DEFAULT 'monthly'");
    _addColumnIfMissing('debts','payment_start_date','TEXT');
    _addColumnIfMissing('debts','custom_every','INTEGER');
    _addColumnIfMissing('debts','custom_unit','TEXT');

    _backfillPersistentBalanceAccounts();

    // Keep lookups fast as history grows and prevent duplicate debt overrides.
    db.execute('DELETE FROM debt_repayments WHERE id NOT IN (SELECT MAX(id) FROM debt_repayments GROUP BY debt_id,payment_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_recurring_active_name ON recurring_payments(active,name)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_payment_occurrence_date ON payment_occurrences(occurrence_date)');
    db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_payment_occurrence_unique ON payment_occurrences(recurring_payment_id,occurrence_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_one_off_date ON one_off_transactions(transaction_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_anchor_date ON balance_anchors(anchor_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_account_anchor_date ON balance_account_entries(anchor_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_balance_accounts_active ON balance_accounts(active,name)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_balance_entry_account ON balance_account_entries(account_id,anchor_date)');
    db.execute("CREATE UNIQUE INDEX IF NOT EXISTS idx_balance_accounts_linked_debt ON balance_accounts(linked_debt_id) WHERE linked_debt_id IS NOT NULL AND active=1");
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_active ON debts(active)');
    db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_debt_payment_unique ON debt_repayments(debt_id,payment_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_payment_date ON debt_repayments(payment_date)');
    db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_debt_change_unique ON debt_payment_changes(debt_id,effective_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_change_date ON debt_payment_changes(effective_date)');
    db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_debt_anchor_unique ON debt_balance_anchors(debt_id,anchor_date)');
    db.execute('CREATE INDEX IF NOT EXISTS idx_debt_anchor_date ON debt_balance_anchors(anchor_date)');
  }

  void _backfillPersistentBalanceAccounts() {
    db.execute("INSERT INTO balance_accounts(name,account_type,account_kind,active) SELECT e.account_name,e.account_type,CASE WHEN e.account_type IN ('credit_card','loan','liability','other_liability') THEN 'liability' ELSE 'cash' END,1 FROM balance_account_entries e WHERE NOT EXISTS (SELECT 1 FROM balance_accounts a WHERE a.name=e.account_name AND a.account_type=e.account_type) GROUP BY e.account_name,e.account_type");
    db.execute("UPDATE balance_account_entries SET account_id=(SELECT a.id FROM balance_accounts a WHERE a.name=balance_account_entries.account_name AND a.account_type=balance_account_entries.account_type ORDER BY a.id LIMIT 1) WHERE account_id IS NULL");
    db.execute("UPDATE balance_account_entries SET account_kind=CASE WHEN account_type IN ('credit_card','loan','liability','other_liability') THEN 'liability' ELSE 'cash' END");
    db.execute("UPDATE balance_anchors SET total_cents=COALESCE((SELECT SUM(CASE WHEN e.account_kind='cash' THEN e.amount_cents ELSE 0 END) FROM balance_account_entries e WHERE e.anchor_date=balance_anchors.anchor_date),total_cents) WHERE EXISTS (SELECT 1 FROM balance_account_entries e WHERE e.anchor_date=balance_anchors.anchor_date)");
  }

  void _addColumnIfMissing(String table, String column, String definition) {
    final names = db.select('PRAGMA table_info($table)').map((r)=>r['name'].toString()).toSet();
    if (!names.contains(column)) db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
  }

  bool get hasImportedExcel => (db.select('SELECT imported_from_excel FROM settings WHERE id=1').first['imported_from_excel'] as int) == 1;
  int get lowBalanceThresholdCents => db.select('SELECT low_balance_threshold_cents FROM settings WHERE id=1').first['low_balance_threshold_cents'] as int;
  void setImportedExcel() => db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');
  void setLowBalanceThresholdCents(int cents) { db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [cents]); _audit('update','setting','low_balance_threshold=$cents'); }
  bool get pinEnabled => ((db.select('SELECT pin_enabled FROM settings WHERE id=1').first['pin_enabled'] as int?) ?? 0) == 1;
  String? get pinHash => db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash'] as String?;
  String? get pinSalt => db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt'] as String?;
  int get lockTimeoutSeconds => (db.select('SELECT lock_timeout_seconds FROM settings WHERE id=1').first['lock_timeout_seconds'] as int?) ?? 0;
  void setPinEnabled() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_enabled'); }
  void migrateLegacyPinToSecureStorage() { db.execute('UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1'); }
  void clearPin() { db.execute('UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1'); _audit('update','security','pin_disabled'); }
  void setLockTimeoutSeconds(int seconds) { db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1',[seconds]); _audit('update','setting','lock_timeout_seconds=$seconds'); }
  bool get screenPrivacyEnabled => ((db.select('SELECT screen_privacy_enabled FROM settings WHERE id=1').first['screen_privacy_enabled'] as int?) ?? 1) == 1;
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
  DateTime? get lastBackupAt { final v=db.select('SELECT last_backup_at FROM settings WHERE id=1').first['last_backup_at'] as String?; return v==null?null:DateTime.tryParse(v); }
  void setLastBackupAt(DateTime value) => db.execute('UPDATE settings SET last_backup_at=? WHERE id=1',[value.toIso8601String()]);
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
      db.execute('DELETE FROM balance_account_entries');
      db.execute('DELETE FROM balance_accounts');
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
    direction: (r['direction'] as String?) ?? ((r['amount_cents'] as int)>=0?'in':'out'),
    category: (r['category'] as String?) ?? 'Other',
    iconKey: (r['icon_key'] as String?) ?? 'repeat',
    frequency: r['frequency'] as String,
    dueDay: r['due_day'] as int?,
    startDate: r['start_date'] == null ? null : _parseDate(r['start_date']),
    endDate: r['end_date'] == null ? null : _parseDate(r['end_date']),
    workingDayRule: r['working_day_rule'] as String,
    customEvery: r['custom_every'] as int?,
    customUnit: r['custom_unit'] as String?,
    active: (r['active'] as int) == 1,
    frozenThrough: r['frozen_through'] == null ? null : _parseDate(r['frozen_through']),
  )).toList();

  List<PaymentOccurrence> paymentOccurrences() => db.select(
    'SELECT * FROM payment_occurrences ORDER BY occurrence_date,id'
  ).map((r)=>PaymentOccurrence(
    id:r['id'] as int,
    recurringPaymentId:r['recurring_payment_id'] as int?,
    date:_parseDate(r['occurrence_date']),
    name:r['name'] as String,
    amountCents:r['amount_cents'] as int,
    direction:r['direction'] as String?,
    category:(r['category'] as String?)??'Other',
    iconKey:(r['icon_key'] as String?)??'repeat',
  )).toList();

  List<OneOffTransaction> oneOffs() => db.select('SELECT * FROM one_off_transactions ORDER BY transaction_date,id').map((r) => OneOffTransaction(
    id: r['id'] as int,
    date: _parseDate(r['transaction_date']),
    name: r['name'] as String,
    amountCents: r['amount_cents'] as int,
    direction: (r['direction'] as String?) ?? ((r['amount_cents'] as int)>=0?'in':'out'),
    category: (r['category'] as String?) ?? 'Other',
    iconKey: (r['icon_key'] as String?) ?? 'repeat',
  )).toList();

  bool hasAnchorOn(DateTime date) => db.select('SELECT 1 FROM balance_anchors WHERE anchor_date=? LIMIT 1',[_date(date)]).isNotEmpty;

  List<BalanceAnchor> anchors() => db.select('SELECT * FROM balance_anchors ORDER BY anchor_date').map((r) => BalanceAnchor(
    id: r['id'] as int,
    date: _parseDate(r['anchor_date']),
    totalCents: r['total_cents'] as int,
    note: r['note'] as String?,
  )).toList();

  List<FinanceAccount> balanceAccounts({bool activeOnly=true}) {
    final rows=db.select(activeOnly
      ? 'SELECT * FROM balance_accounts WHERE active=1 ORDER BY account_kind,name'
      : 'SELECT * FROM balance_accounts ORDER BY active DESC,account_kind,name');
    return rows.map((r)=>FinanceAccount(
      id:r['id'] as int,
      name:r['name'] as String,
      accountType:r['account_type'] as String,
      accountKind:(r['account_kind'] as String?)??'cash',
      linkedDebtId:r['linked_debt_id'] as int?,
      active:(r['active'] as int)==1,
    )).toList();
  }

  int insertBalanceAccount(FinanceAccount account) {
    db.execute('INSERT INTO balance_accounts(name,account_type,account_kind,linked_debt_id,active) VALUES(?,?,?,?,?)',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0]);
    final id=db.lastInsertRowId;
    _audit('insert','balance_account',account.name);
    return id;
  }

  void updateBalanceAccount(FinanceAccount account) {
    if(account.id==null)throw ArgumentError('Account id is required for update');
    db.execute('UPDATE balance_accounts SET name=?,account_type=?,account_kind=?,linked_debt_id=?,active=? WHERE id=?',
      [account.name,account.accountType,account.accountKind,account.linkedDebtId,account.active?1:0,account.id]);
    _audit('update','balance_account',account.name);
  }

  void archiveBalanceAccount(int id) {
    db.execute('UPDATE balance_accounts SET active=0,linked_debt_id=NULL WHERE id=?',[id]);
    _audit('archive','balance_account',id.toString());
  }

  List<BalanceAccountEntry> accountEntriesForDate(DateTime date) => db.select(
    'SELECT * FROM balance_account_entries WHERE anchor_date=? ORDER BY id', [_date(date)]
  ).map((r) => BalanceAccountEntry(
    id: r['id'] as int,
    accountId: r['account_id'] as int?,
    date: _parseDate(r['anchor_date']),
    accountType: r['account_type'] as String,
    accountName: r['account_name'] as String,
    accountKind: (r['account_kind'] as String?) ?? 'cash',
    amountCents: r['amount_cents'] as int,
  )).toList();

  int availableCashForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>!e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents);

  int liabilitiesForDate(DateTime date) => accountEntriesForDate(date)
      .where((e)=>e.isLiability)
      .fold<int>(0,(sum,e)=>sum+e.amountCents.abs());

  int netPositionForDate(DateTime date) => availableCashForDate(date)-liabilitiesForDate(date);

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
      final changes = db.select('SELECT * FROM debt_payment_changes WHERE debt_id=? ORDER BY effective_date,id',[debtId]).map((p)=>DebtPaymentChange(
        id:p['id'] as int,
        effectiveDate:_parseDate(p['effective_date']),
        paymentCents:p['payment_cents'] as int,
      )).toList();
      final balanceAnchors = db.select('SELECT * FROM debt_balance_anchors WHERE debt_id=? ORDER BY anchor_date,id',[debtId]).map((p)=>DebtBalanceAnchor(
        id:p['id'] as int,
        date:_parseDate(p['anchor_date']),
        balanceCents:p['balance_cents'] as int,
        note:p['note'] as String?,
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
        paymentChanges: changes,
        balanceAnchors: balanceAnchors,
      ));
    }
    return result;
  }

  void addAnchor(BalanceAnchor a) {
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note) VALUES(?,?,?)', [_date(a.date), a.totalCents, a.note]);
    _audit('insert', 'balance_anchor', _date(a.date));
  }

  void _deleteBalanceCheckRows(DateTime date) {
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    db.execute('DELETE FROM balance_anchors WHERE anchor_date=?',[_date(date)]);
  }

  void _writeBalanceCheckRows(DateTime date,List<BalanceAccountEntry> entries,{int? legacyTotalCents}) {
    final availableCash=legacyTotalCents ??
        entries.where((e)=>!e.isLiability).fold<int>(0,(sum,e)=>sum+e.amountCents);
    final accountMap=<int,FinanceAccount>{
      for(final a in balanceAccounts(activeOnly:false))
        if(a.id!=null)a.id!:a
    };
    db.execute('INSERT OR REPLACE INTO balance_anchors(anchor_date,total_cents,note) VALUES(?,?,?)',
      [_date(date),availableCash,'Available cash balance']);
    db.execute('DELETE FROM balance_account_entries WHERE anchor_date=?',[_date(date)]);
    db.execute("DELETE FROM debt_balance_anchors WHERE anchor_date=? AND note='Linked account balance check'",[_date(date)]);
    for(final e in entries) {
      db.execute('INSERT INTO balance_account_entries(account_id,anchor_date,account_type,account_name,account_kind,amount_cents) VALUES(?,?,?,?,?,?)',
        [e.accountId,_date(date),e.accountType,e.accountName,e.accountKind,e.amountCents]);
      final account=e.accountId==null?null:accountMap[e.accountId!];
      if(account?.isLiability==true&&account?.linkedDebtId!=null){
        db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
          [account!.linkedDebtId,_date(date),e.amountCents.abs(),'Linked account balance check']);
      }
    }
  }

  void saveBalanceCheck(DateTime date, List<BalanceAccountEntry> entries) {
    db.execute('BEGIN');
    try {
      _writeBalanceCheckRows(date,entries);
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

  void addOneOff(OneOffTransaction t) {
    db.execute('INSERT INTO one_off_transactions(transaction_date,name,amount_cents,direction,category,icon_key) VALUES(?,?,?,?,?,?)',
      [_date(t.date), t.name, t.amountCents, t.direction, t.category, t.iconKey]);
    _audit('insert', 'one_off', t.name);
  }

  void updateOneOff(OneOffTransaction t) {
    if(t.id==null)throw ArgumentError('One-off transaction id is required for update');
    db.execute('UPDATE one_off_transactions SET transaction_date=?,name=?,amount_cents=?,direction=?,category=?,icon_key=? WHERE id=?',
      [_date(t.date),t.name,t.amountCents,t.direction,t.category,t.iconKey,t.id]);
    _audit('update','one_off',t.name);
  }

  void deleteOneOff(int id) {
    db.execute('DELETE FROM one_off_transactions WHERE id=?',[id]);
    _audit('delete','one_off',id.toString());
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

  void upsertRepayment(int debtId, DateTime date, int amountCents, {String status='recorded'}) {
    db.execute('DELETE FROM debt_repayments WHERE debt_id=? AND payment_date=?',[debtId,_date(date)]);
    db.execute('INSERT INTO debt_repayments(debt_id,payment_date,amount_cents,status) VALUES(?,?,?,?)',[debtId,_date(date),amountCents,status]);
    _audit('update','debt_repayment',debtId.toString());
  }
  void insertRepayment(int debtId, DateTime date, int amountCents, {String status='recorded'}) => upsertRepayment(debtId,date,amountCents,status:status);
  void deleteRepayment(int debtId, DateTime date) {
    db.execute('DELETE FROM debt_repayments WHERE debt_id=? AND payment_date=?',[debtId,_date(date)]);
    _audit('delete','debt_repayment',debtId.toString());
  }

  void upsertDebtPaymentChange(int debtId, DateTime effectiveDate, int paymentCents) {
    db.execute('INSERT OR REPLACE INTO debt_payment_changes(debt_id,effective_date,payment_cents) VALUES(?,?,?)',
      [debtId,_date(effectiveDate),paymentCents]);
    _audit('update','debt_payment_change',debtId.toString());
  }

  void deleteDebtPaymentChange(int debtId, DateTime effectiveDate) {
    db.execute('DELETE FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',[debtId,_date(effectiveDate)]);
    _audit('delete','debt_payment_change',debtId.toString());
  }

  void upsertDebtBalanceAnchor(int debtId, DateTime date, int balanceCents, {String? note}) {
    db.execute('INSERT OR REPLACE INTO debt_balance_anchors(debt_id,anchor_date,balance_cents,note) VALUES(?,?,?,?)',
      [debtId,_date(date),balanceCents,note]);
    db.execute("UPDATE balance_account_entries SET amount_cents=? WHERE anchor_date=? AND account_id IN (SELECT id FROM balance_accounts WHERE linked_debt_id=? AND active=1)",
      [-balanceCents.abs(),_date(date),debtId]);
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
    db.execute('BEGIN');
    try {
      db.execute('DELETE FROM debt_repayments');
      db.execute('DELETE FROM debt_payment_changes');
      db.execute('DELETE FROM debt_balance_anchors');
      db.execute('DELETE FROM debts');
      db.execute('DELETE FROM payment_occurrences');
      db.execute('DELETE FROM balance_account_entries');
      db.execute('DELETE FROM balance_accounts');
      db.execute('DELETE FROM balance_anchors');
      db.execute('DELETE FROM one_off_transactions');
      db.execute('DELETE FROM recurring_payments');
      db.execute('DELETE FROM bank_holidays');
      db.execute('DELETE FROM audit_log');

      for (final table in [
        'recurring_payments',
        'payment_occurrences',
        'one_off_transactions',
        'balance_anchors',
        'debts',
        'debt_repayments',
        'debt_payment_changes',
        'debt_balance_anchors',
        'balance_accounts',
        'balance_account_entries',
        'bank_holidays',
        'audit_log'
      ]) {
        _copyCommonColumnsFrom(restoreDb,table);
      }
      _backfillPersistentBalanceAccounts();

      final sourceSettings=restoreDb.select('PRAGMA table_info(settings)').map((r)=>r['name'].toString()).toSet();
      final restorable=<String>[
        'low_balance_threshold_cents','imported_from_excel','currency_symbol','date_format','region','layout_style',
        'theme_mode','brightness_level','text_size','layout_density','accent_color','high_contrast','reduce_animation','update_channel','backup_reminder_days'
      ].where(sourceSettings.contains).toList();
      if(restorable.isNotEmpty){
        final row=restoreDb.select('SELECT ${restorable.join(',')} FROM settings WHERE id=1');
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
      restoreDb.close();
    }
    _audit('restore', 'database', backupPath);
  }

  Database _openBackupDatabase(String backupPath,{String? passphrase}) {
    final file=File(backupPath);
    if(!file.existsSync())throw const FormatException('Backup file does not exist.');

    Database? source;
    try {
      source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
      source.select('SELECT count(*) AS n FROM sqlite_master');
      return source;
    } catch (_) {
      try{source?.close();}catch(_){}
      final key=encryptionHexKey;
      if(key!=null){
        try {
          source=sqlite3.open(backupPath,mode:OpenMode.readOnly);
          source.execute("PRAGMA hexkey='$key'");
          source.select('SELECT count(*) AS n FROM sqlite_master');
          return source;
        } catch (_) {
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
        }
      }
      throw const FormatException('Backup is encrypted with another key or is not a readable Money Calendar database.');
    }
  }

  Map<String,int> inspectBackupCounts(String backupPath,{String? passphrase}) {
    final source=_openBackupDatabase(backupPath,passphrase:passphrase);
    try{
      final tables=source.select("SELECT name FROM sqlite_master WHERE type='table'").map((r)=>r['name'].toString()).toSet();
      const required={'settings','recurring_payments','balance_anchors','debts','debt_repayments'};
      if(!tables.containsAll(required))throw const FormatException('This is not a valid Money Calendar backup.');
      int count(String table)=>(source.select('SELECT COUNT(*) AS n FROM $table').first['n'] as int?)??0;
      return {
        'recurring':count('recurring_payments'),
        'balances':count('balance_anchors'),
        'debts':count('debts'),
        'repayments':count('debt_repayments'),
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
    db.execute('INSERT INTO audit_log(action,entity_type,details) VALUES(?,?,?)', [action, entity, details]);
  }

  Future<void> exportPortableCopy(String targetPath,String passphrase) async {
    if(passphrase.length<8)throw const FormatException('Transfer passphrase must be at least 8 characters.');
    final target=File(targetPath);
    if(await target.exists())await target.delete();
    final out=sqlite3.open(targetPath);
    try{
      final escaped=passphrase.replaceAll("'","''");
      out.execute("PRAGMA key='$escaped'");
      await db.backup(out).drain();
      out.execute('UPDATE settings SET pin_hash=NULL,pin_salt=NULL,pin_enabled=0 WHERE id=1');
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

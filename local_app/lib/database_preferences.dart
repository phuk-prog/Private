part of 'database.dart';

/// App preferences, security settings and backup/sync timestamps.
extension LocalDatabasePreferences on LocalDatabase {
  AppPreferences readAppPreferences() => AppPreferences.fromRow(
    db.select('''
          SELECT currency_code,date_format,theme_mode,layout_style,
                 accent_color,layout_density,high_contrast,brightness_level,
                 reduce_animation,text_size
          FROM settings WHERE id=1
        ''').single,
  );

  bool get hasImportedExcel =>
      (db
              .select('SELECT imported_from_excel FROM settings WHERE id=1')
              .first['imported_from_excel']
          as int) ==
      1;

  int get lowBalanceThresholdCents =>
      db
              .select(
                'SELECT low_balance_threshold_cents FROM settings WHERE id=1',
              )
              .first['low_balance_threshold_cents']
          as int;

  int get bankBalanceCorrectionThresholdCents =>
      (db
              .select(
                'SELECT bank_balance_correction_threshold_cents FROM settings WHERE id=1',
              )
              .first['bank_balance_correction_threshold_cents']
          as int?) ??
      1;

  void setImportedExcel() =>
      db.execute('UPDATE settings SET imported_from_excel=1 WHERE id=1');

  void setLowBalanceThresholdCents(int cents) {
    db.execute('UPDATE settings SET low_balance_threshold_cents=? WHERE id=1', [
      cents,
    ]);
    _audit('update', 'setting', 'low_balance_threshold=$cents');
  }

  void setBankBalanceCorrectionThresholdCents(int cents) {
    final value = cents.clamp(0, 1 << 31).toInt();
    db.execute(
      'UPDATE settings SET bank_balance_correction_threshold_cents=? WHERE id=1',
      [value],
    );
    _audit('update', 'setting', 'bank_balance_correction_threshold=$value');
  }

  bool get pinEnabled =>
      ((db
                  .select('SELECT pin_enabled FROM settings WHERE id=1')
                  .first['pin_enabled']
              as int?) ??
          0) ==
      1;

  String? get pinHash =>
      db.select('SELECT pin_hash FROM settings WHERE id=1').first['pin_hash']
          as String?;

  String? get pinSalt =>
      db.select('SELECT pin_salt FROM settings WHERE id=1').first['pin_salt']
          as String?;

  int get lockTimeoutSeconds =>
      (db
              .select('SELECT lock_timeout_seconds FROM settings WHERE id=1')
              .first['lock_timeout_seconds']
          as int?) ??
      0;

  void setPinEnabled() {
    db.execute(
      'UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1',
    );
    _audit('update', 'security', 'pin_enabled');
  }

  void migrateLegacyPinToSecureStorage() {
    db.execute(
      'UPDATE settings SET pin_enabled=1,pin_hash=NULL,pin_salt=NULL WHERE id=1',
    );
  }

  void clearPin() {
    db.execute(
      'UPDATE settings SET pin_enabled=0,pin_hash=NULL,pin_salt=NULL WHERE id=1',
    );
    _audit('update', 'security', 'pin_disabled');
  }

  void setLockTimeoutSeconds(int seconds) {
    db.execute('UPDATE settings SET lock_timeout_seconds=? WHERE id=1', [
      seconds,
    ]);
    _audit('update', 'setting', 'lock_timeout_seconds=$seconds');
  }

  bool get screenPrivacyEnabled =>
      ((db
                  .select(
                    'SELECT screen_privacy_enabled FROM settings WHERE id=1',
                  )
                  .first['screen_privacy_enabled']
              as int?) ??
          0) ==
      1;

  void setScreenPrivacyEnabled(bool enabled) {
    db.execute('UPDATE settings SET screen_privacy_enabled=? WHERE id=1', [
      enabled ? 1 : 0,
    ]);
    _audit('update', 'setting', 'screen_privacy_enabled=${enabled ? 1 : 0}');
  }

  String get currencyCode =>
      (db
              .select('SELECT currency_code FROM settings WHERE id=1')
              .first['currency_code']
          as String?) ??
      'GBP';

  String get currencySymbol {
    switch (currencyCode) {
      case 'EUR':
        return '€';
      case 'USD':
        return String.fromCharCode(36);
      default:
        return '£';
    }
  }

  bool get hasFinancialData {
    final row = db.select('''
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
    return ((row['n'] as int?) ?? 0) > 0;
  }

  void setCurrencyCode(String value) {
    const supported = {'GBP', 'EUR', 'USD'};
    if (!supported.contains(value)) {
      throw ArgumentError('Unsupported dataset currency: ' + value);
    }
    if (value != currencyCode && hasFinancialData) {
      throw StateError(
        'Currency cannot be changed after financial amounts exist without an explicit conversion.',
      );
    }
    final symbol = switch (value) {
      'EUR' => '€',
      'USD' => String.fromCharCode(36),
      _ => '£',
    };
    db.execute(
      'UPDATE settings SET currency_code=?,currency_symbol=? WHERE id=1',
      [value, symbol],
    );
    _audit('update', 'setting', 'currency_code=' + value);
  }

  void setCurrencySymbol(String value) {
    final code = switch (value) {
      '€' => 'EUR',
      _ when value == String.fromCharCode(36) => 'USD',
      _ => 'GBP',
    };
    setCurrencyCode(code);
  }

  String get dateFormat =>
      (db
              .select('SELECT date_format FROM settings WHERE id=1')
              .first['date_format']
          as String?) ??
      'DD/MM/YYYY';

  void setDateFormat(String value) {
    db.execute('UPDATE settings SET date_format=? WHERE id=1', [value]);
    _audit('update', 'setting', 'date_format=$value');
  }

  String get region =>
      (db.select('SELECT region FROM settings WHERE id=1').first['region']
          as String?) ??
      'england_wales';

  void setRegion(String value) {
    const supported = {'england_wales', 'scotland', 'northern_ireland'};
    if (!supported.contains(value))
      throw ArgumentError('Unsupported region: ' + value);
    db.execute('UPDATE settings SET region=? WHERE id=1', [value]);
    _audit('update', 'setting', 'region=' + value);
  }

  void setRegionPreservingHistory(
    String value, {
    required DateTime through,
    required Map<int, List<PaymentOccurrence>> frozenOccurrences,
  }) {
    const supported = {'england_wales', 'scotland', 'northern_ireland'};
    if (!supported.contains(value))
      throw ArgumentError('Unsupported region: ' + value);
    final cutoff = _date(through);
    db.execute('BEGIN IMMEDIATE');
    try {
      for (final entry in frozenOccurrences.entries) {
        final recurringId = entry.key;
        for (final occurrence in entry.value) {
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
        db.execute(
          '''UPDATE recurring_payments
             SET frozen_through=?
             WHERE id=? AND (
               frozen_through IS NULL OR frozen_through<?
             )''',
          [cutoff, recurringId, cutoff],
        );
      }
      db.execute('UPDATE settings SET region=? WHERE id=1', [value]);
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    _auditFinancialMutation(
      'update',
      'setting',
      'region=' + value + ' frozen_through=' + cutoff,
    );
    refreshFinancialSnapshot();
  }

  void resetAppearanceOverrides() {
    // One statement makes the cosmetic reset atomic. Keep preset selection,
    // theme mode, accessibility preferences and financial settings intact.
    db.execute("""
      UPDATE settings
      SET accent_color='teal',layout_density='comfortable'
      WHERE id=1
    """);
    _audit('update', 'setting', 'appearance_overrides=defaults');
  }

  int get layoutStyle =>
      (db
              .select('SELECT layout_style FROM settings WHERE id=1')
              .first['layout_style']
          as int?) ??
      0;

  void setLayoutStyle(int value) {
    db.execute('UPDATE settings SET layout_style=? WHERE id=1', [value]);
    _audit('update', 'setting', 'layout_style=$value');
  }

  String get themeMode =>
      (db
              .select('SELECT theme_mode FROM settings WHERE id=1')
              .first['theme_mode']
          as String?) ??
      'dark';

  void setThemeMode(String value) {
    db.execute('UPDATE settings SET theme_mode=? WHERE id=1', [value]);
    _audit('update', 'setting', 'theme_mode=$value');
  }

  int get brightnessLevel =>
      ((db
                      .select(
                        'SELECT brightness_level FROM settings WHERE id=1',
                      )
                      .first['brightness_level']
                  as int?) ??
              1)
          .clamp(1, 3)
          .toInt();

  void setBrightnessLevel(int value) {
    final v = value.clamp(1, 3).toInt();
    db.execute('UPDATE settings SET brightness_level=? WHERE id=1', [v]);
    _audit('update', 'setting', 'brightness_level=$v');
  }

  String get textSize =>
      (db.select('SELECT text_size FROM settings WHERE id=1').first['text_size']
          as String?) ??
      'normal';

  void setTextSize(String value) {
    db.execute('UPDATE settings SET text_size=? WHERE id=1', [value]);
    _audit('update', 'setting', 'text_size=$value');
  }

  String get layoutDensity =>
      (db
              .select('SELECT layout_density FROM settings WHERE id=1')
              .first['layout_density']
          as String?) ??
      'comfortable';

  void setLayoutDensity(String value) {
    db.execute('UPDATE settings SET layout_density=? WHERE id=1', [value]);
    _audit('update', 'setting', 'layout_density=$value');
  }

  String get accentColor =>
      (db
              .select('SELECT accent_color FROM settings WHERE id=1')
              .first['accent_color']
          as String?) ??
      'teal';

  void setAccentColor(String value) {
    db.execute('UPDATE settings SET accent_color=? WHERE id=1', [value]);
    _audit('update', 'setting', 'accent_color=$value');
  }

  bool get highContrast =>
      ((db
                  .select('SELECT high_contrast FROM settings WHERE id=1')
                  .first['high_contrast']
              as int?) ??
          0) ==
      1;

  void setHighContrast(bool value) {
    db.execute('UPDATE settings SET high_contrast=? WHERE id=1', [
      value ? 1 : 0,
    ]);
    _audit('update', 'setting', 'high_contrast=${value ? 1 : 0}');
  }

  bool get reduceAnimation =>
      ((db
                  .select('SELECT reduce_animation FROM settings WHERE id=1')
                  .first['reduce_animation']
              as int?) ??
          0) ==
      1;

  void setReduceAnimation(bool value) {
    db.execute('UPDATE settings SET reduce_animation=? WHERE id=1', [
      value ? 1 : 0,
    ]);
    _audit('update', 'setting', 'reduce_animation=${value ? 1 : 0}');
  }

  String get updateChannel =>
      (db
              .select('SELECT update_channel FROM settings WHERE id=1')
              .first['update_channel']
          as String?) ??
      'stable';

  void setUpdateChannel(String value) {
    db.execute('UPDATE settings SET update_channel=? WHERE id=1', [value]);
    _audit('update', 'setting', 'update_channel=$value');
  }

  int get backupReminderDays =>
      (db
              .select('SELECT backup_reminder_days FROM settings WHERE id=1')
              .first['backup_reminder_days']
          as int?) ??
      30;

  void setBackupReminderDays(int days) {
    db.execute('UPDATE settings SET backup_reminder_days=? WHERE id=1', [days]);
    _audit('update', 'setting', 'backup_reminder_days=$days');
  }

  int get automaticBackupDays =>
      (db
              .select('SELECT automatic_backup_days FROM settings WHERE id=1')
              .first['automatic_backup_days']
          as int?) ??
      0;

  void setAutomaticBackupDays(int days) {
    final value = days.clamp(0, 3650).toInt();
    db.execute('UPDATE settings SET automatic_backup_days=? WHERE id=1', [
      value,
    ]);
    _audit('update', 'setting', 'automatic_backup_days=$value');
  }

  DateTime? get lastBackupAt {
    final v =
        db
                .select('SELECT last_backup_at FROM settings WHERE id=1')
                .first['last_backup_at']
            as String?;
    return v == null ? null : DateTime.tryParse(v);
  }

  void setLastBackupAt(DateTime value) => db.execute(
    'UPDATE settings SET last_backup_at=? WHERE id=1',
    [value.toIso8601String()],
  );

  DateTime? get lastAutomaticBackupAt {
    final v =
        db
                .select(
                  'SELECT last_automatic_backup_at FROM settings WHERE id=1',
                )
                .first['last_automatic_backup_at']
            as String?;
    return v == null ? null : DateTime.tryParse(v);
  }

  void setLastAutomaticBackupAt(DateTime value) => db.execute(
    'UPDATE settings SET last_automatic_backup_at=? WHERE id=1',
    [value.toIso8601String()],
  );

  bool get onboardingComplete =>
      ((db
                  .select('SELECT onboarding_complete FROM settings WHERE id=1')
                  .first['onboarding_complete']
              as int?) ??
          0) ==
      1;

  void setOnboardingComplete(bool value) {
    db.execute('UPDATE settings SET onboarding_complete=? WHERE id=1', [
      value ? 1 : 0,
    ]);
    _audit('update', 'setting', 'onboarding_complete=${value ? 1 : 0}');
  }

  DateTime? get lastSuccessfulStartup {
    final v =
        db
                .select(
                  'SELECT last_successful_startup FROM settings WHERE id=1',
                )
                .first['last_successful_startup']
            as String?;
    return v == null ? null : DateTime.tryParse(v);
  }

  void markSuccessfulStartup(DateTime value) => db.execute(
    'UPDATE settings SET last_successful_startup=? WHERE id=1',
    [value.toIso8601String()],
  );

  DateTime? get lastSyncAt {
    final v =
        db
                .select('SELECT last_sync_at FROM settings WHERE id=1')
                .first['last_sync_at']
            as String?;
    return v == null ? null : DateTime.tryParse(v);
  }

  String? get lastSyncDevice =>
      db
              .select('SELECT last_sync_device FROM settings WHERE id=1')
              .first['last_sync_device']
          as String?;

  void setLastSync(DateTime value, String device) {
    db.execute(
      'UPDATE settings SET last_sync_at=?,last_sync_device=? WHERE id=1',
      [value.toIso8601String(), device],
    );
    _audit('update', 'sync', device);
  }
}

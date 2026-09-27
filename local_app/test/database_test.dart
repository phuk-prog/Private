import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/backup_crypto.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/database_runtime_profile.dart';
import 'package:money_calendar/database_startup_worker.dart';
import 'package:money_calendar/models.dart';
import 'package:sqlite3/sqlite3.dart';

void _dropTriggersForSchemaFixture(Database db,String table) {
  final names=db.select(
    "SELECT name FROM sqlite_master WHERE type='trigger' AND tbl_name=?",
    [table],
  ).map((row)=>row['name'].toString()).toList();
  for(final name in names){
    final escaped=name.replaceAll('"','""');
    db.execute('DROP TRIGGER IF EXISTS "'+escaped+'"');
  }
}

void _dropTriggersWithPrefix(Database db,String prefix) {
  final names=db.select(
    "SELECT name FROM sqlite_master "
    "WHERE type='trigger' AND name LIKE ?",
    ['$prefix%'],
  ).map((row)=>row['name'].toString()).toList();
  for(final name in names){
    final escaped=name.replaceAll('"','""');
    db.execute('DROP TRIGGER IF EXISTS "'+escaped+'"');
  }
}

void _dropPostVersion8Artifacts(Database db) {
  _dropTriggersWithPrefix(db,'ref_');
  for(final index in const <String>[
    'idx_one_off_account_date',
    'idx_anchor_source_account_date',
    'idx_balance_reconciliation_account_date',
    'idx_balance_accounts_linked_debt_all',
  ]){
    db.execute('DROP INDEX IF EXISTS $index');
  }
}

void _downgradeCurrentFixture(Database db,int version) {
  if(version<5||version>9){
    throw ArgumentError.value(version,'version','Expected schema 5 through 9');
  }

  if(version<=9){
    _dropTriggersWithPrefix(db,'sync_');
    db.execute('DROP INDEX IF EXISTS idx_sync_conflicts_open');
    db.execute('DROP TABLE IF EXISTS sync_peer_acknowledgements');
    db.execute('DROP TABLE IF EXISTS sync_peers');
    db.execute('DROP TABLE IF EXISTS sync_conflicts');
    db.execute('DROP TABLE IF EXISTS sync_received_changes');
    db.execute('DROP TABLE IF EXISTS sync_apply_context');
  }
  if(version<=8){
    _dropPostVersion8Artifacts(db);
  }

  if(version<=7){
    _dropTriggersWithPrefix(db,'sync_');
    db.execute('DROP TABLE IF EXISTS sync_write_context');
    final journalColumns=db
        .select('PRAGMA table_info(sync_change_journal)')
        .map((row)=>row['name'].toString())
        .toSet();
    if(journalColumns.contains('base_vector_json')){
      db.execute(
        'ALTER TABLE sync_change_journal DROP COLUMN base_vector_json',
      );
    }
  }

  if(version<=6){
    db.execute('DROP TABLE IF EXISTS sync_entity_versions');
    db.execute('DROP TABLE IF EXISTS sync_change_journal');
    final metadataColumns=db
        .select('PRAGMA table_info(sync_metadata)')
        .map((row)=>row['name'].toString())
        .toSet();
    if(metadataColumns.contains('last_actor_id')){
      db.execute('ALTER TABLE sync_metadata DROP COLUMN last_actor_id');
    }
    if(metadataColumns.contains('last_actor_sequence')){
      db.execute(
        'ALTER TABLE sync_metadata DROP COLUMN last_actor_sequence',
      );
    }
  }

  if(version==5){
    final settingsColumns=db
        .select('PRAGMA table_info(settings)')
        .map((row)=>row['name'].toString())
        .toSet();
    if(settingsColumns.contains('currency_code')){
      db.execute('ALTER TABLE settings DROP COLUMN currency_code');
    }
  }

  db.execute('PRAGMA user_version = $version');
}

void main() {
  late Directory dir;
  late LocalDatabase store;

  setUp(() async {
    dir=Directory.systemTemp.createTempSync('money_calendar_test_');
    store=await LocalDatabase.openAtPath('${dir.path}${Platform.pathSeparator}test.sqlite');
  });

  tearDown(() {
    store.close();
    if(dir.existsSync())dir.deleteSync(recursive:true);
  });

  test('stable layout preset id maps to the legacy numeric API', () {
    store.setLayoutStyle(15);
    expect(store.layoutPresetId,'slate_executive');
    expect(store.layoutStyle,15);

    store.setLayoutPresetId('sun_glow');
    expect(store.layoutPresetId,'sun_glow');
    expect(store.layoutStyle,1);

    store.setLayoutPresetId('unknown');
    expect(store.layoutPresetId,'ocean_tide');
    expect(store.layoutStyle,0);
  });

  test('restore preset defaults preserves accessibility preferences', () {
    store.setBrightnessLevel(3);
    store.setLayoutDensity('compact');
    store.setAccentColor('purple');
    store.setThemeMode('system');
    store.setTextSize('large');
    store.setHighContrast(true);
    store.setReduceAnimation(true);

    store.restorePresetAppearanceDefaults();

    expect(store.brightnessLevel,1);
    expect(store.layoutDensity,'comfortable');
    expect(store.accentColor,'teal');
    expect(store.themeMode,'system');
    expect(store.textSize,'large');
    expect(store.highContrast,true);
    expect(store.reduceAnimation,true);
  });

  test('startup worker migrates and returns reusable financial snapshot', () async {
    final path=store.path;
    final actorId=store.syncActorId;
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,26),totalCents:246800),
    );
    store.close();

    final raw=sqlite3.open(path);
    raw.execute('PRAGMA user_version = 8');
    raw.close();

    final prepared=await DatabaseStartupWorker.prepare(
      path:path,
      encryptionHexKey:null,
      syncActorId:actorId,
    );

    expect(prepared.schemaVersion,currentDatabaseSchemaVersion);
    expect(prepared.workerDebugName,DatabaseStartupWorker.debugName);
    expect(prepared.financialSnapshot.anchors.single.totalCents,246800);

    store=await LocalDatabase.openAtPath(
      path,
      syncActorId:actorId,
      initialFinancialSnapshot:prepared.financialSnapshot,
    );
    expect(
      identical(store.financialSnapshot,prepared.financialSnapshot),
      true,
    );
    expect(store.schemaVersion,currentDatabaseSchemaVersion);
  });

  test('database runtime profile is explicit and conservative', () {
    DatabaseRuntimeProfile.verify(store.db);
    expect(
      store.db.select('PRAGMA foreign_keys').single.values.single,
      1,
    );
    expect(
      store.db.select('PRAGMA busy_timeout').single.values.single,
      DatabaseRuntimeProfile.busyTimeoutMs,
    );
    expect(
      store.db
          .select('PRAGMA journal_mode')
          .single
          .values
          .single
          .toString()
          .toLowerCase(),
      DatabaseRuntimeProfile.journalMode,
    );
    expect(
      store.db.select('PRAGMA synchronous').single.values.single,
      DatabaseRuntimeProfile.synchronousLevel,
    );
    expect(
      store.db.select('PRAGMA temp_store').single.values.single,
      DatabaseRuntimeProfile.tempStore,
    );
  });

  test('encrypted database also applies the runtime profile', () async {
    store.close();
    final path=
        '${dir.path}${Platform.pathSeparator}runtime-encrypted.sqlite';
    final key=List.filled(64,'d').join();
    store=await LocalDatabase.openAtPath(
      path,
      encryptionHexKey:key,
    );

    DatabaseRuntimeProfile.verify(store.db);
    expect(store.verifyIntegrity(),'ok');
  });

  test('fresh database has settings defaults', () {
    expect(store.currencyCode,'GBP');
    expect(store.currencySymbol,'£');
    expect(store.dateFormat,'DD/MM/YYYY');
    expect(store.region,'england_wales');
    expect(store.layoutStyle,0);
    expect(store.layoutPresetId,'ocean_tide');
    expect(store.backupReminderDays,30);
    expect(store.automaticBackupDays,0);
    expect(store.onboardingComplete,false);
    expect(store.bankBalanceCorrectionThresholdCents,1);
    expect(store.schemaVersion,currentDatabaseSchemaVersion);

    final tables=store.db
        .select("SELECT name FROM sqlite_master WHERE type='table'")
        .map((r)=>r['name'].toString())
        .toSet();
    expect(tables,containsAll(<String>{
      'bank_pending_transactions',
      'bank_connection_states',
      'bank_sync_batches',
    }));
  });

  test('currency can be chosen before money exists but cannot relabel stored money', () {
    store.setCurrencyCode('EUR');
    expect(store.currencyCode,'EUR');
    expect(store.currencySymbol,'€');

    store.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,26),
      name:'Existing amount',
      amountCents:-1000,
    ));

    expect(
      ()=>store.setCurrencyCode('USD'),
      throwsA(isA<StateError>()),
    );
    expect(store.currencyCode,'EUR');
    expect(store.currencySymbol,'€');
  });

  test('backup reminder and automatic safety backup are independent', () {
    store.setBackupReminderDays(60);
    expect(store.backupReminderDays,60);
    store.setBackupReminderDays(0);
    expect(store.backupReminderDays,0);

    expect(store.automaticBackupDays,0);
    store.setAutomaticBackupDays(14);
    expect(store.automaticBackupDays,14);
    store.setAutomaticBackupDays(0);
    expect(store.automaticBackupDays,0);
  });

  test('appearance and accessibility preferences persist', () {
    expect(store.themeMode,'dark');
    expect(store.brightnessLevel,1);
    expect(store.textSize,'normal');
    expect(store.layoutDensity,'comfortable');
    expect(store.accentColor,'teal');
    expect(store.highContrast,false);
    expect(store.reduceAnimation,false);
    expect(store.updateChannel,'stable');

    store.setThemeMode('light');
    store.setBrightnessLevel(3);
    store.setTextSize('large');
    store.setLayoutDensity('compact');
    store.setAccentColor('blue');
    store.setHighContrast(true);
    store.setReduceAnimation(true);
    store.setUpdateChannel('test');

    expect(store.themeMode,'light');
    expect(store.brightnessLevel,3);
    expect(store.textSize,'large');
    expect(store.layoutDensity,'compact');
    expect(store.accentColor,'blue');
    expect(store.highContrast,true);
    expect(store.reduceAnimation,true);
    expect(store.updateChannel,'test');
  });

  test('database integrity check reports ok for a healthy database', () {
    expect(store.verifyIntegrity(),'ok');
  });


  test('reset financial data clears all banking operational state', () {
    final accountId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',
      accountType:'current',
      accountKind:'cash',
      sourceType:'connected',
      providerKey:'moneyhub',
      providerAccountRef:'acct-reset',
      connectionRef:'conn-reset',
    ));
    store.upsertBankConnectionState(const BankConnectionState(
      connectionRef:'conn-reset',
      providerKey:'moneyhub',
      status:'active',
    ));
    final batchId=store.createBankSyncBatch(BankSyncBatch(
      providerKey:'moneyhub',
      connectionRef:'conn-reset',
      startedAt:DateTime.utc(2026,9,25,8),
    ));
    store.upsertBankPendingTransaction(BankPendingTransaction(
      accountId:accountId,
      externalReference:'pending-reset',
      date:DateTime(2026,9,25),
      name:'Pending reset',
      amountCents:-100,
      direction:'out',
      observedAt:DateTime.utc(2026,9,25,8),
      syncBatchId:batchId,
    ));

    store.clearFinancialData();

    expect(store.balanceAccounts(activeOnly:false),isEmpty);
    expect(store.bankConnectionStates(),isEmpty);
    expect(store.bankPendingTransactions(),isEmpty);
    expect(
      store.db.select('SELECT COUNT(*) AS n FROM bank_sync_batches').single['n'],
      0,
    );
  });

  test('screen privacy defaults on and can be explicitly disabled', () {
    expect(store.screenPrivacyEnabled,true);
    store.setScreenPrivacyEnabled(false);
    expect(store.screenPrivacyEnabled,false);
  });

  test('balance check stores one combined anchor and account rows', () {
    final d=DateTime(2026,9,21);
    store.saveBalanceCheck(d,[
      BalanceAccountEntry(date:d,accountType:'current',accountName:'Current account',amountCents:120000),
      BalanceAccountEntry(date:d,accountType:'credit_card',accountName:'Credit card',amountCents:-20000),
    ]);
    expect(store.anchors().single.totalCents,120000);
    expect(store.accountEntriesForDate(d).length,2);
    expect(store.hasAnchorOn(d),true);
  });

  test('recorded repayments allow multiple payments on the same date', () {
    final id=store.insertDebt('Loan',100000,20000,paymentStartDate:DateTime(2026,10,1));
    final first=store.insertRepayment(id,DateTime(2026,10,1),15000);
    final second=store.insertRepayment(id,DateTime(2026,10,1),25000);
    var debt=store.debts().single;
    expect(debt.repayments.length,2);
    expect(debt.repayments.map((p)=>p.amountCents),containsAll(<int>[15000,25000]));

    store.deleteRepaymentById(first);
    debt=store.debts().single;
    expect(debt.repayments.length,1);
    expect(debt.repayments.single.id,second);
    expect(debt.repayments.single.amountCents,25000);
  });

  test('Recovery restore separates finance from optional app preferences', () async {
    final sourcePath=
        '${dir.path}${Platform.pathSeparator}preference-scope-source.sqlite';
    final source=await LocalDatabase.openAtPath(sourcePath);
    source.setCurrencyCode('EUR');
    source.setRegion('scotland');
    source.setLowBalanceThresholdCents(22200);
    source.setDateFormat('YYYY-MM-DD');
    source.setThemeMode('light');
    source.setTextSize('large');
    source.setHighContrast(true);
    source.setUpdateChannel('test');
    source.setAutomaticBackupDays(90);
    source.setOnboardingComplete(false);
    source.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,1),totalCents:123400),
    );
    source.close();

    store.setDateFormat('DD/MM/YYYY');
    store.setThemeMode('dark');
    store.setTextSize('normal');
    store.setHighContrast(false);
    store.setUpdateChannel('stable');
    store.setAutomaticBackupDays(7);
    store.setOnboardingComplete(true);

    store.restoreFromBackup(
      sourcePath,
      restorePreferences:false,
    );

    expect(store.currencyCode,'EUR');
    expect(store.region,'scotland');
    expect(store.lowBalanceThresholdCents,22200);
    expect(store.dateFormat,'DD/MM/YYYY');
    expect(store.themeMode,'dark');
    expect(store.textSize,'normal');
    expect(store.highContrast,false);
    expect(store.updateChannel,'stable');
    expect(store.automaticBackupDays,7);
    expect(store.onboardingComplete,true);
    expect(store.anchors().single.totalCents,123400);

    store.restoreFromBackup(
      sourcePath,
      restorePreferences:true,
    );

    expect(store.currencyCode,'EUR');
    expect(store.region,'scotland');
    expect(store.dateFormat,'YYYY-MM-DD');
    expect(store.themeMode,'light');
    expect(store.textSize,'large');
    expect(store.highContrast,true);
    expect(store.updateChannel,'test');
    expect(store.automaticBackupDays,90);
    expect(
      store.onboardingComplete,
      true,
      reason:'onboarding state is installation-local and is never restored',
    );
  });

  test('PIN verifier is not restored from another database', () async {
    store.setPinEnabled();
    final otherPath='${dir.path}${Platform.pathSeparator}other.sqlite';
    final other=await LocalDatabase.openAtPath(otherPath);
    other.addAnchor(BalanceAnchor(date:DateTime(2026,9,1),totalCents:50000));
    other.close();
    store.restoreFromBackup(otherPath);
    expect(store.pinEnabled,true);
    expect(store.anchors().single.totalCents,50000);
  });

  test('encrypted database and passphrase transfer hide SQLite headers and remain recoverable', () async {
    store.close();
    final encryptedPath='${dir.path}${Platform.pathSeparator}encrypted.sqlite';
    final key=List.filled(64,'1').join();
    store=await LocalDatabase.openAtPath(encryptedPath,encryptionHexKey:key);
    store.addAnchor(BalanceAnchor(date:DateTime(2026,9,21),totalCents:123400));
    store.close();

    final header=File(encryptedPath).readAsBytesSync().take(16).toList();
    final plainHeader='SQLite format 3'.codeUnits;
    expect(header.take(plainHeader.length).toList(),isNot(plainHeader));

    store=await LocalDatabase.openAtPath(encryptedPath,encryptionHexKey:key);
    final portable='${dir.path}${Platform.pathSeparator}portable.sqlite';
    await store.exportPortableCopy(portable,'correct horse battery staple');
    final portableHeader=File(portable).readAsBytesSync().take(16).toList();
    expect(portableHeader.take(plainHeader.length).toList(),isNot(plainHeader));

    final restoredPath='${dir.path}${Platform.pathSeparator}restored.sqlite';
    final restored=await LocalDatabase.openAtPath(restoredPath);
    expect(
      ()=>restored.inspectBackupCounts(portable,passphrase:'wrong passphrase'),
      throwsA(isA<FormatException>()),
    );
    restored.restoreFromBackup(portable,passphrase:'correct horse battery staple');
    expect(restored.anchors().single.totalCents,123400);
    expect(restored.pinEnabled,false);
    restored.close();
  });


  test('wrong Recovery Backup passphrase leaves live finance unchanged', () async {
    const passphrase='correct horse battery staple';
    final sourcePath=
        '${dir.path}${Platform.pathSeparator}wrong-pass-source.sqlite';
    final portablePath=
        '${dir.path}${Platform.pathSeparator}wrong-pass-recovery.sqlite';

    final source=await LocalDatabase.openAtPath(sourcePath);
    source.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,20),totalCents:999900),
    );
    await source.exportPortableCopy(portablePath,passphrase);
    source.close();

    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,21),totalCents:111100),
    );

    expect(
      ()=>store.restoreFromBackup(
        portablePath,
        passphrase:'definitely wrong passphrase',
      ),
      throwsA(isA<FormatException>()),
    );

    expect(store.anchors(),hasLength(1));
    expect(store.anchors().single.totalCents,111100);
  });


  test('portable backup strips installation-local sync trust state', () async {
    const passphrase='correct horse battery staple';
    const peer='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    store.db.execute(
      'INSERT INTO sync_peers('
      'peer_actor_id,display_name,identity_public_key,identity_fingerprint,'
      'trusted,paired_at'
      ') VALUES(?,?,?,?,1,?)',
      [
        peer,
        'Peer B',
        'test-key-material',
        'test-fingerprint',
        DateTime.utc(2026,9,27).toIso8601String(),
      ],
    );
    store.db.execute(
      'INSERT INTO sync_peer_acknowledgements('
      'peer_actor_id,origin_actor_id,actor_sequence'
      ') VALUES(?,?,?)',
      [peer,store.syncActorId,1],
    );
    store.db.execute(
      'INSERT INTO sync_received_changes('
      'change_uid,origin_actor_id,actor_sequence,group_uid,applied_at'
      ') VALUES(?,?,?,?,?)',
      [
        'test-received',
        peer,
        1,
        'test-group',
        DateTime.utc(2026,9,27).toIso8601String(),
      ],
    );
    store.db.execute(
      'INSERT INTO sync_conflicts('
      'conflict_uid,entity_type,entity_uid,incoming_change_uid,'
      'incoming_actor_id,incoming_actor_sequence,incoming_operation,'
      'incoming_base_vector_json,local_vector_json,status,created_at'
      ') VALUES(?,?,?,?,?,?,?,?,?,?,?)',
      [
        'test-conflict',
        'recurring_payment',
        'test-entity',
        'test-change',
        peer,
        2,
        'update',
        '{}',
        '{}',
        'open',
        DateTime.utc(2026,9,27).toIso8601String(),
      ],
    );

    final path=
        '${dir.path}${Platform.pathSeparator}sync-private-recovery.sqlite';
    await store.exportPortableCopy(path,passphrase);

    final backup=sqlite3.open(path,mode:OpenMode.readOnly);
    try{
      RecoveryBackupCrypto.applyProfileAndKey(backup,passphrase);
      for(final table in const <String>[
        'sync_apply_context',
        'sync_received_changes',
        'sync_conflicts',
        'sync_peer_acknowledgements',
        'sync_peers',
      ]){
        expect(
          backup.select('SELECT COUNT(*) AS n FROM $table').single['n'],
          0,
          reason:'$table must remain installation-local',
        );
      }
      expect(
        backup.select('SELECT COUNT(*) AS n FROM sync_metadata').single['n'],
        store.db.select('SELECT COUNT(*) AS n FROM sync_metadata').single['n'],
      );
    }finally{
      backup.close();
    }
  });


  test('portable backup strips live banking operational state', () async {
    store.close();
    final encryptedPath='${dir.path}${Platform.pathSeparator}banking-live.sqlite';
    final key=List.filled(64,'5').join();
    store=await LocalDatabase.openAtPath(
      encryptedPath,
      encryptionHexKey:key,
    );
    final accountId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',
      accountType:'current',
      accountKind:'cash',
      sourceType:'connected',
      providerKey:'moneyhub',
      providerAccountRef:'acct-1',
      connectionRef:'conn-1',
    ));
    store.upsertBankConnectionState(BankConnectionState(
      connectionRef:'conn-1',
      providerKey:'moneyhub',
      status:'active',
      consentExpiresAt:DateTime.utc(2026,12,1),
    ));
    final batchId=store.createBankSyncBatch(BankSyncBatch(
      providerKey:'moneyhub',
      connectionRef:'conn-1',
      startedAt:DateTime.utc(2026,9,25,8),
    ));
    store.upsertBankPendingTransaction(BankPendingTransaction(
      accountId:accountId,
      externalReference:'pending-1',
      date:DateTime(2026,9,25),
      name:'Pending card',
      amountCents:-1234,
      direction:'out',
      observedAt:DateTime.utc(2026,9,25,8),
      syncBatchId:batchId,
    ));
    store.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,20),
      name:'Booked history',
      amountCents:-2500,
      sourceType:'bank',
      accountId:accountId,
      externalReference:'booked-1',
      syncBatchId:batchId,
    ));

    final portable='${dir.path}${Platform.pathSeparator}banking-portable.sqlite';
    await store.exportPortableCopy(portable,'correct horse battery staple');
    store.markCreatedBackupVerified(
      portable,
      passphrase:'correct horse battery staple',
    );
    final preview=store.inspectBackupCounts(
      portable,
      passphrase:'correct horse battery staple',
    );
    expect(preview['banking_accounts'],1);

    final copy=sqlite3.open(portable,mode:OpenMode.readOnly);
    copy.execute("PRAGMA key='correct horse battery staple'");
    expect(
      (copy.select('SELECT COUNT(*) AS n FROM bank_connection_states').single['n'] as int),
      0,
    );
    expect(
      (copy.select('SELECT COUNT(*) AS n FROM bank_sync_batches').single['n'] as int),
      0,
    );
    expect(
      (copy.select('SELECT COUNT(*) AS n FROM bank_pending_transactions').single['n'] as int),
      0,
    );
    final account=copy.select(
      'SELECT source_type,provider_key,provider_account_ref,connection_ref '
      'FROM balance_accounts WHERE id=?',
      [accountId],
    ).single;
    expect(account['source_type'],'manual');
    expect(account['provider_key'],'moneyhub');
    expect(account['provider_account_ref'],'acct-1');
    expect(account['connection_ref'],isNull);
    expect(
      (copy.select(
        "SELECT COUNT(*) AS n FROM one_off_transactions WHERE external_reference='booked-1'",
      ).single['n'] as int),
      1,
    );
    copy.close();
  });

  test('restore clears stale banking state and keeps bank history disconnected', () async {
    final sourcePath='${dir.path}${Platform.pathSeparator}restore-bank-source.sqlite';
    final sourceKey=List.filled(64,'6').join();
    final source=await LocalDatabase.openAtPath(
      sourcePath,
      encryptionHexKey:sourceKey,
    );
    final accountId=source.insertBalanceAccount(const FinanceAccount(
      name:'Current',
      accountType:'current',
      accountKind:'cash',
      sourceType:'connected',
      providerKey:'moneyhub',
      providerAccountRef:'acct-restore',
      connectionRef:'conn-source',
    ));
    source.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,20),
      name:'Imported history',
      amountCents:-990,
      sourceType:'bank',
      accountId:accountId,
      externalReference:'history-1',
    ));
    source.recordBalanceReconciliation(BalanceReconciliationRecord(
      date:DateTime(2026,9,20),
      accountId:accountId,
      accountKind:'cash',
      calculatedCents:100000,
      reportedCents:99010,
      correctionCents:-990,
      balanceType:'interim_booked',
      providerKey:'moneyhub',
    ));
    final portable='${dir.path}${Platform.pathSeparator}restore-bank-portable.sqlite';
    await source.exportPortableCopy(portable,'correct horse battery staple');
    source.close();

    store.upsertBankConnectionState(const BankConnectionState(
      connectionRef:'stale-live',
      providerKey:'moneyhub',
      status:'active',
    ));
    final staleAccount=store.insertBalanceAccount(const FinanceAccount(
      name:'Stale',
      accountType:'current',
      accountKind:'cash',
      sourceType:'connected',
      providerKey:'moneyhub',
      providerAccountRef:'stale',
      connectionRef:'stale-live',
    ));
    store.upsertBankPendingTransaction(BankPendingTransaction(
      accountId:staleAccount,
      externalReference:'stale-pending',
      date:DateTime(2026,9,25),
      name:'Stale pending',
      amountCents:-100,
      direction:'out',
      observedAt:DateTime.utc(2026,9,25,8),
    ));
    store.createBankSyncBatch(BankSyncBatch(
      providerKey:'moneyhub',
      connectionRef:'stale-live',
      startedAt:DateTime.utc(2026,9,25,8),
    ));

    store.restoreFromBackup(
      portable,
      passphrase:'correct horse battery staple',
    );

    expect(store.bankConnectionStates(),isEmpty);
    expect(store.bankPendingTransactions(),isEmpty);
    expect(
      store.db.select('SELECT COUNT(*) AS n FROM bank_sync_batches').single['n'],
      0,
    );
    final restoredAccount=store.balanceAccounts(activeOnly:false).single;
    expect(restoredAccount.sourceType,'manual');
    expect(restoredAccount.isConnected,false);
    expect(restoredAccount.connectionRef,isNull);
    expect(restoredAccount.providerKey,'moneyhub');
    expect(restoredAccount.providerAccountRef,'acct-restore');
    expect(store.oneOffs().single.externalReference,'history-1');
    expect(store.oneOffs().single.sourceType,'bank');
    expect(store.balanceReconciliations(),hasLength(1));
  });

  test('encrypted internal backup restores with the device database key', () async {
    store.close();
    final encryptedPath='${dir.path}${Platform.pathSeparator}encrypted-live.sqlite';
    final key=List.filled(64,'3').join();
    store=await LocalDatabase.openAtPath(encryptedPath,encryptionHexKey:key);
    store.addAnchor(BalanceAnchor(date:DateTime(2026,9,21),totalCents:456700));

    final backup='${dir.path}${Platform.pathSeparator}internal-backup.sqlite';
    await store.exportEncryptedCopy(backup);
    final header=File(backup).readAsBytesSync().take(16).toList();
    expect(header.take('SQLite format 3'.length).toList(),isNot('SQLite format 3'.codeUnits));

    store.addAnchor(BalanceAnchor(date:DateTime(2026,9,22),totalCents:999900));
    store.restoreFromBackup(backup);
    expect(store.anchors().length,1);
    expect(store.anchors().single.totalCents,456700);
  });

  test('encrypted backup can be inspected before restore', () async {
    store.close();
    final encryptedPath='${dir.path}${Platform.pathSeparator}inspect-live.sqlite';
    final key=List.filled(64,'4').join();
    store=await LocalDatabase.openAtPath(encryptedPath,encryptionHexKey:key);
    store.addAnchor(BalanceAnchor(date:DateTime(2026,9,21),totalCents:321000));

    final backup='${dir.path}${Platform.pathSeparator}inspect-backup.sqlite';
    await store.exportEncryptedCopy(backup);
    store.markCreatedBackupVerified(backup);
    final details=store.inspectBackupDetails(backup);
    expect(details['schema_version'],currentDatabaseSchemaVersion);
    expect(details['compatible'],true);
    expect(details['has_manifest'],true);
    expect(details['backup_type'],'safety');
    expect(details['verification_state'],'verified');
    expect(details['balances'],1);
    expect(details['recurring'],0);
    expect(details['one_offs'],0);
    expect(details['accounts'],0);
    expect(details['preserved_occurrences'],0);
  });

  test('0.01 never silently rekeys an existing plaintext database', () async {
    store.close();
    final path='${dir.path}${Platform.pathSeparator}legacy-plaintext.sqlite';
    final plain=await LocalDatabase.openAtPath(path);
    plain.addAnchor(BalanceAnchor(date:DateTime(2026,9,1),totalCents:77700));
    plain.close();

    final key=List.filled(64,'2').join();
    await expectLater(
      LocalDatabase.openAtPath(path,encryptionHexKey:key),
      throwsA(isA<StateError>()),
    );

    final reopened=await LocalDatabase.openAtPath(path);
    expect(reopened.anchors().single.totalCents,77700);
    reopened.close();
    store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}test.sqlite',
    );
  });



  test('normal startup does not create a pre-migration database copy', () async {
    final path=store.path;
    final rollback=File(
      '${File(path).parent.path}${Platform.pathSeparator}money_calendar.pre_migration.sqlite',
    );
    expect(rollback.existsSync(),false);

    store.close();
    store=await LocalDatabase.openAtPath(path);
    expect(rollback.existsSync(),false);
  });

  test('non-financial audit writes do not invalidate finance snapshot', () {
    final before=store.financialSnapshot;

    store.setThemeMode('light');
    store.setLayoutStyle(3);
    store.setLockTimeoutSeconds(60);

    final after=store.financialSnapshot;
    expect(identical(before,after),true);
  });

  test('app preferences are loaded as one cached settings object and refreshed after writes', () {
    final first=store.appPreferences;
    final second=store.appPreferences;
    expect(identical(first,second),true);
    expect(first.themeMode,'dark');

    store.setThemeMode('light');
    store.setLayoutStyle(4);
    store.setHighContrast(true);

    final updated=store.appPreferences;
    expect(identical(first,updated),false);
    expect(updated.themeMode,'light');
    expect(updated.layoutStyle,4);
    expect(updated.highContrast,true);
    expect(store.themeMode,'light');
    expect(store.layoutStyle,4);
    expect(store.layoutPresetId,'sakura_pastel');
  });

  test('financial snapshot is refreshed after audited writes', () {
    final before=store.financialSnapshot;
    expect(before.anchors,isEmpty);

    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,23),totalCents:123400),
    );

    final after=store.financialSnapshot;
    expect(identical(before,after),false);
    expect(after.anchors.single.totalCents,123400);
  });

  test('sync metadata keeps a stable uid and advances revision', () {
    store.addRecurring(
      RecurringPayment(
        name:'Salary',
        amountCents:250000,
        frequency:'monthly',
        dueDay:28,
      ),
    );
    final recurring=store.recurringPayments().single;
    final first=store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;

    store.updateRecurring(
      recurring.copyWith(name:'Salary updated'),
    );
    final updated=store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;

    expect(updated['uid'],first['uid']);
    expect(updated['revision'] as int,greaterThan(first['revision'] as int));
    expect(updated['deleted'],0);

    store.deleteRecurringWithFrozenHistory(
      recurring,
      const <PaymentOccurrence>[],
      DateTime(2026,8,31),
    );
    final deleted=store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;
    expect(deleted['uid'],first['uid']);
    expect(deleted['deleted'],1);
  });

  test('debt conflict updates preserve row and sync identity', () {
    final debtId=store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate:DateTime(2026,10,1),
    );
    final effective=DateTime(2026,11,1);
    store.upsertDebtPaymentChange(debtId,effective,18000);
    final firstRow=store.db.select(
      'SELECT id FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',
      [debtId,'2026-11-01'],
    ).single;
    final firstId=firstRow['id'] as int;
    final firstMeta=store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='debt_payment_change' AND local_key=?",
      ['$firstId'],
    ).single['uid'];

    store.upsertDebtPaymentChange(debtId,effective,17500);
    final secondRow=store.db.select(
      'SELECT id,payment_cents FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',
      [debtId,'2026-11-01'],
    ).single;
    final secondMeta=store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='debt_payment_change' AND local_key=?",
      ['$firstId'],
    ).single['uid'];

    expect(secondRow['id'],firstId);
    expect(secondRow['payment_cents'],17500);
    expect(secondMeta,firstMeta);
  });

  test('holiday conflict update preserves sync identity', () {
    final date=DateTime(2026,12,31);
    store.insertHoliday(date,'First name');
    final firstMeta=store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='bank_holiday' AND local_key=?",
      ['2026-12-31'],
    ).single['uid'];

    store.insertHoliday(date,'Updated name');
    final secondMeta=store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='bank_holiday' AND local_key=?",
      ['2026-12-31'],
    ).single['uid'];

    expect(
      store.db.select(
        'SELECT name FROM bank_holidays WHERE holiday_date=?',
        ['2026-12-31'],
      ).single['name'],
      'Updated name',
    );
    expect(secondMeta,firstMeta);
  });

  test('audit history does not retain financial names', () {
    store.addRecurring(
      RecurringPayment(
        name:'Private salary description',
        amountCents:150000,
        frequency:'monthly',
        dueDay:1,
      ),
    );
    final audit=store.recentAudit().first;
    expect(audit['entity_type'],'recurring_payment');
    expect(audit['details'],'');
  });

  test('recurring payment metadata and frozen history persist', () {
    store.addRecurring(RecurringPayment(
      name:'Salary',amountCents:250000,direction:'in',category:'Income',iconKey:'salary',
      frequency:'monthly',dueDay:28,workingDayRule:'previous_working_day',startDate:DateTime(2026,1,1),
    ));
    final saved=store.recurringPayments().single;
    expect(saved.direction,'in');
    expect(saved.category,'Income');
    expect(saved.iconKey,'salary');

    final through=DateTime(2026,8,31);
    store.freezeRecurringHistory(saved,[
      PaymentOccurrence(
        recurringPaymentId:saved.id,date:DateTime(2026,8,28),name:'Salary',
        amountCents:250000,direction:'in',category:'Income',iconKey:'salary',
      )
    ],through);

    final frozen=store.recurringPayments().single;
    expect(frozen.frozenThrough,through);
    expect(store.paymentOccurrences().single.category,'Income');
  });

  test('deleting recurring rule preserves frozen historical occurrences', () {
    store.addRecurring(RecurringPayment(
      name:'Rent',amountCents:-90000,direction:'out',category:'Housing',iconKey:'home',
      frequency:'monthly',dueDay:1,startDate:DateTime(2026,1,1),
    ));
    final saved=store.recurringPayments().single;
    store.freezeRecurringHistory(saved,[
      PaymentOccurrence(
        recurringPaymentId:saved.id,date:DateTime(2026,8,3),name:'Rent',
        amountCents:-90000,direction:'out',category:'Housing',iconKey:'home',
      )
    ],DateTime(2026,8,31));
    store.deleteRecurringWithFrozenHistory(
      saved,
      const <PaymentOccurrence>[],
      DateTime(2026,8,31),
    );
    expect(store.recurringPayments(),isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId,saved.id);
  });

  test('recurring delete undo restores exact identity and history links', () {
    store.addRecurring(RecurringPayment(
      name:'Rent',
      amountCents:-90000,
      frequency:'monthly',
      dueDay:1,
      startDate:DateTime(2026,1,1),
    ));
    final saved=store.recurringPayments().single;
    final metaBefore=store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${saved.id}'],
    ).single['uid'];
    final through=DateTime(2026,8,31);
    final snapshots=<PaymentOccurrence>[
      PaymentOccurrence(
        recurringPaymentId:saved.id,
        date:DateTime(2026,8,3),
        name:saved.name,
        amountCents:saved.amountCents,
        direction:saved.direction,
        category:saved.category,
        iconKey:saved.iconKey,
      ),
    ];

    final occurrenceIds=store.deleteRecurringWithFrozenHistory(
      saved,
      snapshots,
      through,
    );
    expect(store.recurringPayments(),isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId,saved.id);

    store.restoreDeletedRecurring(
      saved.copyWith(frozenThrough:through),
      occurrenceIds:occurrenceIds,
    );
    final restored=store.recurringPayments().single;
    expect(restored.id,saved.id);
    expect(restored.startDate,saved.startDate);
    expect(store.paymentOccurrences().single.recurringPaymentId,saved.id);

    final metaAfter=store.db.select(
      "SELECT uid,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${saved.id}'],
    ).single;
    expect(metaAfter['uid'],metaBefore);
    expect(metaAfter['deleted'],0);
  });

  test('one-off transactions support metadata edit and delete', () {
    final date=DateTime(2026,9,18);
    store.addOneOff(OneOffTransaction(
      date:date,name:'Car repair',amountCents:-21500,direction:'out',category:'Transport',iconKey:'car',
    ));
    var tx=store.oneOffs().single;
    expect(tx.direction,'out');
    expect(tx.category,'Transport');
    expect(tx.iconKey,'car');

    store.updateOneOff(tx.copyWith(name:'Car service',amountCents:-22000));
    tx=store.oneOffs().single;
    expect(tx.name,'Car service');
    expect(tx.amountCents,-22000);

    store.deleteOneOff(tx.id!);
    expect(store.oneOffs(),isEmpty);
  });


  test('bank transaction and reconciliation provenance round-trip', () {
    final observed=DateTime.utc(2026,9,24,12,30);
    final booked=DateTime.utc(2026,9,24,12,5);
    final effective=DateTime.utc(2026,9,24,12,0);

    store.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,24),
      name:'Bank item',
      amountCents:-1234,
      sourceType:'bank',
      externalReference:'bank-1',
      providerStatus:'booked',
      observedAt:observed,
      providerBookedAt:booked,
      syncBatchId:7,
    ));
    final tx=store.oneOffs().single;
    expect(tx.providerStatus,'booked');
    expect(tx.observedAt,observed);
    expect(tx.providerBookedAt,booked);
    expect(tx.syncBatchId,7);

    store.recordBalanceReconciliation(BalanceReconciliationRecord(
      date:DateTime(2026,9,24),
      accountKind:'cash',
      calculatedCents:100000,
      reportedCents:99000,
      correctionCents:-1000,
      effectiveAt:effective,
      observedAt:observed,
      syncBatchId:7,
      balanceType:'interim_booked',
      providerKey:'test-provider',
    ));
    final reconciliation=store.balanceReconciliations().single;
    expect(reconciliation.effectiveAt,effective);
    expect(reconciliation.observedAt,observed);
    expect(reconciliation.syncBatchId,7);
    expect(reconciliation.balanceType,'interim_booked');
    expect(reconciliation.providerKey,'test-provider');
  });

  test('bank balance check provenance round-trips on anchor and account entry', () {
    final accountId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',
      accountType:'current',
      accountKind:'cash',
      sourceType:'connected',
      providerKey:'test-provider',
      providerAccountRef:'acct-1',
      connectionRef:'conn-1',
    ));
    final date=DateTime(2026,9,24);
    final effective=DateTime.utc(2026,9,24,9,30);

    store.saveBalanceCheck(
      date,
      [
        BalanceAccountEntry(
          accountId:accountId,
          date:date,
          accountType:'current',
          accountName:'Current',
          accountKind:'cash',
          amountCents:85000,
          sourceType:'bank',
          sourceSyncBatchId:9,
        ),
      ],
      sourceType:'bank',
      sourceSyncBatchId:9,
      effectiveAt:effective,
    );

    final anchor=store.anchors().single;
    expect(anchor.effectiveAt,effective);
    expect(anchor.sourceSyncBatchId,9);
    final entry=store.accountEntriesForDate(date).single;
    expect(entry.sourceType,'bank');
    expect(entry.sourceSyncBatchId,9);
  });

  test('bank operational state persists without credentials', () {
    final accountId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',
      accountType:'current',
      accountKind:'cash',
      sourceType:'connected',
      providerKey:'test-provider',
      providerAccountRef:'acct-1',
      connectionRef:'conn-1',
    ));
    final observed=DateTime.utc(2026,9,24,10);

    store.upsertBankPendingTransaction(BankPendingTransaction(
      accountId:accountId,
      externalReference:'pending-1',
      date:DateTime(2026,9,24),
      name:'Pending card',
      amountCents:-2500,
      direction:'out',
      observedAt:observed,
      syncBatchId:1,
    ));
    final pending=store.bankPendingTransactions(accountId:accountId).single;
    expect(pending.externalReference,'pending-1');
    expect(pending.observedAt,observed);
    expect(pending.syncBatchId,1);

    store.upsertBankConnectionState(BankConnectionState(
      connectionRef:'conn-1',
      providerKey:'test-provider',
      status:'active',
      consentExpiresAt:DateTime.utc(2026,12,1),
      lastSuccessfulSyncAt:observed,
    ));
    final connection=store.bankConnectionState('conn-1');
    expect(connection,isNotNull);
    expect(connection!.status,'active');
    expect(store.bankConnectionStates(),hasLength(1));

    final batchId=store.createBankSyncBatch(BankSyncBatch(
      providerKey:'test-provider',
      connectionRef:'conn-1',
      startedAt:observed,
    ));
    store.completeBankSyncBatch(
      batchId,
      status:'failed',
      completedAt:observed.add(const Duration(minutes:1)),
      retryCount:1,
      nextRetryAt:observed.add(const Duration(minutes:2)),
      errorCode:'transient_network',
    );
    final batch=store.db.select(
      'SELECT * FROM bank_sync_batches WHERE id=?',
      [batchId],
    ).single;
    expect(batch['status'],'failed');
    expect(batch['retry_count'],1);
    expect(batch['error_code'],'transient_network');
  });

  test('debt future changes and balance corrections persist', () {
    final id=store.insertDebt('Card',150000,20000,paymentStartDate:DateTime(2026,10,1));
    store.insertRepayment(id,DateTime(2026,9,20),30000,status:'recorded');
    store.upsertDebtPaymentChange(id,DateTime(2026,11,1),25000);
    store.upsertDebtBalanceAnchor(id,DateTime(2026,9,21),118000,note:'Statement balance');

    final debt=store.debts().single;
    expect(debt.repayments.single.status,'recorded');
    expect(debt.paymentChanges.single.paymentCents,25000);
    expect(debt.balanceAnchors.single.balanceCents,118000);
    expect(debt.balanceAnchors.single.note,'Statement balance');
  });

  test('deleting debt removes recorded payments changes and balance corrections', () {
    final id=store.insertDebt('Card',150000,20000,paymentStartDate:DateTime(2026,10,1));
    store.insertRepayment(id,DateTime(2026,9,20),30000,status:'extra');
    store.upsertDebtPaymentChange(id,DateTime(2026,11,1),25000);
    store.upsertDebtBalanceAnchor(id,DateTime(2026,9,21),118000);
    store.deleteDebt(id);
    expect(store.debts(),isEmpty);
  });

  test('persistent balance accounts separate cash liabilities and net position', () {
    final currentId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',accountType:'current',accountKind:'cash',
    ));
    final cardId=store.insertBalanceAccount(const FinanceAccount(
      name:'Card',accountType:'credit_card',accountKind:'liability',
    ));
    final d=DateTime(2026,9,22);
    store.saveBalanceCheck(d,[
      BalanceAccountEntry(accountId:currentId,date:d,accountType:'current',accountName:'Current',accountKind:'cash',amountCents:150000),
      BalanceAccountEntry(accountId:cardId,date:d,accountType:'credit_card',accountName:'Card',accountKind:'liability',amountCents:-40000),
    ]);

    expect(store.anchors().single.totalCents,150000);
    expect(store.availableCashForDate(d),150000);
    expect(store.liabilitiesForDate(d),40000);
    expect(store.netPositionForDate(d),110000);
    expect(store.balanceAccounts().length,2);
  });

  test('linked liability balance check updates debt without reducing calendar cash twice', () {
    final debtId=store.insertDebt('Card debt',90000,10000,paymentStartDate:DateTime(2026,10,1));
    final currentId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',accountType:'current',accountKind:'cash',
    ));
    final cardId=store.insertBalanceAccount(FinanceAccount(
      name:'Credit card',accountType:'credit_card',accountKind:'liability',linkedDebtId:debtId,
    ));
    final d=DateTime(2026,9,22);
    store.saveBalanceCheck(d,[
      BalanceAccountEntry(accountId:currentId,date:d,accountType:'current',accountName:'Current',accountKind:'cash',amountCents:200000),
      BalanceAccountEntry(accountId:cardId,date:d,accountType:'credit_card',accountName:'Credit card',accountKind:'liability',amountCents:-75000),
    ]);

    final debt=store.debts().single;
    expect(debt.balanceAnchors.single.balanceCents,75000);
    expect(store.anchors().single.totalCents,200000);
    expect(store.netPositionForDate(d),125000);
  });

  test('debt balance correction updates linked liability entry but not cash anchor', () {
    final debtId=store.insertDebt('Loan',120000,10000,paymentStartDate:DateTime(2026,10,1));
    final cashId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',accountType:'current',accountKind:'cash',
    ));
    final loanId=store.insertBalanceAccount(FinanceAccount(
      name:'Loan balance',accountType:'loan',accountKind:'liability',linkedDebtId:debtId,
    ));
    final d=DateTime(2026,9,22);
    store.saveBalanceCheck(d,[
      BalanceAccountEntry(accountId:cashId,date:d,accountType:'current',accountName:'Current',accountKind:'cash',amountCents:180000),
      BalanceAccountEntry(accountId:loanId,date:d,accountType:'loan',accountName:'Loan balance',accountKind:'liability',amountCents:-120000),
    ]);
    store.upsertDebtBalanceAnchor(debtId,d,100000,note:'Manual current balance');

    expect(store.anchors().single.totalCents,180000);
    expect(store.liabilitiesForDate(d),100000);
    expect(store.netPositionForDate(d),80000);
  });

  test('archiving an account preserves historical balance entries', () {
    final id=store.insertBalanceAccount(const FinanceAccount(
      name:'Savings',accountType:'savings',accountKind:'cash',
    ));
    final d=DateTime(2026,9,22);
    store.saveBalanceCheck(d,[
      BalanceAccountEntry(accountId:id,date:d,accountType:'savings',accountName:'Savings',accountKind:'cash',amountCents:50000),
    ]);
    store.archiveBalanceAccount(id);

    expect(store.balanceAccounts(),isEmpty);
    expect(store.balanceAccounts(activeOnly:false).single.active,false);
    expect(store.accountEntriesForDate(d).single.amountCents,50000);
  });

  test('deleting a linked debt keeps account and removes only the link', () {
    final debtId=store.insertDebt('Card',80000,10000,paymentStartDate:DateTime(2026,10,1));
    store.insertBalanceAccount(FinanceAccount(
      name:'Card',accountType:'credit_card',accountKind:'liability',linkedDebtId:debtId,
    ));
    store.deleteDebt(debtId);

    final account=store.balanceAccounts().single;
    expect(account.linkedDebtId,isNull);
    expect(store.debts(),isEmpty);
  });

  test('balance correction replace and delete preserve saved accounts', () {
    final debtId=store.insertDebt('Card debt',90000,10000,paymentStartDate:DateTime(2026,10,1));
    final cashId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',accountType:'current',accountKind:'cash',
    ));
    final cardId=store.insertBalanceAccount(FinanceAccount(
      name:'Card',accountType:'credit_card',accountKind:'liability',linkedDebtId:debtId,
    ));
    final oldDate=DateTime(2026,9,20);
    final newDate=DateTime(2026,9,22);
    store.saveBalanceCheck(oldDate,[
      BalanceAccountEntry(accountId:cashId,date:oldDate,accountType:'current',accountName:'Current',accountKind:'cash',amountCents:150000),
      BalanceAccountEntry(accountId:cardId,date:oldDate,accountType:'credit_card',accountName:'Card',accountKind:'liability',amountCents:-70000),
    ]);

    store.replaceBalanceCheck(oldDate,newDate,[
      BalanceAccountEntry(accountId:cashId,date:newDate,accountType:'current',accountName:'Current',accountKind:'cash',amountCents:165000),
      BalanceAccountEntry(accountId:cardId,date:newDate,accountType:'credit_card',accountName:'Card',accountKind:'liability',amountCents:-65000),
    ]);

    expect(store.hasAnchorOn(oldDate),false);
    expect(store.accountEntriesForDate(oldDate),isEmpty);
    expect(store.hasAnchorOn(newDate),true);
    expect(store.anchors().single.totalCents,165000);
    expect(store.liabilitiesForDate(newDate),65000);
    expect(store.debts().single.balanceAnchors.single.date,newDate);
    expect(store.debts().single.balanceAnchors.single.balanceCents,65000);

    store.deleteBalanceCheck(newDate);
    expect(store.anchors(),isEmpty);
    expect(store.accountEntriesForDate(newDate),isEmpty);
    expect(store.debts().single.balanceAnchors,isEmpty);
    expect(store.balanceAccounts().length,2);
  });


  test('bank operational schema contains no credential columns', () {
    final rows=store.db.select(
      "SELECT sql FROM sqlite_master WHERE type='table' AND name IN "
      "('bank_connection_states','bank_sync_batches','bank_pending_transactions')",
    );
    final ddl=rows.map((r)=>r['sql'].toString().toLowerCase()).join('\n');

    for(final forbidden in const <String>[
      'access_token',
      'refresh_token',
      'client_secret',
      'password',
      'sort_code',
      'account_number',
      'bank_pin',
    ]){
      expect(ddl, isNot(contains(forbidden)));
    }
  });

  test('schema 2 backup restores into schema 3 without authenticated banking state', () async {
    final sourcePath='${dir.path}${Platform.pathSeparator}schema2-restore.sqlite';
    final source=await LocalDatabase.openAtPath(sourcePath);
    final accountId=source.insertBalanceAccount(const FinanceAccount(
      name:'Legacy connected',
      accountType:'current',
      accountKind:'cash',
      sourceType:'connected',
      providerKey:'moneyhub',
      providerAccountRef:'legacy-acct',
      connectionRef:'legacy-conn',
    ));
    source.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,1),
      name:'Legacy booked history',
      amountCents:-321,
      sourceType:'bank',
      accountId:accountId,
      externalReference:'legacy-booked-1',
    ));
    source.addAnchor(BalanceAnchor(
      date:DateTime(2026,9,1),
      totalCents:123400,
    ));
    source.close();

    final raw=sqlite3.open(sourcePath);
    void dropColumnIfExists(String table,String column){
      _dropTriggersForSchemaFixture(raw,table);
      final columns=raw.select('PRAGMA table_info($table)')
          .map((r)=>r['name'].toString())
          .toSet();
      if(columns.contains(column)){
        raw.execute('ALTER TABLE $table DROP COLUMN $column');
      }
    }

    raw.execute('DROP INDEX IF EXISTS idx_bank_pending_account');
    raw.execute('DROP INDEX IF EXISTS idx_bank_sync_connection');
    raw.execute('DROP TABLE IF EXISTS bank_pending_transactions');
    raw.execute('DROP TABLE IF EXISTS bank_connection_states');
    raw.execute('DROP TABLE IF EXISTS bank_sync_batches');
    for(final item in const <(String,String)>[
      ('one_off_transactions','provider_status'),
      ('one_off_transactions','observed_at'),
      ('one_off_transactions','provider_booked_at'),
      ('one_off_transactions','sync_batch_id'),
      ('balance_anchors','effective_at'),
      ('balance_anchors','source_sync_batch_id'),
      ('balance_account_entries','source_type'),
      ('balance_account_entries','source_sync_batch_id'),
      ('balance_reconciliations','effective_at'),
      ('balance_reconciliations','observed_at'),
      ('balance_reconciliations','sync_batch_id'),
      ('balance_reconciliations','balance_type'),
      ('balance_reconciliations','provider_key'),
    ]){
      dropColumnIfExists(item.$1,item.$2);
    }
    raw.execute('PRAGMA user_version = 2');
    raw.dispose();

    store.restoreFromBackup(sourcePath);

    expect(store.schemaVersion,currentDatabaseSchemaVersion);
    expect(store.anchors().single.totalCents,123400);
    expect(store.bankConnectionStates(),isEmpty);
    expect(store.bankPendingTransactions(),isEmpty);
    expect(
      store.db.select('SELECT COUNT(*) AS n FROM bank_sync_batches').single['n'],
      0,
    );
    final restored=store.balanceAccounts(activeOnly:false).single;
    expect(restored.sourceType,'manual');
    expect(restored.connectionRef,isNull);
    expect(restored.providerKey,'moneyhub');
    expect(restored.providerAccountRef,'legacy-acct');
    expect(store.oneOffs().single.externalReference,'legacy-booked-1');
    expect(store.oneOffs().single.sourceType,'bank');
  });

  test('schema 3 migration turns screenshot protection off once', () async {
    final path=store.path;
    store.setScreenPrivacyEnabled(true);
    store.close();

    final raw=sqlite3.open(path);
    raw.execute('PRAGMA user_version = 3');
    raw.dispose();

    store=await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion,currentDatabaseSchemaVersion);
    expect(store.screenPrivacyEnabled,false);

    store.setScreenPrivacyEnabled(true);
    expect(store.screenPrivacyEnabled,true);
  });

  test('schema 2 database migrates to schema 3 without losing finance data', () async {
    final path=store.path;
    store.addAnchor(BalanceAnchor(date:DateTime(2026,9,1),totalCents:123400));
    store.close();

    final raw=sqlite3.open(path);
    void dropColumnIfExists(String table,String column){
      _dropTriggersForSchemaFixture(raw,table);
      final columns=raw.select('PRAGMA table_info($table)')
          .map((r)=>r['name'].toString())
          .toSet();
      if(columns.contains(column)){
        raw.execute('ALTER TABLE $table DROP COLUMN $column');
      }
    }

    raw.execute('DROP INDEX IF EXISTS idx_bank_pending_account');
    raw.execute('DROP INDEX IF EXISTS idx_bank_sync_connection');
    raw.execute('DROP TABLE IF EXISTS bank_pending_transactions');
    raw.execute('DROP TABLE IF EXISTS bank_connection_states');
    raw.execute('DROP TABLE IF EXISTS bank_sync_batches');

    for(final item in const <(String,String)>[
      ('one_off_transactions','provider_status'),
      ('one_off_transactions','observed_at'),
      ('one_off_transactions','provider_booked_at'),
      ('one_off_transactions','sync_batch_id'),
      ('balance_anchors','effective_at'),
      ('balance_anchors','source_sync_batch_id'),
      ('balance_account_entries','source_type'),
      ('balance_account_entries','source_sync_batch_id'),
      ('balance_reconciliations','effective_at'),
      ('balance_reconciliations','observed_at'),
      ('balance_reconciliations','sync_batch_id'),
      ('balance_reconciliations','balance_type'),
      ('balance_reconciliations','provider_key'),
    ]){
      dropColumnIfExists(item.$1,item.$2);
    }
    raw.execute('PRAGMA user_version = 2');
    raw.dispose();

    store=await LocalDatabase.openAtPath(path);

    expect(store.schemaVersion,currentDatabaseSchemaVersion);
    expect(store.anchors().single.totalCents,123400);

    final tables=store.db
        .select("SELECT name FROM sqlite_master WHERE type='table'")
        .map((r)=>r['name'].toString())
        .toSet();
    expect(tables,containsAll(<String>{
      'bank_pending_transactions',
      'bank_connection_states',
      'bank_sync_batches',
    }));
  });


  test('schema 1 database migrates to current schema without losing finance data', () async {
    final path=store.path;
    store.addAnchor(BalanceAnchor(date:DateTime(2026,9,1),totalCents:123400));
    store.close();

    final raw=sqlite3.open(path);
    void dropColumnIfExists(String table,String column){
      _dropTriggersForSchemaFixture(raw,table);
      final columns=raw.select('PRAGMA table_info($table)')
          .map((r)=>r['name'].toString())
          .toSet();
      if(columns.contains(column)){
        raw.execute('ALTER TABLE $table DROP COLUMN $column');
      }
    }

    raw.execute('DROP INDEX IF EXISTS idx_bank_pending_account');
    raw.execute('DROP INDEX IF EXISTS idx_bank_sync_connection');
    raw.execute('DROP TABLE IF EXISTS bank_pending_transactions');
    raw.execute('DROP TABLE IF EXISTS bank_connection_states');
    raw.execute('DROP TABLE IF EXISTS bank_sync_batches');
    for(final item in const <(String,String)>[
      ('one_off_transactions','provider_status'),
      ('one_off_transactions','observed_at'),
      ('one_off_transactions','provider_booked_at'),
      ('one_off_transactions','sync_batch_id'),
      ('balance_anchors','effective_at'),
      ('balance_anchors','source_sync_batch_id'),
      ('balance_account_entries','source_type'),
      ('balance_account_entries','source_sync_batch_id'),
    ]){
      dropColumnIfExists(item.$1,item.$2);
    }

    raw.execute('DROP INDEX IF EXISTS idx_bank_transaction_external');
    raw.execute('DROP INDEX IF EXISTS idx_balance_reconciliation_date');
    raw.execute('DROP TABLE IF EXISTS balance_reconciliations');
    raw.execute('ALTER TABLE settings DROP COLUMN bank_balance_correction_threshold_cents');
    raw.execute('ALTER TABLE one_off_transactions DROP COLUMN source_type');
    raw.execute('ALTER TABLE one_off_transactions DROP COLUMN account_id');
    raw.execute('ALTER TABLE one_off_transactions DROP COLUMN external_reference');
    raw.execute('ALTER TABLE one_off_transactions DROP COLUMN match_state');
    raw.execute('ALTER TABLE one_off_transactions DROP COLUMN matched_recurring_payment_id');
    raw.execute('ALTER TABLE one_off_transactions DROP COLUMN matched_scheduled_date');
    raw.execute('ALTER TABLE balance_anchors DROP COLUMN source_type');
    raw.execute('ALTER TABLE balance_anchors DROP COLUMN correction_cents');
    raw.execute('ALTER TABLE balance_anchors DROP COLUMN source_account_id');
    _dropTriggersForSchemaFixture(raw,'balance_accounts');
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN source_type');
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN provider_key');
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN provider_account_ref');
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN connection_ref');
    raw.execute('PRAGMA user_version = 1');
    raw.dispose();

    store=await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion,currentDatabaseSchemaVersion);
    expect(store.anchors().single.totalCents,123400);
    expect(store.anchors().single.sourceType,'manual');
    expect(store.bankBalanceCorrectionThresholdCents,1);
  });


  test('created backup passes strict verification', () async {
    final backupPath=
        '${dir.path}${Platform.pathSeparator}verified-backup.sqlite';
    final backup=await LocalDatabase.openAtPath(backupPath);
    backup.addAnchor(BalanceAnchor(
      date:DateTime(2026,9,1),
      totalCents:123400,
    ));
    backup.close();

    expect(
      ()=>store.verifyCreatedBackup(backupPath),
      returnsNormally,
    );
  });

  test('created backup verification rejects missing required settings row', () async {
    final backupPath=
        '${dir.path}${Platform.pathSeparator}invalid-backup.sqlite';
    final backup=await LocalDatabase.openAtPath(backupPath);
    backup.close();

    final raw=sqlite3.open(backupPath);
    raw.execute('DELETE FROM settings');
    raw.dispose();

    expect(
      ()=>store.verifyCreatedBackup(backupPath),
      throwsA(isA<FormatException>()),
    );
  });


  test('verified Safety Backup rejects truncation after verification', () async {
    final livePath=
        '${dir.path}${Platform.pathSeparator}truncated-live.sqlite';
    final backupPath=
        '${dir.path}${Platform.pathSeparator}truncated-safety.sqlite';
    final key=List<String>.filled(64,'8').join();
    final encrypted=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:key,
    );
    try{
      encrypted.addAnchor(
        BalanceAnchor(date:DateTime(2026,9,27),totalCents:123456),
      );
      await encrypted.exportEncryptedCopy(backupPath);
      encrypted.verifyCreatedBackup(
        backupPath,
        allowCreatedState:true,
      );
      encrypted.markCreatedBackupVerified(backupPath);
      encrypted.verifyCreatedBackup(backupPath);

      final file=File(backupPath);
      final bytes=file.readAsBytesSync();
      file.writeAsBytesSync(
        bytes.take(128).toList(growable:false),
        flush:true,
      );

      expect(
        ()=>encrypted.verifyCreatedBackup(backupPath),
        throwsA(anything),
      );
    }finally{
      encrypted.close();
    }
  });

  test('verified Safety Backup rejects unsupported future schema', () async {
    final livePath=
        '${dir.path}${Platform.pathSeparator}future-schema-live.sqlite';
    final backupPath=
        '${dir.path}${Platform.pathSeparator}future-schema-safety.sqlite';
    final key=List<String>.filled(64,'9').join();
    final encrypted=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:key,
    );
    try{
      await encrypted.exportEncryptedCopy(backupPath);
      encrypted.verifyCreatedBackup(
        backupPath,
        allowCreatedState:true,
      );
      encrypted.markCreatedBackupVerified(backupPath);

      final raw=sqlite3.open(backupPath);
      try{
        raw.execute("PRAGMA hexkey='$key'");
        raw.execute(
          'PRAGMA user_version = ${currentDatabaseSchemaVersion+1}',
        );
      }finally{
        raw.close();
      }

      expect(
        ()=>encrypted.verifyCreatedBackup(backupPath),
        throwsA(
          isA<FormatException>().having(
            (error)=>error.toString(),
            'message',
            contains('does not match the current schema'),
          ),
        ),
      );
    }finally{
      encrypted.close();
    }
  });

  test('migration rollback snapshot is a verified SQLite snapshot', () async {
    final path=store.path;
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,10),totalCents:456700),
    );
    store.close();

    final raw=sqlite3.open(path);
    raw.execute('PRAGMA user_version = 4');
    raw.close();

    store=await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion,currentDatabaseSchemaVersion);

    final rollback=File(
      '${File(path).parent.path}${Platform.pathSeparator}'
      'money_calendar.pre_migration.sqlite',
    );
    expect(rollback.existsSync(),true);

    final snapshot=sqlite3.open(rollback.path,mode:OpenMode.readOnly);
    expect(snapshot.select('PRAGMA user_version').single['user_version'],4);
    expect(
      snapshot.select('PRAGMA integrity_check').single.values.single,
      'ok',
    );
    expect(
      snapshot.select(
        'SELECT total_cents FROM balance_anchors WHERE anchor_date=?',
        ['2026-09-10'],
      ).single['total_cents'],
      456700,
    );
    snapshot.close();

    store.markSuccessfulStartup(DateTime.utc(2026,9,26,12));
    expect(
      await store.cleanupMigrationRollbackAfterSuccessfulStartup(),
      true,
    );
    expect(rollback.existsSync(),false);
    expect(store.anchors().single.totalCents,456700);
  });

  test('unhealthy migrated database keeps rollback snapshot', () async {
    final path=store.path;
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,11),totalCents:567800),
    );
    store.close();

    final raw=sqlite3.open(path);
    raw.execute('PRAGMA user_version = 8');
    raw.close();

    store=await LocalDatabase.openAtPath(path);
    final rollback=File(store.migrationRollbackPath);
    expect(rollback.existsSync(),true);

    store.markSuccessfulStartup(DateTime.utc(2026,9,26,13));
    _dropTriggersForSchemaFixture(store.db,'one_off_transactions');
    store.db.execute(
      "INSERT INTO one_off_transactions("
      "transaction_date,name,amount_cents,direction,account_id"
      ") VALUES('2026-09-26','Orphan',100,'in',999999)",
    );

    await expectLater(
      store.cleanupMigrationRollbackAfterSuccessfulStartup(),
      throwsA(isA<FormatException>()),
    );
    expect(rollback.existsSync(),true);
  });

  test('current-schema restore rejects a structurally incomplete backup before replacement', () async {
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,20),totalCents:111100),
    );

    final sourcePath=
        '${dir.path}${Platform.pathSeparator}malformed-current.sqlite';
    final source=await LocalDatabase.openAtPath(sourcePath);
    source.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,21),totalCents:999900),
    );
    source.close();

    final raw=sqlite3.open(sourcePath);
    _dropTriggersForSchemaFixture(raw,'one_off_transactions');
    raw.execute('ALTER TABLE one_off_transactions DROP COLUMN provider_status');
    expect(raw.select('PRAGMA user_version').single['user_version'],currentDatabaseSchemaVersion);
    raw.close();

    expect(
      ()=>store.restoreFromBackup(sourcePath),
      throwsA(isA<FormatException>()),
    );
    expect(
      store.anchors().map((a)=>a.totalCents),
      contains(111100),
    );
    expect(
      store.anchors().map((a)=>a.totalCents),
      isNot(contains(999900)),
    );
  });


  test('recurring delete and undo preserve row and sync identity', () {
    store.addRecurring(
      RecurringPayment(
        name:'Rent',
        amountCents:-10000,
        frequency:'monthly',
        dueDay:1,
        startDate:DateTime(2026,1,1),
      ),
    );
    final rule=store.recurringPayments().single;
    final id=rule.id!;
    final firstUid=store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single['uid'];

    final through=DateTime(2026,8,31);
    final occurrence=PaymentOccurrence(
      recurringPaymentId:id,
      date:DateTime(2026,8,1),
      name:'Rent',
      amountCents:-10000,
    );
    store.deleteRecurringWithFrozenHistory(
      rule,
      [occurrence],
      through,
    );

    expect(store.recurringPayments(),isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId,id);
    final tombstone=store.db.select(
      "SELECT uid,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single;
    expect(tombstone['uid'],firstUid);
    expect(tombstone['deleted'],1);

    store.restoreRecurring(
      rule.copyWith(frozenThrough:through),
    );
    final restored=store.recurringPayments().single;
    expect(restored.id,id);
    expect(restored.frozenThrough,through);
    final restoredMeta=store.db.select(
      "SELECT uid,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single;
    expect(restoredMeta['uid'],firstUid);
    expect(restoredMeta['deleted'],0);
  });

  test('recurring edit freezes history and updates rule atomically', () {
    store.addRecurring(
      RecurringPayment(
        name:'Old rent',
        amountCents:-10000,
        frequency:'monthly',
        dueDay:1,
        startDate:DateTime(2026,1,1),
      ),
    );
    final oldRule=store.recurringPayments().single;
    final through=DateTime(2026,8,31);
    final occurrence=PaymentOccurrence(
      recurringPaymentId:oldRule.id,
      date:DateTime(2026,8,1),
      name:'Old rent',
      amountCents:-10000,
    );

    store.updateRecurringWithFrozenHistory(
      oldRule,
      oldRule.copyWith(name:'New rent'),
      [occurrence],
      through,
    );

    final updated=store.recurringPayments().single;
    expect(updated.id,oldRule.id);
    expect(updated.name,'New rent');
    expect(updated.frozenThrough,through);
    expect(store.paymentOccurrences().single.name,'Old rent');
  });



  test('matched bank suppression survives recurring edit and deletion', () {
    store.addRecurring(RecurringPayment(
      name:'Rent',
      amountCents:-90000,
      direction:'out',
      category:'Housing',
      iconKey:'home',
      frequency:'monthly',
      dueDay:1,
      startDate:DateTime(2026,1,1),
    ));
    final saved=store.recurringPayments().single;
    final date=DateTime(2026,8,1);
    final through=DateTime(2026,8,31);
    final frozen=PaymentOccurrence(
      recurringPaymentId:saved.id,
      date:date,
      name:saved.name,
      amountCents:saved.amountCents,
      direction:saved.direction,
      category:saved.category,
      iconKey:saved.iconKey,
    );

    store.addOneOff(OneOffTransaction(
      date:date,
      name:'Booked rent',
      amountCents:-90000,
      direction:'out',
      category:'Housing',
      iconKey:'home',
      sourceType:'bank',
      matchState:'matched',
      matchedRecurringPaymentId:saved.id,
      matchedScheduledDate:date,
    ));

    store.updateRecurringWithFrozenHistory(
      saved,
      saved.copyWith(name:'New rent'),
      <PaymentOccurrence>[frozen],
      through,
    );

    List<MoneyEvent> events() => generateEvents(
      recurring:store.recurringPayments(),
      oneOffs:store.oneOffs(),
      debts:const <Debt>[],
      paymentOccurrences:store.paymentOccurrences(),
      holidays:<DateTime>{},
      start:date,
      end:date,
      debtAsOf:date,
    );

    final afterEdit=events();
    expect(afterEdit.where((event)=>event.kind=='one_off').length,1);
    expect(afterEdit.where((event)=>event.kind=='actual_recurring'),isEmpty);

    final updated=store.recurringPayments().single;
    store.deleteRecurringWithFrozenHistory(
      updated,
      const <PaymentOccurrence>[],
      through,
    );

    final afterDelete=events();
    expect(afterDelete.where((event)=>event.kind=='one_off').length,1);
    expect(afterDelete.where((event)=>event.kind=='actual_recurring'),isEmpty);
  });

  test('debt opening balance is immutable once financial history exists', () {
    final debtId=store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate:DateTime(2026,10,1),
    );
    store.insertRepayment(
      debtId,
      DateTime(2026,10,1),
      10000,
    );
    final before=store.debts().single;

    store.updateDebt(Debt(
      id:debtId,
      name:'Loan renamed',
      originalBalanceCents:55555,
      defaultPaymentCents:17500,
      paymentFrequency:before.paymentFrequency,
      paymentStartDate:before.paymentStartDate,
      repayments:before.repayments,
      paymentChanges:before.paymentChanges,
      balanceAnchors:before.balanceAnchors,
    ));

    final after=store.debts().single;
    expect(after.name,'Loan renamed');
    expect(after.defaultPaymentCents,17500);
    expect(after.originalBalanceCents,100000);
  });

  test('debt opening balance can change before any financial history exists', () {
    final debtId=store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate:DateTime(2026,10,1),
    );
    final before=store.debts().single;

    store.updateDebt(Debt(
      id:debtId,
      name:before.name,
      originalBalanceCents:120000,
      defaultPaymentCents:before.defaultPaymentCents,
      paymentFrequency:before.paymentFrequency,
      paymentStartDate:before.paymentStartDate,
    ));

    expect(store.debts().single.originalBalanceCents,120000);
  });

  test('debt delete undo restores exact identities and linked accounts', () {
    final debtId=store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate:DateTime(2026,10,1),
    );
    final accountId=store.insertBalanceAccount(FinanceAccount(
      name:'Loan account',
      accountType:'credit_card',
      accountKind:'liability',
      linkedDebtId:debtId,
    ));
    final repaymentId=store.insertRepayment(
      debtId,
      DateTime(2026,10,1),
      10000,
    );
    store.upsertDebtPaymentChange(
      debtId,
      DateTime(2026,11,1),
      17500,
    );
    store.upsertDebtBalanceAnchor(
      debtId,
      DateTime(2026,11,15),
      85000,
      note:'Statement',
    );

    final changeId=store.db.select(
      'SELECT id FROM debt_payment_changes WHERE debt_id=?',
      [debtId],
    ).single['id'] as int;
    final anchorId=store.db.select(
      'SELECT id FROM debt_balance_anchors WHERE debt_id=?',
      [debtId],
    ).single['id'] as int;

    String uid(String type,int id)=>store.db.select(
      'SELECT uid FROM sync_metadata WHERE entity_type=? AND local_key=?',
      [type,'$id'],
    ).single['uid'] as String;

    final debtUid=uid('debt',debtId);
    final repaymentUid=uid('debt_repayment',repaymentId);
    final changeUid=uid('debt_payment_change',changeId);
    final anchorUid=uid('debt_balance_anchor',anchorId);

    final undo=store.deleteDebtForUndo(debtId);

    expect(store.debts(),isEmpty);
    expect(
      store.balanceAccounts(activeOnly:false).single.linkedDebtId,
      isNull,
    );

    store.restoreDeletedDebt(undo);

    final restored=store.debts().single;
    expect(restored.id,debtId);
    expect(restored.repayments.single.id,repaymentId);
    expect(restored.paymentChanges.single.id,changeId);
    expect(restored.balanceAnchors.single.id,anchorId);
    expect(
      store.balanceAccounts(activeOnly:false)
          .firstWhere((a)=>a.id==accountId)
          .linkedDebtId,
      debtId,
    );

    expect(uid('debt',debtId),debtUid);
    expect(uid('debt_repayment',repaymentId),repaymentUid);
    expect(uid('debt_payment_change',changeId),changeUid);
    expect(uid('debt_balance_anchor',anchorId),anchorUid);

    for(final item in <(String,int)>[
      ('debt',debtId),
      ('debt_repayment',repaymentId),
      ('debt_payment_change',changeId),
      ('debt_balance_anchor',anchorId),
    ]){
      expect(
        store.db.select(
          'SELECT deleted FROM sync_metadata '
          'WHERE entity_type=? AND local_key=?',
          [item.$1,'${item.$2}'],
        ).single['deleted'],
        0,
      );
    }
  });


  test('same-date balance anchor update preserves row and sync identity', () {
    final date=DateTime(2026,9,30);
    store.addAnchor(BalanceAnchor(date:date,totalCents:100000));

    final first=store.db.select(
      '''SELECT a.id,m.uid,m.revision
         FROM balance_anchors a
         JOIN sync_metadata m
           ON m.entity_type='balance_anchor'
          AND m.local_key=CAST(a.id AS TEXT)
         WHERE a.anchor_date=?''',
      ['2026-09-30'],
    ).single;

    store.addAnchor(BalanceAnchor(date:date,totalCents:125000));

    final second=store.db.select(
      '''SELECT a.id,a.total_cents,m.uid,m.revision
         FROM balance_anchors a
         JOIN sync_metadata m
           ON m.entity_type='balance_anchor'
          AND m.local_key=CAST(a.id AS TEXT)
         WHERE a.anchor_date=?''',
      ['2026-09-30'],
    ).single;

    expect(second['id'],first['id']);
    expect(second['uid'],first['uid']);
    expect(second['revision'] as int,greaterThan(first['revision'] as int));
    expect(second['total_cents'],125000);
  });


  test('balance anchor upsert preserves row and sync identity', () {
    final date=DateTime(2026,9,26);
    store.addAnchor(BalanceAnchor(
      date:date,
      totalCents:100000,
      note:'First',
    ));
    final first=store.db.select(
      'SELECT id FROM balance_anchors WHERE anchor_date=?',
      ['2026-09-26'],
    ).single;
    final id=first['id'] as int;
    final uid=store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='balance_anchor' AND local_key=?",
      ['$id'],
    ).single['uid'];

    store.addAnchor(BalanceAnchor(
      date:date,
      totalCents:125000,
      note:'Updated',
    ));

    final second=store.db.select(
      'SELECT id,total_cents,note FROM balance_anchors WHERE anchor_date=?',
      ['2026-09-26'],
    ).single;
    expect(second['id'],id);
    expect(second['total_cents'],125000);
    expect(second['note'],'Updated');
    expect(
      store.db.select(
        "SELECT uid,deleted FROM sync_metadata "
        "WHERE entity_type='balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'],
      uid,
    );
  });

  test('linked debt balance-check upsert preserves row and sync identity', () {
    final debtId=store.insertDebt(
      'Card',
      50000,
      5000,
      paymentStartDate:DateTime(2026,10,1),
    );
    final accountId=store.insertBalanceAccount(FinanceAccount(
      name:'Card',
      accountType:'credit_card',
      accountKind:'liability',
      linkedDebtId:debtId,
    ));
    final date=DateTime(2026,9,26);

    store.saveBalanceCheck(date,[
      BalanceAccountEntry(
        accountId:accountId,
        date:date,
        accountType:'credit_card',
        accountName:'Card',
        accountKind:'liability',
        amountCents:-40000,
      ),
    ]);
    final first=store.db.select(
      'SELECT id FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId,'2026-09-26'],
    ).single;
    final id=first['id'] as int;
    final uid=store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='debt_balance_anchor' AND local_key=?",
      ['$id'],
    ).single['uid'];

    store.saveBalanceCheck(date,[
      BalanceAccountEntry(
        accountId:accountId,
        date:date,
        accountType:'credit_card',
        accountName:'Card',
        accountKind:'liability',
        amountCents:-35000,
      ),
    ]);

    final second=store.db.select(
      'SELECT id,balance_cents FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId,'2026-09-26'],
    ).single;
    expect(second['id'],id);
    expect(second['balance_cents'],35000);
    expect(
      store.db.select(
        "SELECT uid FROM sync_metadata "
        "WHERE entity_type='debt_balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'],
      uid,
    );
  });


  test('pre-database recovery stages, verifies, and preserves failed live database', () async {
    store.close();

    final livePath='${dir.path}${Platform.pathSeparator}failed-live.sqlite';
    final liveKey=List.filled(64,'7').join();
    var live=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:liveKey,
    );
    live.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,1),totalCents:111100),
    );
    live.close();

    final sourcePath=
        '${dir.path}${Platform.pathSeparator}recovery-source.sqlite';
    final sourceKey=List.filled(64,'8').join();
    final source=await LocalDatabase.openAtPath(
      sourcePath,
      encryptionHexKey:sourceKey,
    );
    source.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,2),totalCents:222200),
    );
    final recovery=
        '${dir.path}${Platform.pathSeparator}recovery-portable.sqlite';
    await source.exportPortableCopy(
      recovery,
      'correct horse battery staple',
    );
    source.close();

    final staged=await LocalDatabase.stagePortableRecovery(
      livePath:livePath,
      backupPath:recovery,
      passphrase:'correct horse battery staple',
      encryptionHexKey:liveKey,
    );

    live=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:liveKey,
    );
    expect(live.anchors().single.totalCents,111100);
    live.close();

    final preserved=await LocalDatabase.commitStagedRecovery(
      staged,
      now:DateTime.utc(2026,9,26,12),
    );
    expect(preserved,isNotNull);
    expect(File(preserved!).existsSync(),true);

    final restored=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:liveKey,
    );
    expect(restored.anchors().single.totalCents,222200);
    restored.close();

    final old=await LocalDatabase.openAtPath(
      preserved,
      encryptionHexKey:liveKey,
    );
    expect(old.anchors().single.totalCents,111100);
    old.close();

    store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}test.sqlite',
    );
  });

  test('failed pre-database recovery staging leaves live database untouched', () async {
    store.close();

    final livePath='${dir.path}${Platform.pathSeparator}failed-live-2.sqlite';
    final liveKey=List.filled(64,'9').join();
    var live=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:liveKey,
    );
    live.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,1),totalCents:333300),
    );
    live.close();

    final sourcePath=
        '${dir.path}${Platform.pathSeparator}recovery-source-2.sqlite';
    final sourceKey=List.filled(64,'a').join();
    final source=await LocalDatabase.openAtPath(
      sourcePath,
      encryptionHexKey:sourceKey,
    );
    source.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,2),totalCents:444400),
    );
    final recovery=
        '${dir.path}${Platform.pathSeparator}recovery-portable-2.sqlite';
    await source.exportPortableCopy(
      recovery,
      'correct horse battery staple',
    );
    source.close();

    await expectLater(
      LocalDatabase.stagePortableRecovery(
        livePath:livePath,
        backupPath:recovery,
        passphrase:'wrong passphrase',
        encryptionHexKey:liveKey,
      ),
      throwsA(isA<FormatException>()),
    );

    live=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:liveKey,
    );
    expect(live.anchors().single.totalCents,333300);
    live.close();

    store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}test.sqlite',
    );
  });


  test('schema 10 layout index migrates to a stable preset id', () async {
    final path='${dir.path}${Platform.pathSeparator}schema-10-layout.sqlite';
    var legacy=await LocalDatabase.openAtPath(path);
    legacy.setLayoutStyle(14);
    legacy.close();

    final raw=sqlite3.open(path);
    raw.execute('ALTER TABLE settings DROP COLUMN layout_preset_id');
    raw.execute('UPDATE settings SET layout_style=14 WHERE id=1');
    raw.execute('PRAGMA user_version = 10');
    raw.close();

    legacy=await LocalDatabase.openAtPath(path);
    expect(legacy.schemaVersion,currentDatabaseSchemaVersion);
    expect(legacy.layoutPresetId,'lavender_mist');
    expect(legacy.layoutStyle,14);
    legacy.close();
  });

  test('schema 10 sync state supports peers conflicts receipts and remote suppression', () {
    final tables=store.db
        .select("SELECT name FROM sqlite_master WHERE type='table'")
        .map((row)=>row['name'].toString())
        .toSet();
    expect(tables,containsAll(<String>[
      'sync_apply_context',
      'sync_received_changes',
      'sync_conflicts',
      'sync_peers',
    ]));

    store.addRecurring(RecurringPayment(
      name:'Salary',
      amountCents:100000,
      direction:'in',
      frequency:'monthly',
      dueDay:1,
    ));
    final rule=store.recurringPayments().single;
    final before=(store.db.select(
      'SELECT COUNT(*) AS n FROM sync_change_journal',
    ).single['n'] as int?)??0;

    store.db.execute(
      'INSERT INTO sync_apply_context(id,origin_actor_id,group_uid) '
      'VALUES(1,?,?)',
      ['aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa','remote-group'],
    );
    store.db.execute(
      'UPDATE recurring_payments SET name=? WHERE id=?',
      ['Remote salary',rule.id],
    );
    store.db.execute('DELETE FROM sync_apply_context WHERE id=1');

    final after=(store.db.select(
      'SELECT COUNT(*) AS n FROM sync_change_journal',
    ).single['n'] as int?)??0;
    expect(after,before);
  });

  test('recurring freeze and debt deletion each use one sync change group', () {
    store.addRecurring(RecurringPayment(
      name:'Rent',
      amountCents:-10000,
      direction:'out',
      frequency:'monthly',
      dueDay:1,
    ));
    final recurring=store.recurringPayments().single;
    var before=(store.db.select(
      'SELECT COALESCE(MAX(id),0) AS id FROM sync_change_journal',
    ).single['id'] as int?)??0;
    store.freezeRecurringHistory(
      recurring,
      <PaymentOccurrence>[
        PaymentOccurrence(
          recurringPaymentId:recurring.id,
          date:DateTime(2026,9,1),
          name:'Rent',
          amountCents:-10000,
          direction:'out',
        ),
      ],
      DateTime(2026,9,1),
    );
    var rows=store.db.select(
      'SELECT group_uid FROM sync_change_journal WHERE id>? ORDER BY id',
      [before],
    );
    expect(rows,hasLength(2));
    expect(rows.map((row)=>row['group_uid']).toSet(),hasLength(1));

    final debtId=store.insertDebt(
      'Loan',50000,5000,paymentStartDate:DateTime(2026,10,1),
    );
    store.insertRepayment(debtId,DateTime(2026,10,1),5000);
    store.upsertDebtPaymentChange(debtId,DateTime(2026,11,1),6000);
    before=(store.db.select(
      'SELECT COALESCE(MAX(id),0) AS id FROM sync_change_journal',
    ).single['id'] as int?)??0;
    store.deleteDebtForUndo(debtId);
    rows=store.db.select(
      'SELECT group_uid FROM sync_change_journal WHERE id>? ORDER BY id',
      [before],
    );
    expect(rows.length,greaterThanOrEqualTo(3));
    expect(rows.map((row)=>row['group_uid']).toSet(),hasLength(1));
  });


  test('sync journal records device-aware causal versions', () async {
    final actor='11111111111111111111111111111111';
    final path=
        '${dir.path}${Platform.pathSeparator}sync-causal.sqlite';
    final causal=await LocalDatabase.openAtPath(
      path,
      syncActorId:actor,
    );
    addTearDown(causal.close);

    causal.addRecurring(RecurringPayment(
      name:'Salary',
      amountCents:250000,
      frequency:'monthly',
      dueDay:28,
    ));
    final rule=causal.recurringPayments().single;
    causal.updateRecurring(rule.copyWith(name:'Salary updated'));

    final meta=causal.db.select(
      "SELECT uid,revision,last_actor_id,last_actor_sequence "
      "FROM sync_metadata WHERE entity_type='recurring_payment' AND local_key=?",
      ['${rule.id}'],
    ).single;
    expect(meta['last_actor_id'],actor);
    expect(meta['last_actor_sequence'],2);
    expect(meta['revision'],2);

    final journal=causal.db.select(
      "SELECT operation,origin_actor_id,actor_sequence,base_revision,"
      "entity_revision,entity_uid FROM sync_change_journal "
      "WHERE entity_type='recurring_payment' ORDER BY actor_sequence",
    );
    expect(journal.length,2);
    expect(journal.map((row)=>row['operation']).toList(),['insert','update']);
    expect(journal.map((row)=>row['actor_sequence']).toList(),[1,2]);
    expect(journal.map((row)=>row['base_revision']).toList(),[0,1]);
    expect(journal.map((row)=>row['entity_revision']).toList(),[1,2]);
    expect(journal.every((row)=>row['origin_actor_id']==actor),true);
    expect(journal.every((row)=>row['entity_uid']==meta['uid']),true);

    final version=causal.db.select(
      'SELECT actor_sequence FROM sync_entity_versions '
      'WHERE entity_uid=? AND actor_id=?',
      [meta['uid'],actor],
    ).single;
    expect(version['actor_sequence'],2);
  });

  test('sync journal actor sequence is monotonic across entities', () async {
    final actor='22222222222222222222222222222222';
    final path=
        '${dir.path}${Platform.pathSeparator}sync-sequence.sqlite';
    final causal=await LocalDatabase.openAtPath(
      path,
      syncActorId:actor,
    );
    addTearDown(causal.close);

    causal.addRecurring(RecurringPayment(
      name:'Salary',
      amountCents:250000,
      frequency:'monthly',
      dueDay:28,
    ));
    causal.insertHoliday(DateTime(2026,12,25),'Christmas');

    final seq=causal.db.select(
      'SELECT actor_sequence FROM sync_change_journal '
      'WHERE origin_actor_id=? ORDER BY actor_sequence',
      [actor],
    ).map((row)=>row['actor_sequence']).toList();
    expect(seq,[1,2]);
  });


  test('sync journal stores exact row payload and prior version vector', () async {
    final actor='33333333333333333333333333333333';
    final path='${dir.path}${Platform.pathSeparator}sync-payload.sqlite';
    final causal=await LocalDatabase.openAtPath(
      path,
      syncActorId:actor,
    );
    addTearDown(causal.close);

    causal.addRecurring(RecurringPayment(
      name:'Salary',
      amountCents:250000,
      direction:'in',
      frequency:'monthly',
      dueDay:28,
    ));
    final rule=causal.recurringPayments().single;
    causal.updateRecurring(rule.copyWith(
      name:'Updated salary',
      amountCents:260000,
    ));

    final rows=causal.db.select(
      'SELECT operation,payload_json,base_vector_json '
      'FROM sync_change_journal '
      'WHERE entity_type=? ORDER BY actor_sequence',
      ['recurring_payment'],
    );
    expect(rows.length,2);

    final inserted=jsonDecode(rows[0]['payload_json'] as String)
        as Map<String,dynamic>;
    expect(inserted['name'],'Salary');
    expect(inserted['amount_cents'],250000);
    expect(
      jsonDecode(rows[0]['base_vector_json'] as String),
      isEmpty,
    );

    final updated=jsonDecode(rows[1]['payload_json'] as String)
        as Map<String,dynamic>;
    expect(updated['name'],'Updated salary');
    expect(updated['amount_cents'],260000);
    expect(
      jsonDecode(rows[1]['base_vector_json'] as String),
      containsPair(actor,1),
    );
  });

  test('multi-row balance check uses one sync change group', () async {
    final actor='44444444444444444444444444444444';
    final path='${dir.path}${Platform.pathSeparator}sync-group.sqlite';
    final causal=await LocalDatabase.openAtPath(
      path,
      syncActorId:actor,
    );
    addTearDown(causal.close);

    final debtId=causal.insertDebt(
      'Card',
      50000,
      5000,
      paymentStartDate:DateTime(2026,10,1),
    );
    final cashId=causal.insertBalanceAccount(const FinanceAccount(
      name:'Current',
      accountType:'current',
      accountKind:'cash',
    ));
    final cardId=causal.insertBalanceAccount(FinanceAccount(
      name:'Card',
      accountType:'credit_card',
      accountKind:'liability',
      linkedDebtId:debtId,
    ));
    final before=(causal.db.select(
      'SELECT COALESCE(MAX(id),0) AS id FROM sync_change_journal',
    ).single['id'] as int?)??0;

    final date=DateTime(2026,9,26);
    causal.saveBalanceCheck(date,[
      BalanceAccountEntry(
        accountId:cashId,
        date:date,
        accountType:'current',
        accountName:'Current',
        accountKind:'cash',
        amountCents:100000,
      ),
      BalanceAccountEntry(
        accountId:cardId,
        date:date,
        accountType:'credit_card',
        accountName:'Card',
        accountKind:'liability',
        amountCents:-20000,
      ),
    ]);

    final rows=causal.db.select(
      'SELECT group_uid,entity_type FROM sync_change_journal '
      'WHERE id>? ORDER BY id',
      [before],
    );
    expect(rows.length,greaterThanOrEqualTo(4));
    expect(rows.map((row)=>row['group_uid']).toSet().length,1);
    expect(
      rows.map((row)=>row['entity_type']).toSet(),
      containsAll(<String>{
        'balance_anchor',
        'balance_entry',
        'debt_balance_anchor',
      }),
    );
  });


  test('new Recovery Backup passphrase policy rejects short secrets', () async {
    final path=
        '${dir.path}${Platform.pathSeparator}short-passphrase.sqlite';
    await expectLater(
      store.exportPortableCopy(path,'12345678901234'),
      throwsA(isA<FormatException>()),
    );
  });

  test('Recovery Backup records pinned crypto profile v1', () async {
    const passphrase='correct horse battery staple';
    final path=
        '${dir.path}${Platform.pathSeparator}profile-v1.sqlite';
    await store.exportPortableCopy(path,passphrase);

    final backup=sqlite3.open(path,mode:OpenMode.readOnly);
    try{
      RecoveryBackupCrypto.applyProfileAndKey(backup,passphrase);
      final row=backup.select(
        'SELECT backup_type,crypto_profile_version,cipher,kdf_iter '
        'FROM money_calendar_backup_manifest WHERE id=1',
      ).single;
      expect(row['backup_type'],'recovery');
      expect(
        row['crypto_profile_version'],
        RecoveryBackupCrypto.profileVersion,
      );
      expect(row['cipher'],RecoveryBackupCrypto.cipher);
      expect(row['kdf_iter'],RecoveryBackupCrypto.kdfIterations);
    }finally{
      backup.close();
    }
  });

  test('Recovery Backup manifest records provenance checksum and verification', () async {
    const passphrase='correct horse battery staple';
    final path=
        '${dir.path}${Platform.pathSeparator}manifest-metadata.sqlite';
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,26),totalCents:654321),
    );
    await store.exportPortableCopy(path,passphrase);

    expect(
      ()=>store.verifyCreatedBackup(
        path,
        passphrase:passphrase,
        allowCreatedState:true,
      ),
      returnsNormally,
    );
    store.markCreatedBackupVerified(path,passphrase:passphrase);
    expect(
      ()=>store.verifyCreatedBackup(path,passphrase:passphrase),
      returnsNormally,
    );

    final backup=sqlite3.open(path,mode:OpenMode.readOnly);
    try{
      RecoveryBackupCrypto.applyProfileAndKey(backup,passphrase);
      final row=backup.select(
        'SELECT manifest_version,backup_uid,backup_type,created_at,'
        'app_version,app_build,database_schema,checksum_algorithm,'
        'payload_checksum_sha256,verification_state,verified_at '
        'FROM money_calendar_backup_manifest WHERE id=1',
      ).single;
      expect(row['manifest_version'],1);
      expect(row['backup_type'],'recovery');
      expect(row['app_version'],appDisplayVersion);
      expect(row['app_build'],androidBuildCode);
      expect(row['database_schema'],currentDatabaseSchemaVersion);
      expect(row['backup_uid'].toString(),matches(RegExp(r'^[0-9a-f]{32}')));
      expect(
        row['checksum_algorithm'],
        'logical-payload-sha256-chain-v1',
      );
      expect(
        row['payload_checksum_sha256'].toString(),
        matches(RegExp(r'^[0-9a-f]{64}')),
      );
      expect(DateTime.tryParse(row['created_at'].toString()),isNotNull);
      expect(row['verification_state'],'verified');
      expect(DateTime.tryParse(row['verified_at'].toString()),isNotNull);
    }finally{
      backup.close();
    }
  });

  test('Safety Backup manifest uses installation-key crypto profile', () async {
    final livePath=
        '${dir.path}${Platform.pathSeparator}safety-live.sqlite';
    final backupPath=
        '${dir.path}${Platform.pathSeparator}safety-manifest.sqlite';
    final key=List<String>.filled(64,'7').join();
    final encrypted=await LocalDatabase.openAtPath(
      livePath,
      encryptionHexKey:key,
    );
    try{
      encrypted.addAnchor(
        BalanceAnchor(date:DateTime(2026,9,26),totalCents:111222),
      );
      await encrypted.exportEncryptedCopy(backupPath);
      expect(
        ()=>encrypted.verifyCreatedBackup(
          backupPath,
          allowCreatedState:true,
        ),
        returnsNormally,
      );
      encrypted.markCreatedBackupVerified(backupPath);
      expect(
        ()=>encrypted.verifyCreatedBackup(backupPath),
        returnsNormally,
      );
    }finally{
      encrypted.close();
    }

    final backup=sqlite3.open(backupPath,mode:OpenMode.readOnly);
    try{
      backup.execute("PRAGMA hexkey='$key'");
      final row=backup.select(
        'SELECT backup_type,crypto_profile_version,cipher,kdf_iter,'
        'verification_state FROM money_calendar_backup_manifest WHERE id=1',
      ).single;
      expect(row['backup_type'],'safety');
      expect(row['crypto_profile_version'],1);
      expect(row['cipher'],'sqlite3mc-hexkey');
      expect(row['kdf_iter'],0);
      expect(row['verification_state'],'verified');
    }finally{
      backup.close();
    }
  });
  test('unversioned eight-character Recovery Backup still restores', () async {
    const legacyPassphrase='12345678';
    final originalDate=DateTime(2026,9,1);
    store.addAnchor(
      BalanceAnchor(date:originalDate,totalCents:123400),
    );

    final path=
        '${dir.path}${Platform.pathSeparator}legacy-portable.sqlite';
    final legacy=sqlite3.open(path);
    try{
      RecoveryBackupCrypto.applyUnversionedCompatibilityKey(
        legacy,
        legacyPassphrase,
      );
      await store.db.backup(legacy).drain();
    }finally{
      legacy.close();
    }

    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,2),totalCents:999900),
    );
    store.restoreFromBackup(path,passphrase:legacyPassphrase);

    expect(store.anchors(),hasLength(1));
    expect(store.anchors().single.date,originalDate);
    expect(store.anchors().single.totalCents,123400);
  });


  test('financial writes reject contradictory amount signs and directions', () {
    expect(
      ()=>store.addRecurring(RecurringPayment(
        name:'Broken income',
        amountCents:-100,
        direction:'in',
        frequency:'monthly',
        dueDay:1,
      )),
      throwsArgumentError,
    );
    expect(
      ()=>store.addOneOff(OneOffTransaction(
        date:DateTime(2026,9,26),
        name:'Broken outgoing',
        amountCents:100,
        direction:'out',
      )),
      throwsArgumentError,
    );
    expect(
      ()=>store.upsertBankPendingTransaction(BankPendingTransaction(
        accountId:1,
        externalReference:'broken-pending',
        date:DateTime(2026,9,26),
        name:'Broken pending',
        amountCents:-100,
        direction:'in',
        observedAt:DateTime.utc(2026,9,26),
      )),
      throwsArgumentError,
    );

    final debtId=store.insertDebt(
      'Loan',
      10000,
      1000,
      paymentStartDate:DateTime(2026,10,1),
    );
    expect(
      ()=>store.insertRepayment(debtId,DateTime(2026,10,1),0),
      throwsArgumentError,
    );
    expect(
      ()=>store.insertRepayment(debtId,DateTime(2026,10,1),-100),
      throwsArgumentError,
    );
  });

  test('atomic recurring edit and restore enforce amount direction invariants', () {
    store.addRecurring(RecurringPayment(
      name:'Rent',
      amountCents:-10000,
      direction:'out',
      frequency:'monthly',
      dueDay:1,
      startDate:DateTime(2026,1,1),
    ));
    final saved=store.recurringPayments().single;

    expect(
      ()=>store.updateRecurringWithFrozenHistory(
        saved,
        saved.copyWith(amountCents:10000,direction:'out'),
        const <PaymentOccurrence>[],
        DateTime(2026,8,31),
      ),
      throwsArgumentError,
    );

    final occurrenceIds=store.deleteRecurringWithFrozenHistory(
      saved,
      const <PaymentOccurrence>[],
      DateTime(2026,8,31),
    );
    expect(
      ()=>store.restoreDeletedRecurring(
        saved.copyWith(amountCents:-10000,direction:'in'),
        occurrenceIds:occurrenceIds,
      ),
      throwsArgumentError,
    );
  });

  test('restore rejects contradictory financial signs before replacement', () async {
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,25),totalCents:424242),
    );

    final sourcePath=
        '${dir.path}${Platform.pathSeparator}invalid-sign-backup.sqlite';
    final source=await LocalDatabase.openAtPath(sourcePath);
    source.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,26),
      name:'Valid first',
      amountCents:-500,
      direction:'out',
    ));
    source.close();

    final raw=sqlite3.open(sourcePath);
    raw.execute(
      "UPDATE one_off_transactions SET amount_cents=500,direction='out'",
    );
    raw.close();

    expect(
      ()=>store.restoreFromBackup(sourcePath),
      throwsA(
        isA<FormatException>().having(
          (error)=>error.toString(),
          'message',
          contains('invalid financial amount semantics'),
        ),
      ),
    );
    expect(store.anchors().single.totalCents,424242);
  });

  test('integrity check reports amount direction corruption', () {
    store.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,26),
      name:'Valid first',
      amountCents:-500,
      direction:'out',
    ));
    store.db.execute(
      "UPDATE one_off_transactions SET amount_cents=500,direction='out'",
    );

    expect(store.verifyIntegrity(),contains('Amount/direction issues: 1'));
  });

  test('critical account and debt references reject orphan writes', () {
    expect(
      ()=>store.db.execute(
        "INSERT INTO balance_accounts("
        "name,account_type,account_kind,linked_debt_id"
        ") VALUES('Broken','current','cash',999999)",
      ),
      throwsA(isA<SqliteException>()),
    );

    final accountId=store.insertBalanceAccount(const FinanceAccount(
      name:'Current',
      accountType:'current',
      accountKind:'cash',
    ));

    expect(
      ()=>store.db.execute(
        "INSERT INTO one_off_transactions("
        "transaction_date,name,amount_cents,direction,account_id"
        ") VALUES('2026-09-26','Broken',100,'in',999999)",
      ),
      throwsA(isA<SqliteException>()),
    );
    expect(
      ()=>store.db.execute(
        "INSERT INTO balance_account_entries("
        "account_id,anchor_date,account_type,account_name,account_kind,"
        "amount_cents"
        ") VALUES(999999,'2026-09-26','current','Broken','cash',100)",
      ),
      throwsA(isA<SqliteException>()),
    );

    store.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,26),
      name:'Valid',
      amountCents:100,
      direction:'in',
      accountId:accountId,
    ));
    expect(
      ()=>store.db.execute(
        'DELETE FROM balance_accounts WHERE id=?',
        [accountId],
      ),
      throwsA(isA<SqliteException>()),
    );

    final debtId=store.insertDebt(
      'Card',
      50000,
      5000,
      paymentStartDate:DateTime(2026,10,1),
    );
    store.insertBalanceAccount(FinanceAccount(
      name:'Card',
      accountType:'credit_card',
      accountKind:'liability',
      linkedDebtId:debtId,
    ));
    expect(
      ()=>store.db.execute('DELETE FROM debts WHERE id=?',[debtId]),
      throwsA(isA<SqliteException>()),
    );
  });

  test('integrity check reports semantic reference corruption', () {
    _dropTriggersForSchemaFixture(store.db,'one_off_transactions');
    store.db.execute(
      "INSERT INTO one_off_transactions("
      "transaction_date,name,amount_cents,direction,account_id"
      ") VALUES('2026-09-26','Orphan',100,'in',999999)",
    );

    expect(store.verifyIntegrity(),contains('Reference issues: 1'));
  });

  test('malformed pre-migration schema is rejected before migration', () async {
    final path=store.path;
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,26),totalCents:135700),
    );
    store.close();

    final raw=sqlite3.open(path);
    _dropTriggersForSchemaFixture(raw,'one_off_transactions');
    raw.execute(
      'ALTER TABLE one_off_transactions DROP COLUMN provider_status',
    );
    raw.execute('PRAGMA user_version = 8');
    raw.close();

    await expectLater(
      LocalDatabase.openAtPath(path),
      throwsA(
        isA<FormatException>().having(
          (error)=>error.toString(),
          'message',
          contains('Pre-migration database validation failed'),
        ),
      ),
    );

    final unchanged=sqlite3.open(path);
    try{
      expect(unchanged.select('PRAGMA user_version').single.values.single,8);
      final columns=unchanged
          .select('PRAGMA table_info(one_off_transactions)')
          .map((row)=>row['name'].toString())
          .toSet();
      expect(columns, isNot(contains('provider_status')));
      expect(
        unchanged.select(
          'SELECT total_cents FROM balance_anchors '
          'WHERE anchor_date=?',
          ['2026-09-26'],
        ).single['total_cents'],
        135700,
      );
    }finally{
      unchanged.close();
    }

    store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}replacement.sqlite',
    );
  });

  test('schemas 5 through 7 migrate to current without losing finance data', () async {
    for(final version in const <int>[5,6,7]){
      final path=
          '${dir.path}${Platform.pathSeparator}schema-$version.sqlite';
      final fixture=await LocalDatabase.openAtPath(path);
      fixture.addAnchor(
        BalanceAnchor(
          date:DateTime(2026,9,version),
          totalCents:100000+version,
        ),
      );
      fixture.close();

      final raw=sqlite3.open(path);
      _downgradeCurrentFixture(raw,version);
      raw.close();

      final migrated=await LocalDatabase.openAtPath(path);
      try{
        expect(
          migrated.schemaVersion,
          currentDatabaseSchemaVersion,
          reason:'schema $version did not reach current',
        );
        expect(
          migrated.anchors().single.totalCents,
          100000+version,
          reason:'schema $version lost financial data',
        );
        expect(migrated.verifyIntegrity(),'ok');
      }finally{
        migrated.close();
      }
    }
  });

  test('mid-chain migration failure restores exact schema 7 snapshot', () async {
    final path=
        '${dir.path}${Platform.pathSeparator}mid-migration-failure.sqlite';
    final fixture=await LocalDatabase.openAtPath(path);
    fixture.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,17),totalCents:717171),
    );
    fixture.close();

    final raw=sqlite3.open(path);
    _dropPostVersion8Artifacts(raw);
    _dropTriggersWithPrefix(raw,'ref_');
    _dropTriggersWithPrefix(raw,'sync_');
    raw.execute(
      "INSERT INTO one_off_transactions("
      "transaction_date,name,amount_cents,direction,account_id"
      ") VALUES('2026-09-17','Orphan fixture',100,'in',999999)",
    );
    raw.execute('DROP TABLE IF EXISTS sync_write_context');
    raw.execute(
      'ALTER TABLE sync_change_journal DROP COLUMN base_vector_json',
    );
    raw.execute('PRAGMA user_version = 7');
    raw.close();

    await expectLater(
      LocalDatabase.openAtPath(path),
      throwsA(isA<FormatException>()),
    );

    final restored=sqlite3.open(path);
    try{
      expect(restored.select('PRAGMA user_version').single.values.single,7);
      expect(
        restored.select(
          'SELECT total_cents FROM balance_anchors '
          'WHERE anchor_date=?',
          ['2026-09-17'],
        ).single['total_cents'],
        717171,
      );
      expect(
        restored.select(
          "SELECT COUNT(*) AS n FROM one_off_transactions "
          "WHERE account_id=999999",
        ).single['n'],
        1,
      );
      final journalColumns=restored
          .select('PRAGMA table_info(sync_change_journal)')
          .map((row)=>row['name'].toString())
          .toSet();
      expect(journalColumns,isNot(contains('base_vector_json')));
      expect(
        restored.select(
          "SELECT COUNT(*) AS n FROM sqlite_master "
          "WHERE type='table' AND name='sync_write_context'",
        ).single['n'],
        0,
      );
    }finally{
      restored.close();
    }
  });

  test('corrupt database source is rejected without rewriting file', () async {
    final path=
        '${dir.path}${Platform.pathSeparator}corrupt-source.sqlite';
    final fixture=await LocalDatabase.openAtPath(path);
    fixture.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,18),totalCents:818181),
    );
    fixture.close();

    final file=File(path);
    final bytes=file.readAsBytesSync();
    final truncated=bytes.take(128).toList(growable:false);
    file.writeAsBytesSync(truncated,flush:true);

    await expectLater(
      LocalDatabase.openAtPath(path),
      throwsA(anything),
    );
    expect(file.readAsBytesSync(),truncated);
  });

  test('atomic financial replacement rolls back write failure', () {
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,19),totalCents:919191),
    );

    expect(
      ()=>store.replaceFinancialDataAtomically<void>((){
        store.addAnchor(
          BalanceAnchor(date:DateTime(2026,9,20),totalCents:202020),
        );
        store.db.execute(
          'INSERT INTO settings(id) VALUES(1)',
        );
      }),
      throwsA(isA<SqliteException>()),
    );

    expect(store.anchors(),hasLength(1));
    expect(store.anchors().single.totalCents,919191);
  });

  test('late restore validation failure rolls live data back atomically', () async {
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,21),totalCents:111111),
    );

    final sourcePath=
        '${dir.path}${Platform.pathSeparator}late-restore-failure.sqlite';
    final source=await LocalDatabase.openAtPath(sourcePath);
    source.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,22),totalCents:999999),
    );
    source.close();

    final raw=sqlite3.open(sourcePath);
    _dropTriggersForSchemaFixture(raw,'one_off_transactions');
    raw.execute(
      "INSERT INTO one_off_transactions("
      "transaction_date,name,amount_cents,direction,account_id"
      ") VALUES('2026-09-22','Orphan restore',100,'in',999999)",
    );
    raw.execute('PRAGMA user_version = 8');
    raw.close();

    expect(
      ()=>store.restoreFromBackup(sourcePath),
      throwsA(isA<FormatException>()),
    );

    expect(store.anchors(),hasLength(1));
    expect(store.anchors().single.totalCents,111111);
    expect(
      store.db.select(
        "SELECT COUNT(*) AS n FROM one_off_transactions "
        "WHERE name='Orphan restore'",
      ).single['n'],
      0,
    );
  });

  test('schema 9 migrates sync apply state without losing finance data', () async {
    final path=
        '${dir.path}${Platform.pathSeparator}schema-9-to-current.sqlite';
    final fixture=await LocalDatabase.openAtPath(path);
    fixture.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,27),totalCents:909090),
    );
    fixture.close();

    final raw=sqlite3.open(path);
    _downgradeCurrentFixture(raw,9);
    raw.close();

    final migrated=await LocalDatabase.openAtPath(path);
    try{
      expect(migrated.schemaVersion,currentDatabaseSchemaVersion);
      expect(migrated.anchors().single.totalCents,909090);
      final tables=migrated.db
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((row)=>row['name'].toString())
          .toSet();
      expect(tables,containsAll(<String>[
        'sync_apply_context',
        'sync_received_changes',
        'sync_conflicts',
        'sync_peers',
        'sync_peer_acknowledgements',
      ]));
      expect(migrated.verifyIntegrity(),'ok');
    }finally{
      migrated.close();
    }
  });


  test('schema 8 migrates reference guards and supporting indexes', () async {
    final path=store.path;
    store.close();

    final raw=sqlite3.open(path);
    for(final table in const <String>[
      'balance_accounts',
      'one_off_transactions',
      'balance_anchors',
      'balance_account_entries',
      'balance_reconciliations',
      'bank_pending_transactions',
      'debts',
    ]){
      _dropTriggersForSchemaFixture(raw,table);
    }
    raw.execute('DROP INDEX IF EXISTS idx_one_off_account_date');
    raw.execute('DROP INDEX IF EXISTS idx_anchor_source_account_date');
    raw.execute(
      'DROP INDEX IF EXISTS idx_balance_reconciliation_account_date',
    );
    raw.execute('DROP INDEX IF EXISTS idx_balance_accounts_linked_debt_all');
    raw.execute('PRAGMA user_version = 8');
    raw.close();

    store=await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion,currentDatabaseSchemaVersion);

    final triggerNames=store.db.select(
      "SELECT name FROM sqlite_master WHERE type='trigger' "
      "AND name LIKE 'ref_%'",
    ).map((row)=>row['name'].toString()).toSet();
    expect(triggerNames,contains('ref_balance_accounts_linked_debt_id_insert'));
    expect(triggerNames,contains('ref_balance_accounts_delete'));
    expect(triggerNames,contains('ref_debts_delete'));

    final indexNames=store.db.select(
      "SELECT name FROM sqlite_master WHERE type='index'",
    ).map((row)=>row['name'].toString()).toSet();
    expect(indexNames,contains('idx_one_off_account_date'));
    expect(indexNames,contains('idx_anchor_source_account_date'));
    expect(
      indexNames,
      contains('idx_balance_reconciliation_account_date'),
    );
  });

}

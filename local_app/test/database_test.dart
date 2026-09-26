import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:sqlite3/sqlite3.dart';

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

  test('fresh database has settings defaults', () {
    expect(store.currencySymbol,'£');
    expect(store.dateFormat,'DD/MM/YYYY');
    expect(store.region,'england_wales');
    expect(store.layoutStyle,0);
    expect(store.backupReminderDays,30);
    expect(store.automaticBackupDays,0);
    expect(store.onboardingComplete,false);
    expect(store.bankBalanceCorrectionThresholdCents,1);
    expect(store.schemaVersion,5);

    final tables=store.db
        .select("SELECT name FROM sqlite_master WHERE type='table'")
        .map((r)=>r['name'].toString())
        .toSet();
    expect(tables,containsAll(<String>{
      'bank_pending_transactions',
      'bank_connection_states',
      'bank_sync_batches',
      'history_actions',
    }));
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

  test('backup health state persists independently for safety and recovery', () {
    final safetyTime=DateTime(2026,9,26,7,30);
    final recoveryTime=DateTime(2026,9,26,7,45);

    expect(store.safetyBackupHealth,'unknown');
    expect(store.recoveryBackupHealth,'unknown');

    store.setSafetyBackupVerification(
      healthy:true,
      verifiedAt:safetyTime,
      checksumSha256:List.filled(64,'a').join(),
    );
    store.setRecoveryBackupVerification(
      healthy:false,
      verifiedAt:recoveryTime,
      checksumSha256:List.filled(64,'b').join(),
    );

    expect(store.safetyBackupHealth,'healthy');
    expect(store.recoveryBackupHealth,'needs_attention');
    expect(store.lastVerifiedSafetyBackupAt,safetyTime);
    expect(store.lastVerifiedRecoveryBackupAt,recoveryTime);
    expect(store.lastVerifiedSafetyBackupSha256,List.filled(64,'a').join());
    expect(store.lastVerifiedRecoveryBackupSha256,isNull);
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
    final history=store.historyActions();
    expect(history.length,1);
    expect(history.single.actionType,'reset');
    expect(history.single.reversible,false);
  });

  test('screen privacy defaults off and can be enabled', () {
    expect(store.screenPrivacyEnabled,false);
    store.setScreenPrivacyEnabled(true);
    expect(store.screenPrivacyEnabled,true);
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

  test('recorded repayment upsert prevents duplicate dates', () {
    final id=store.insertDebt('Loan',100000,20000,paymentStartDate:DateTime(2026,10,1));
    store.upsertRepayment(id,DateTime(2026,10,1),15000);
    store.upsertRepayment(id,DateTime(2026,10,1),25000);
    final debt=store.debts().single;
    expect(debt.repayments.length,1);
    expect(debt.repayments.single.amountCents,25000);
  });

  test('transaction deletion restores the exact record and sync identity', () {
    final id=store.addOneOff(OneOffTransaction(
      date:DateTime(2026,9,18),
      name:'Car service',
      amountCents:-22000,
      direction:'out',
      category:'Transport',
      iconKey:'car',
      sourceType:'manual',
    ));
    final syncBefore=store.db.select(
      "SELECT uid,revision FROM sync_metadata "
      "WHERE entity_type='one_off' AND local_key=?",
      ['$id'],
    ).single;

    final historyId=store.deleteOneOffReversibly(id);
    expect(store.oneOffs(),isEmpty);
    expect(store.historyActions().first.canUndo,true);

    expect(store.undoHistoryAction(historyId),true);
    final restored=store.oneOffs().single;
    expect(restored.id,id);
    expect(restored.name,'Car service');
    expect(restored.amountCents,-22000);
    expect(restored.category,'Transport');

    final syncAfter=store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='one_off' AND local_key=?",
      ['$id'],
    ).single;
    expect(syncAfter['uid'],syncBefore['uid']);
    expect(syncAfter['revision'] as int,greaterThan(syncBefore['revision'] as int));
    expect(syncAfter['deleted'],0);
    expect(store.historyActions().first.wasUndone,true);
  });

  test('recurring deletion undo preserves schedule dates and frozen history links', () {
    store.addRecurring(RecurringPayment(
      name:'Rent',
      amountCents:-90000,
      direction:'out',
      category:'Housing',
      iconKey:'home',
      frequency:'monthly',
      dueDay:1,
      startDate:DateTime(2026,1,1),
      endDate:DateTime(2027,1,1),
      workingDayRule:'next_working_day',
    ));
    var recurring=store.recurringPayments().single;
    store.freezeRecurringHistory(
      recurring,
      [
        PaymentOccurrence(
          recurringPaymentId:recurring.id,
          date:DateTime(2026,8,3),
          name:'Rent',
          amountCents:-90000,
          direction:'out',
          category:'Housing',
          iconKey:'home',
        ),
      ],
      DateTime(2026,8,31),
    );
    recurring=store.recurringPayments().single;
    final originalId=recurring.id!;
    final occurrenceId=store.paymentOccurrences().single.id!;

    final historyId=store.deleteRecurringReversibly(originalId);
    expect(store.recurringPayments(),isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId,isNull);

    expect(store.undoHistoryAction(historyId),true);
    final restored=store.recurringPayments().single;
    expect(restored.id,originalId);
    expect(restored.startDate,DateTime(2026,1,1));
    expect(restored.endDate,DateTime(2027,1,1));
    expect(restored.frozenThrough,DateTime(2026,8,31));
    final occurrence=store.paymentOccurrences().single;
    expect(occurrence.id,occurrenceId);
    expect(occurrence.recurringPaymentId,originalId);
  });

  test('debt deletion undo restores child records and account link exactly', () {
    final debtId=store.insertDebt(
      'Loan',
      100000,
      10000,
      paymentStartDate:DateTime(2026,10,1),
    );
    store.upsertRepayment(
      debtId,
      DateTime(2026,9,20),
      12000,
      status:'recorded',
    );
    store.upsertDebtPaymentChange(
      debtId,
      DateTime(2026,11,1),
      15000,
    );
    store.upsertDebtBalanceAnchor(
      debtId,
      DateTime(2026,9,21),
      88000,
      note:'Statement balance',
    );
    final accountId=store.insertBalanceAccount(FinanceAccount(
      name:'Loan account',
      accountType:'loan',
      accountKind:'liability',
      linkedDebtId:debtId,
    ));
    final before=store.debts().single;
    final repaymentId=before.repayments.single.id;
    final changeId=before.paymentChanges.single.id;
    final anchorId=before.balanceAnchors.single.id;

    final historyId=store.deleteDebtReversibly(debtId);
    expect(store.debts(),isEmpty);
    expect(
      store.balanceAccounts(activeOnly:false).single.linkedDebtId,
      isNull,
    );

    expect(store.undoHistoryAction(historyId),true);
    final restored=store.debts().single;
    expect(restored.id,debtId);
    expect(restored.repayments.single.id,repaymentId);
    expect(restored.paymentChanges.single.id,changeId);
    expect(restored.balanceAnchors.single.id,anchorId);
    final account=store.balanceAccounts(activeOnly:false)
        .firstWhere((a)=>a.id==accountId);
    expect(account.linkedDebtId,debtId);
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
    final counts=store.inspectBackupCounts(backup);
    expect(counts['balances'],1);
    expect(counts['recurring'],0);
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

    store.deleteRecurring(recurring.id!);
    final deleted=store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;
    expect(deleted['uid'],first['uid']);
    expect(deleted['deleted'],1);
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
    store.deleteRecurring(saved.id!);
    expect(store.recurringPayments(),isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId,isNull);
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
    store.upsertRepayment(id,DateTime(2026,9,20),30000,status:'recorded');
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
    store.upsertRepayment(id,DateTime(2026,9,20),30000,status:'extra');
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

    expect(store.schemaVersion,5);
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

  test('schema 4 migration adds durable history and backup health without losing data', () async {
    final path=store.path;
    store.addAnchor(
      BalanceAnchor(date:DateTime(2026,9,1),totalCents:123400),
    );
    store.close();

    final raw=sqlite3.open(path);
    raw.execute('DROP INDEX IF EXISTS idx_history_actions_created');
    raw.execute('DROP TABLE IF EXISTS history_actions');

    final settingsColumns=raw
        .select('PRAGMA table_info(settings)')
        .map((row)=>row['name'].toString())
        .toSet();
    for(final column in const [
      'last_verified_safety_backup_at',
      'last_verified_recovery_backup_at',
      'last_verified_safety_backup_sha256',
      'last_verified_recovery_backup_sha256',
      'safety_backup_health',
      'recovery_backup_health',
    ]){
      if(settingsColumns.contains(column)){
        raw.execute('ALTER TABLE settings DROP COLUMN $column');
      }
    }
    raw.execute('PRAGMA user_version = 4');
    raw.dispose();

    store=await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion,5);
    expect(store.anchors().single.totalCents,123400);
    expect(store.historyActions(),isEmpty);
    expect(store.safetyBackupHealth,'unknown');
    expect(store.recoveryBackupHealth,'unknown');

    final columns=store.db
        .select('PRAGMA table_info(settings)')
        .map((row)=>row['name'].toString())
        .toSet();
    expect(columns,containsAll(<String>{
      'last_verified_safety_backup_at',
      'last_verified_recovery_backup_at',
      'last_verified_safety_backup_sha256',
      'last_verified_recovery_backup_sha256',
      'safety_backup_health',
      'recovery_backup_health',
    }));
    final tables=store.db
        .select("SELECT name FROM sqlite_master WHERE type='table'")
        .map((row)=>row['name'].toString())
        .toSet();
    expect(tables,contains('history_actions'));
  });

  test('schema 3 migration turns screenshot protection off once', () async {
    final path=store.path;
    store.setScreenPrivacyEnabled(true);
    store.close();

    final raw=sqlite3.open(path);
    raw.execute('PRAGMA user_version = 3');
    raw.dispose();

    store=await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion,5);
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

    expect(store.schemaVersion,5);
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
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN source_type');
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN provider_key');
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN provider_account_ref');
    raw.execute('ALTER TABLE balance_accounts DROP COLUMN connection_ref');
    raw.execute('PRAGMA user_version = 1');
    raw.dispose();

    store=await LocalDatabase.openAtPath(path);
    expect(store.schemaVersion,5);
    expect(store.anchors().single.totalCents,123400);
    expect(store.anchors().single.sourceType,'manual');
    expect(store.bankBalanceCorrectionThresholdCents,1);
  });

}

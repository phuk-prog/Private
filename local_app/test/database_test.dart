import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';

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

  test('fresh database has v0.4 settings defaults', () {
    expect(store.currencySymbol,'£');
    expect(store.dateFormat,'DD/MM/YYYY');
    expect(store.region,'england_wales');
    expect(store.layoutStyle,0);
  });

  test('balance check stores one combined anchor and account rows', () {
    final d=DateTime(2026,9,21);
    store.saveBalanceCheck(d,[
      BalanceAccountEntry(date:d,accountType:'current',accountName:'Current account',amountCents:120000),
      BalanceAccountEntry(date:d,accountType:'credit_card',accountName:'Credit card',amountCents:-20000),
    ]);
    expect(store.anchors().single.totalCents,100000);
    expect(store.accountEntriesForDate(d).length,2);
    expect(store.hasAnchorOn(d),true);
  });

  test('repayment upsert prevents duplicate date overrides', () {
    final id=store.insertDebt('Loan',100000,20000,paymentStartDate:DateTime(2026,10,1));
    store.upsertRepayment(id,DateTime(2026,10,1),15000);
    store.upsertRepayment(id,DateTime(2026,10,1),25000);
    final debt=store.debts().single;
    expect(debt.repayments.length,1);
    expect(debt.repayments.single.amountCents,25000);
  });

  test('PIN verifier is not restored from another database', () async {
    store.setPin('hash','salt');
    final otherPath='${dir.path}${Platform.pathSeparator}other.sqlite';
    final other=await LocalDatabase.openAtPath(otherPath);
    other.addAnchor(BalanceAnchor(date:DateTime(2026,9,1),totalCents:50000));
    other.close();
    store.restoreFromBackup(otherPath);
    expect(store.pinEnabled,true);
    expect(store.anchors().single.totalCents,50000);
  });
}

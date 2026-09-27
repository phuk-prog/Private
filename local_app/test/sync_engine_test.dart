import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/sync/sync_engine.dart';

void main(){
  late Directory dir;
  late LocalDatabase store;
  const actorA='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const actorB='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

  setUp(()async{
    dir=Directory.systemTemp.createTempSync('money_calendar_sync_engine_');
    store=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}a.sqlite',
      syncActorId:actorA,
    );
  });

  tearDown((){
    store.close();
    if(dir.existsSync())dir.deleteSync(recursive:true);
  });

  SyncEngine pairedEngine(){
    final engine=SyncEngine(store);
    engine.recordAuthenticatedPeer(
      actorId:actorB,
      displayName:'Peer B',
      identityPublicKey:'synthetic-public-key-b',
      identityFingerprint:'fingerprint-b',
      now:DateTime.utc(2026,9,27),
    );
    return engine;
  }

  test('wire payload uses stable UIDs instead of local relationship ids', (){
    final debtId=store.insertDebt(
      'Card',100000,10000,paymentStartDate:DateTime(2026,10,1),
    );
    store.insertBalanceAccount(FinanceAccount(
      name:'Card account',
      accountType:'credit_card',
      accountKind:'liability',
      linkedDebtId:debtId,
      sourceType:'connected',
      providerKey:'provider',
      providerAccountRef:'acct-1',
      connectionRef:'device-local-consent',
    ));
    store.insertRepayment(debtId,DateTime(2026,10,1),10000);

    final engine=pairedEngine();
    final changes=engine.outboundChangesForPeer(actorB);
    final account=changes.lastWhere(
      (change)=>change.entityType=='balance_account',
    );
    final repayment=changes.lastWhere(
      (change)=>change.entityType=='debt_repayment',
    );

    final debtUid=store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='debt' AND local_key=?",
      [debtId.toString()],
    ).single['uid'];

    expect(account.payload,containsPair('linked_debt_uid',debtUid));
    expect(account.payload,not(contains('linked_debt_id')));
    expect(account.payload,not(contains('id')));
    expect(account.payload,not(contains('connection_ref')));
    expect(account.payload,containsPair('source_type','manual'));

    expect(repayment.payload,containsPair('debt_uid',debtUid));
    expect(repayment.payload,not(contains('debt_id')));
    expect(repayment.payload,not(contains('id')));
  });

  test('per-origin peer acknowledgements make delivery idempotent and forwardable', (){
    store.addRecurring(RecurringPayment(
      name:'Salary',
      amountCents:250000,
      direction:'in',
      frequency:'monthly',
      dueDay:28,
    ));
    final engine=pairedEngine();
    var pending=engine.outboundChangesForPeer(actorB);
    expect(pending,hasLength(1));

    final sent=pending.single;
    engine.recordPeerAcknowledgements(
      actorB,
      <String,int>{actorA:sent.actorSequence},
    );
    expect(engine.outboundChangesForPeer(actorB),isEmpty);
    expect(engine.pendingChangeCountForPeer(actorB),0);
  });

  test('tombstones remain until every trusted peer acknowledges deletion', (){
    store.addRecurring(RecurringPayment(
      name:'Rent',
      amountCents:-10000,
      direction:'out',
      frequency:'monthly',
      dueDay:1,
    ));
    final recurring=store.recurringPayments().single;
    store.deleteRecurringWithFrozenHistory(
      recurring,
      const <PaymentOccurrence>[],
      DateTime(2026,9,1),
    );
    final engine=pairedEngine();
    final deletion=engine.outboundChangesForPeer(actorB).lastWhere(
      (change)=>change.entityType=='recurring_payment'&&
          change.operation=='delete',
    );

    expect(engine.purgeAcknowledgedTombstones(),0);
    engine.recordPeerAcknowledgements(
      actorB,
      <String,int>{deletion.originActorId:deletion.actorSequence},
    );
    expect(engine.purgeAcknowledgedTombstones(),1);
    expect(
      store.db.select(
        'SELECT 1 FROM sync_metadata WHERE uid=?',
        [deletion.entityUid],
      ),
      isEmpty,
    );
  });

  test('capability negotiation fails closed on schema or feature mismatch', (){
    final engine=SyncEngine(store);
    final compatible=engine.capabilities;
    expect(engine.compatibilityIssue(compatible),isNull);

    final wrongSchema=SyncCapabilities(
      protocolVersion:compatible.protocolVersion,
      policyVersion:compatible.policyVersion,
      databaseSchemaVersion:compatible.databaseSchemaVersion+1,
      features:compatible.features,
    );
    expect(engine.compatibilityIssue(wrongSchema),contains('schema mismatch'));

    final missingFeature=SyncCapabilities(
      protocolVersion:compatible.protocolVersion,
      policyVersion:compatible.policyVersion,
      databaseSchemaVersion:compatible.databaseSchemaVersion,
      features:const <String>{'uid-relations-v1'},
    );
    expect(
      engine.compatibilityIssue(missingFeature),
      contains('missing required sync capabilities'),
    );
  });
}

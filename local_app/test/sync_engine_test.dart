import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/sync/sync_engine.dart';
import 'package:money_calendar/sync/sync_models.dart';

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

  test('forgotten unacknowledged peer still blocks tombstone purge', (){
    store.addRecurring(RecurringPayment(
      name:'Old bill',
      amountCents:-1000,
      direction:'out',
      frequency:'monthly',
      dueDay:3,
    ));
    final recurring=store.recurringPayments().single;
    store.deleteRecurringWithFrozenHistory(
      recurring,
      const <PaymentOccurrence>[],
      DateTime(2026,9,27),
    );
    final engine=pairedEngine();
    engine.forgetPeer(actorB,now:DateTime.utc(2026,9,28));

    expect(engine.purgeAcknowledgedTombstones(),0);
    expect(
      store.db.select(
        "SELECT deleted FROM sync_metadata "
        "WHERE entity_type='recurring_payment'",
      ).single['deleted'],
      1,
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

  Future<({LocalDatabase peer,SyncEngine localEngine,SyncEngine peerEngine})>
      openPairedPeer() async {
    final peer=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}b.sqlite',
      syncActorId:actorB,
    );
    final localEngine=SyncEngine(store);
    final peerEngine=SyncEngine(peer);
    localEngine.recordAuthenticatedPeer(
      actorId:actorB,
      displayName:'Peer B',
      identityPublicKey:'synthetic-public-key-b',
      identityFingerprint:'fingerprint-b',
      now:DateTime.utc(2026,9,27),
    );
    peerEngine.recordAuthenticatedPeer(
      actorId:actorA,
      displayName:'Peer A',
      identityPublicKey:'synthetic-public-key-a',
      identityFingerprint:'fingerprint-a',
      now:DateTime.utc(2026,9,27),
    );
    return (
      peer:peer,
      localEngine:localEngine,
      peerEngine:peerEngine,
    );
  }

  test('two-database first seed preserves UID relationships and replays idempotently', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      final debtId=store.insertDebt(
        'Card',
        100000,
        10000,
        paymentStartDate:DateTime(2026,10,1),
      );
      store.insertBalanceAccount(FinanceAccount(
        name:'Card account',
        accountType:'credit_card',
        accountKind:'liability',
        linkedDebtId:debtId,
        sourceType:'connected',
        providerKey:'provider',
        providerAccountRef:'acct-1',
        connectionRef:'device-a-consent',
      ));
      store.insertRepayment(
        debtId,
        DateTime(2026,10,1),
        10000,
      );

      var backupCount=0;
      final batch=pair.localEngine.createBatchForPeer(actorB);
      final result=await pair.peerEngine.applyBatch(
        batch,
        createSafetyBackup:(_) async =>backupCount++,
      );

      expect(result.appliedChanges,batch.changes.length);
      expect(result.conflictCount,0);
      expect(result.backupCreated,true);
      expect(backupCount,1);
      expect(peer.debts(),hasLength(1));
      expect(peer.debts().single.repayments,hasLength(1));
      final account=peer.balanceAccounts().single;
      expect(account.linkedDebtId,peer.debts().single.id);
      expect(account.sourceType,'manual');
      expect(account.connectionRef,isNull);

      final duplicate=await pair.peerEngine.applyBatch(
        batch,
        createSafetyBackup:(_) async =>backupCount++,
      );
      expect(duplicate.appliedChanges,0);
      expect(duplicate.duplicateChanges,batch.changes.length);
      expect(duplicate.backupCreated,false);
      expect(backupCount,1);
      expect(peer.debts(),hasLength(1));
      expect(peer.debts().single.repayments,hasLength(1));

      final ack=pair.peerEngine.createBatchForPeer(actorA);
      expect(ack.changes,isEmpty);
      await pair.localEngine.applyBatch(
        ack,
        createSafetyBackup:(_) async {
          fail('Acknowledgement-only batch must not create a Safety Backup.');
        },
      );
      expect(pair.localEngine.pendingChangeCountForPeer(actorB),0);
    }finally{
      peer.close();
    }
  });

  test('concurrent edit is stored for review and never overwrites local finance', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      store.addRecurring(RecurringPayment(
        name:'Rent',
        amountCents:-10000,
        direction:'out',
        frequency:'monthly',
        dueDay:1,
      ));
      final seed=pair.localEngine.createBatchForPeer(actorB);
      await pair.peerEngine.applyBatch(
        seed,
        createSafetyBackup:(_) async {},
      );

      final localRule=store.recurringPayments().single;
      store.updateRecurring(localRule.copyWith(name:'Rent from A'));

      final peerRule=peer.recurringPayments().single;
      peer.updateRecurring(peerRule.copyWith(name:'Rent from B'));

      var backupCount=0;
      final result=await pair.peerEngine.applyBatch(
        pair.localEngine.createBatchForPeer(actorB),
        createSafetyBackup:(_) async =>backupCount++,
      );

      expect(result.appliedChanges,0);
      expect(result.conflictCount,1);
      expect(result.backupCreated,false);
      expect(backupCount,0);
      expect(peer.recurringPayments().single.name,'Rent from B');
      final conflicts=peer.db.select(
        "SELECT status,incoming_operation FROM sync_conflicts",
      );
      expect(conflicts,hasLength(1));
      expect(conflicts.single['status'],'open');
      expect(conflicts.single['incoming_operation'],'update');
    }finally{
      peer.close();
    }
  });

  test('concurrent edit versus delete becomes a conflict instead of resurrection', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      store.addRecurring(RecurringPayment(
        name:'Subscription',
        amountCents:-1200,
        direction:'out',
        frequency:'monthly',
        dueDay:2,
      ));
      await pair.peerEngine.applyBatch(
        pair.localEngine.createBatchForPeer(actorB),
        createSafetyBackup:(_) async {},
      );

      final localRule=store.recurringPayments().single;
      store.updateRecurring(localRule.copyWith(name:'Subscription A'));

      final peerRule=peer.recurringPayments().single;
      peer.deleteRecurringWithFrozenHistory(
        peerRule,
        const <PaymentOccurrence>[],
        DateTime(2026,9,27),
      );

      final result=await pair.peerEngine.applyBatch(
        pair.localEngine.createBatchForPeer(actorB),
        createSafetyBackup:(_) async {
          fail('Conflicted batch must not create a Safety Backup.');
        },
      );
      expect(result.conflictCount,1);
      expect(peer.recurringPayments(),isEmpty);
      expect(
        peer.db.select(
          "SELECT COUNT(*) AS n FROM sync_conflicts WHERE status='open'",
        ).single['n'],
        1,
      );
    }finally{
      peer.close();
    }
  });

  test('out-of-order actor sequences are rejected before backup or mutation', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      store.addRecurring(RecurringPayment(
        name:'First',
        amountCents:-100,
        direction:'out',
        frequency:'monthly',
        dueDay:1,
      ));
      store.addRecurring(RecurringPayment(
        name:'Second',
        amountCents:-200,
        direction:'out',
        frequency:'monthly',
        dueDay:2,
      ));
      final batch=pair.localEngine.createBatchForPeer(actorB);
      final reversed=SyncBatch(
        capabilities:batch.capabilities,
        senderActorId:batch.senderActorId,
        acknowledgedSequences:batch.acknowledgedSequences,
        changes:batch.changes.reversed.toList(growable:false),
      );

      var backupCount=0;
      await expectLater(
        pair.peerEngine.applyBatch(
          reversed,
          createSafetyBackup:(_) async =>backupCount++,
        ),
        throwsA(isA<StateError>()),
      );
      expect(backupCount,0);
      expect(peer.recurringPayments(),isEmpty);
      expect(
        peer.db.select('SELECT COUNT(*) AS n FROM sync_received_changes')
            .single['n'],
        0,
      );
    }finally{
      peer.close();
    }
  });

  test('mid-group relationship failure rolls the whole incoming batch back', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      final debtId=store.insertDebt(
        'Loan',
        50000,
        5000,
        paymentStartDate:DateTime(2026,10,1),
      );
      store.insertBalanceAccount(FinanceAccount(
        name:'Linked account',
        accountType:'credit_card',
        accountKind:'liability',
        linkedDebtId:debtId,
      ));

      final batch=pair.localEngine.createBatchForPeer(actorB);
      final broken=<SyncChangeEnvelope>[];
      for(final change in batch.changes){
        if(change.entityType=='balance_account'){
          broken.add(SyncChangeEnvelope(
            changeUid:change.changeUid,
            groupUid:change.groupUid,
            entityType:change.entityType,
            entityUid:change.entityUid,
            operation:change.operation,
            originActorId:change.originActorId,
            actorSequence:change.actorSequence,
            baseRevision:change.baseRevision,
            entityRevision:change.entityRevision,
            baseVector:change.baseVector,
            payloadVersion:change.payloadVersion,
            payload:<String,Object?>{
              ...?change.payload,
              'linked_debt_uid':'ffffffffffffffffffffffffffffffff',
            },
          ));
        }else{
          broken.add(change);
        }
      }
      final brokenBatch=SyncBatch(
        capabilities:batch.capabilities,
        senderActorId:batch.senderActorId,
        acknowledgedSequences:batch.acknowledgedSequences,
        changes:broken,
      );

      var backupCount=0;
      await expectLater(
        pair.peerEngine.applyBatch(
          brokenBatch,
          createSafetyBackup:(_) async =>backupCount++,
        ),
        throwsA(isA<StateError>()),
      );
      expect(backupCount,1);
      expect(peer.debts(),isEmpty);
      expect(peer.balanceAccounts(activeOnly:false),isEmpty);
      expect(
        peer.db.select('SELECT COUNT(*) AS n FROM sync_received_changes')
            .single['n'],
        0,
      );
    }finally{
      peer.close();
    }
  });

  test('Safety Backup failure prevents incoming finance mutation', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      store.addRecurring(RecurringPayment(
        name:'Salary',
        amountCents:250000,
        direction:'in',
        frequency:'monthly',
        dueDay:28,
      ));
      final batch=pair.localEngine.createBatchForPeer(actorB);

      await expectLater(
        pair.peerEngine.applyBatch(
          batch,
          createSafetyBackup:(_) async {
            throw StateError('synthetic backup failure');
          },
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        pair.peerEngine.peers().single.lastError,
        contains('synthetic backup failure'),
      );
      expect(peer.recurringPayments(),isEmpty);
      expect(
        peer.db.select('SELECT COUNT(*) AS n FROM sync_received_changes')
            .single['n'],
        0,
      );
    }finally{
      peer.close();
    }
  });

  test('forget and full re-pair reset acknowledgement state safely', () async {
    final engine=pairedEngine();
    store.addRecurring(RecurringPayment(
      name:'Rent',
      amountCents:-10000,
      direction:'out',
      frequency:'monthly',
      dueDay:1,
    ));
    final change=engine.outboundChangesForPeer(actorB).single;
    engine.recordPeerAcknowledgements(
      actorB,
      <String,int>{actorA:change.actorSequence},
    );
    expect(engine.pendingChangeCountForPeer(actorB),0);

    engine.forgetPeer(actorB,now:DateTime.utc(2026,9,28));
    expect(engine.peers().single.trusted,false);

    engine.recordAuthenticatedPeer(
      actorId:actorB,
      displayName:'Peer B repaired',
      identityPublicKey:'synthetic-new-key-b',
      identityFingerprint:'fingerprint-b-new',
      fullResync:true,
      now:DateTime.utc(2026,9,29),
    );
    expect(engine.pendingChangeCountForPeer(actorB),1);
    expect(engine.acknowledgementsForPeer(actorB),isEmpty);
  });


  test('identity rotation revokes all trusted peers until re-pairing', (){
    final engine=pairedEngine();
    expect(engine.peers().single.trusted,true);

    engine.revokeAllPeersForIdentityRotation(
      now:DateTime.utc(2026,9,30),
    );

    final peer=engine.peers().single;
    expect(peer.trusted,false);
    expect(peer.lastError,contains('re-pair'));

    expect(
      ()=>engine.createBatchForPeer(actorB),
      throwsA(isA<StateError>()),
    );

    engine.recordAuthenticatedPeer(
      actorId:actorB,
      displayName:'Peer B repaired',
      identityPublicKey:'synthetic-rotated-key-b',
      identityFingerprint:'fingerprint-b-rotated',
      fullResync:true,
      now:DateTime.utc(2026,10,1),
    );
    expect(engine.peers().single.trusted,true);
  });


  test('lost acknowledgement causes safe duplicate replay without duplicate finance', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      store.addRecurring(RecurringPayment(
        name:'Salary',
        amountCents:250000,
        direction:'in',
        frequency:'monthly',
        dueDay:28,
      ));

      final first=pair.localEngine.createBatchForPeer(actorB);
      expect(first.changes,hasLength(1));
      await pair.peerEngine.applyBatch(
        first,
        createSafetyBackup:(_) async {},
      );
      expect(peer.recurringPayments(),hasLength(1));

      final replay=pair.localEngine.createBatchForPeer(actorB);
      expect(replay.changes,hasLength(1));
      expect(replay.changes.single.changeUid,first.changes.single.changeUid);

      var backupCount=0;
      final replayResult=await pair.peerEngine.applyBatch(
        replay,
        createSafetyBackup:(_) async =>backupCount++,
      );
      expect(replayResult.appliedChanges,0);
      expect(replayResult.duplicateChanges,1);
      expect(replayResult.backupCreated,false);
      expect(backupCount,0);
      expect(peer.recurringPayments(),hasLength(1));

      final acknowledgement=pair.peerEngine.createBatchForPeer(actorA);
      await pair.localEngine.applyBatch(
        acknowledgement,
        createSafetyBackup:(_) async {
          fail('Acknowledgement-only retry must not create a Safety Backup.');
        },
      );
      expect(pair.localEngine.pendingChangeCountForPeer(actorB),0);
    }finally{
      peer.close();
    }
  });

  test('delete then recreate uses a new UID and never resurrects tombstone identity', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      store.addRecurring(RecurringPayment(
        name:'Gym',
        amountCents:-3000,
        direction:'out',
        frequency:'monthly',
        dueDay:5,
      ));
      final original=store.recurringPayments().single;
      final oldUid=store.db.select(
        "SELECT uid FROM sync_metadata "
        "WHERE entity_type='recurring_payment' AND local_key=?",
        [original.id.toString()],
      ).single['uid'] as String;

      await pair.peerEngine.applyBatch(
        pair.localEngine.createBatchForPeer(actorB),
        createSafetyBackup:(_) async {},
      );
      await pair.localEngine.applyBatch(
        pair.peerEngine.createBatchForPeer(actorA),
        createSafetyBackup:(_) async {
          fail('Acknowledgement-only batch must not create a Safety Backup.');
        },
      );

      store.deleteRecurringWithFrozenHistory(
        original,
        const <PaymentOccurrence>[],
        DateTime(2026,9,27),
      );
      await pair.peerEngine.applyBatch(
        pair.localEngine.createBatchForPeer(actorB),
        createSafetyBackup:(_) async {},
      );
      expect(peer.recurringPayments(),isEmpty);
      await pair.localEngine.applyBatch(
        pair.peerEngine.createBatchForPeer(actorA),
        createSafetyBackup:(_) async {
          fail('Acknowledgement-only batch must not create a Safety Backup.');
        },
      );

      store.addRecurring(RecurringPayment(
        name:'Gym',
        amountCents:-3000,
        direction:'out',
        frequency:'monthly',
        dueDay:5,
      ));
      final recreated=store.recurringPayments().single;
      final newUid=store.db.select(
        "SELECT uid FROM sync_metadata "
        "WHERE entity_type='recurring_payment' AND local_key=?",
        [recreated.id.toString()],
      ).single['uid'] as String;
      expect(newUid,isNot(oldUid));

      await pair.peerEngine.applyBatch(
        pair.localEngine.createBatchForPeer(actorB),
        createSafetyBackup:(_) async {},
      );
      expect(peer.recurringPayments(),hasLength(1));
      expect(peer.recurringPayments().single.name,'Gym');

      final oldState=peer.db.select(
        'SELECT deleted FROM sync_metadata WHERE uid=?',
        [oldUid],
      ).single;
      final newState=peer.db.select(
        'SELECT deleted FROM sync_metadata WHERE uid=?',
        [newUid],
      ).single;
      expect(oldState['deleted'],1);
      expect(newState['deleted'],0);
    }finally{
      peer.close();
    }
  });

  test('schema mismatch is rejected before Safety Backup or finance mutation', () async {
    final pair=await openPairedPeer();
    final peer=pair.peer;
    try{
      store.addRecurring(RecurringPayment(
        name:'Rent',
        amountCents:-100000,
        direction:'out',
        frequency:'monthly',
        dueDay:1,
      ));
      final valid=pair.localEngine.createBatchForPeer(actorB);
      final incompatible=SyncBatch(
        capabilities:SyncCapabilities(
          protocolVersion:valid.capabilities.protocolVersion,
          policyVersion:valid.capabilities.policyVersion,
          databaseSchemaVersion:valid.capabilities.databaseSchemaVersion+1,
          features:valid.capabilities.features,
        ),
        senderActorId:valid.senderActorId,
        acknowledgedSequences:valid.acknowledgedSequences,
        changes:valid.changes,
      );

      var backupCount=0;
      await expectLater(
        pair.peerEngine.applyBatch(
          incompatible,
          createSafetyBackup:(_) async =>backupCount++,
        ),
        throwsA(isA<SyncCompatibilityException>()),
      );
      expect(backupCount,0);
      expect(peer.recurringPayments(),isEmpty);
      expect(
        pair.peerEngine.peers().single.lastError,
        contains('schema mismatch'),
      );
    }finally{
      peer.close();
    }
  });


}

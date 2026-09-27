import 'dart:convert';

import '../app/app_metadata.dart';
import '../backup_service.dart';
import '../database.dart';
import 'sync_models.dart';
import 'sync_policy.dart';

class SyncCompatibilityException implements Exception {
  final String message;
  const SyncCompatibilityException(this.message);
  @override
  String toString()=>message;
}

class SyncEngine {
  final LocalDatabase store;

  const SyncEngine(this.store);

  SyncCapabilities get capabilities=>SyncCapabilities(
    protocolVersion:moneyCalendarSyncProtocolVersion,
    policyVersion:moneyCalendarSyncPolicyVersion,
    databaseSchemaVersion:currentDatabaseSchemaVersion,
    features:moneyCalendarRequiredSyncCapabilities,
  );

  String? compatibilityIssue(SyncCapabilities remote){
    if(remote.protocolVersion!=moneyCalendarSyncProtocolVersion){
      return 'Unsupported sync protocol version ${remote.protocolVersion}.';
    }
    if(remote.policyVersion!=moneyCalendarSyncPolicyVersion){
      return 'Unsupported sync policy version ${remote.policyVersion}.';
    }
    if(remote.databaseSchemaVersion!=currentDatabaseSchemaVersion){
      return 'Database schema mismatch: local ${currentDatabaseSchemaVersion}, '
          'peer ${remote.databaseSchemaVersion}.';
    }
    final missing=moneyCalendarRequiredSyncCapabilities
        .difference(remote.features);
    if(missing.isNotEmpty){
      final sorted=missing.toList()..sort();
      return 'Peer is missing required sync capabilities: ${sorted.join(', ')}.';
    }
    return null;
  }

  void requireCompatible(SyncCapabilities remote){
    final issue=compatibilityIssue(remote);
    if(issue!=null)throw SyncCompatibilityException(issue);
  }

  String _normalizeActor(String value){
    final normalized=value.trim().toLowerCase();
    if(!RegExp(r'^[0-9a-f]{32}$').hasMatch(normalized)){
      throw ArgumentError.value(value,'actorId','Expected 32 hexadecimal characters.');
    }
    return normalized;
  }

  void recordAuthenticatedPeer({
    required String actorId,
    required String displayName,
    required String identityPublicKey,
    required String identityFingerprint,
    bool fullResync=false,
    DateTime? now,
  }){
    final actor=_normalizeActor(actorId);
    if(actor==store.syncActorId){
      throw ArgumentError('A device cannot pair with itself.');
    }
    if(displayName.trim().isEmpty||
        identityPublicKey.trim().isEmpty||
        identityFingerprint.trim().isEmpty){
      throw ArgumentError('Peer identity details are required.');
    }
    final timestamp=(now??DateTime.now()).toUtc().toIso8601String();
    store.db.execute('''
      INSERT INTO sync_peers(
        peer_actor_id,display_name,identity_public_key,identity_fingerprint,
        trusted,paired_at,revoked_at,last_error
      ) VALUES(?,?,?,?,1,?,NULL,NULL)
      ON CONFLICT(peer_actor_id) DO UPDATE SET
        display_name=excluded.display_name,
        identity_public_key=excluded.identity_public_key,
        identity_fingerprint=excluded.identity_fingerprint,
        trusted=1,
        revoked_at=NULL,
        last_error=NULL
    ''',[actor,displayName.trim(),identityPublicKey.trim(),
         identityFingerprint.trim(),timestamp]);
    if(fullResync){
      store.db.execute(
        'DELETE FROM sync_peer_acknowledgements WHERE peer_actor_id=?',
        [actor],
      );
      store.db.execute(
        'UPDATE sync_peers SET last_acknowledged_local_sequence=0,'
        'last_received_sequence=0 WHERE peer_actor_id=?',
        [actor],
      );
    }
  }

  void forgetPeer(String actorId,{DateTime? now}){
    final actor=_normalizeActor(actorId);
    final changed=store.db.select(
      'SELECT 1 FROM sync_peers WHERE peer_actor_id=?',
      [actor],
    );
    if(changed.isEmpty)throw StateError('Paired device was not found.');
    store.db.execute(
      'UPDATE sync_peers SET trusted=0,revoked_at=?,last_error=NULL '
      'WHERE peer_actor_id=?',
      [(now??DateTime.now()).toUtc().toIso8601String(),actor],
    );
  }

  void revokeAllPeersForIdentityRotation({DateTime? now}){
    final timestamp=(now??DateTime.now()).toUtc().toIso8601String();
    store.db.execute(
      'UPDATE sync_peers SET trusted=0,revoked_at=?,'
      "last_error='Local sync identity changed; re-pair this device.' "
      'WHERE trusted=1',
      [timestamp],
    );
  }

  bool _isTrustedPeer(String actorId){
    final rows=store.db.select(
      'SELECT trusted FROM sync_peers WHERE peer_actor_id=?',
      [_normalizeActor(actorId)],
    );
    return rows.isNotEmpty&&(rows.single['trusted'] as int)==1;
  }

  void _requireTrustedPeer(String actorId){
    if(!_isTrustedPeer(actorId)){
      throw StateError('Sync peer is not trusted.');
    }
  }

  Map<String,int> acknowledgementsForPeer(String actorId){
    final actor=_normalizeActor(actorId);
    return <String,int>{
      for(final row in store.db.select(
        'SELECT origin_actor_id,actor_sequence '
        'FROM sync_peer_acknowledgements WHERE peer_actor_id=?',
        [actor],
      ))
        row['origin_actor_id'] as String:row['actor_sequence'] as int,
    };
  }

  void recordPeerAcknowledgements(
    String actorId,
    Map<String,int> acknowledgements,
  ){
    final peer=_normalizeActor(actorId);
    _requireTrustedPeer(peer);
    store.db.execute('BEGIN IMMEDIATE');
    try{
      for(final entry in acknowledgements.entries){
        final origin=_normalizeActor(entry.key);
        if(entry.value<0)throw ArgumentError('Acknowledgement cannot be negative.');
        store.db.execute('''
          INSERT INTO sync_peer_acknowledgements(
            peer_actor_id,origin_actor_id,actor_sequence
          ) VALUES(?,?,?)
          ON CONFLICT(peer_actor_id,origin_actor_id) DO UPDATE SET
            actor_sequence=MAX(actor_sequence,excluded.actor_sequence)
        ''',[peer,origin,entry.value]);
      }
      final localAck=acknowledgements[store.syncActorId];
      if(localAck!=null){
        store.db.execute(
          'UPDATE sync_peers SET '
          'last_acknowledged_local_sequence=MAX('
          'last_acknowledged_local_sequence,?) WHERE peer_actor_id=?',
          [localAck,peer],
        );
      }
      store.db.execute('COMMIT');
    }catch(_){
      store.db.execute('ROLLBACK');
      rethrow;
    }
  }

  int pendingChangeCountForPeer(String actorId){
    final peer=_normalizeActor(actorId);
    _requireTrustedPeer(peer);
    return (store.db.select('''
      SELECT COUNT(*) AS n
      FROM sync_change_journal j
      LEFT JOIN sync_peer_acknowledgements a
        ON a.peer_actor_id=?
       AND a.origin_actor_id=j.origin_actor_id
      WHERE j.origin_actor_id<>?
        AND j.actor_sequence>COALESCE(a.actor_sequence,0)
    ''',[peer,peer]).single['n'] as int?)??0;
  }

  List<SyncPeerStatus> peers(){
    final out=<SyncPeerStatus>[];
    for(final row in store.db.select(
      'SELECT * FROM sync_peers ORDER BY trusted DESC,display_name',
    )){
      final actor=row['peer_actor_id'] as String;
      out.add(SyncPeerStatus(
        actorId:actor,
        displayName:row['display_name'] as String,
        identityFingerprint:row['identity_fingerprint'] as String,
        trusted:(row['trusted'] as int)==1,
        pairedAt:DateTime.parse(row['paired_at'] as String),
        lastAttemptAt:row['last_attempt_at']==null
            ?null:DateTime.tryParse(row['last_attempt_at'] as String),
        lastSuccessAt:row['last_success_at']==null
            ?null:DateTime.tryParse(row['last_success_at'] as String),
        lastError:row['last_error'] as String?,
        pendingChanges:(row['trusted'] as int)==1
            ?pendingChangeCountForPeer(actor):0,
      ));
    }
    return out;
  }

  String _uidForLocal(String entityType,Object localKey){
    final rows=store.db.select(
      'SELECT uid FROM sync_metadata WHERE entity_type=? AND local_key=?',
      [entityType,localKey.toString()],
    );
    if(rows.isEmpty){
      throw StateError(
        'Missing stable UID for $entityType local key $localKey.',
      );
    }
    return rows.single['uid'] as String;
  }

  Map<String,int> _decodeVector(Object? value){
    if(value==null)return <String,int>{};
    final decoded=jsonDecode(value as String) as Map<String,dynamic>;
    return <String,int>{
      for(final entry in decoded.entries)
        entry.key:(entry.value as num).toInt(),
    };
  }

  Map<String,Object?>? _wirePayload(
    String entityType,
    Object? payloadJson,
  ){
    if(payloadJson==null)return null;
    final policy=moneyCalendarSyncEntityPolicies[entityType];
    if(policy==null){
      throw StateError('Entity type $entityType is not sync-allowlisted.');
    }
    final raw=Map<String,Object?>.from(
      jsonDecode(payloadJson as String) as Map,
    );
    final wire=<String,Object?>{};
    for(final field in policy.scalarFields){
      if(raw.containsKey(field))wire[field]=raw[field];
    }
    for(final relation in policy.relations){
      final local=raw[relation.localField];
      wire[relation.wireField]=local==null
          ?null
          :_uidForLocal(relation.targetEntityType,local);
    }

    // Connected-bank consent/session identity is installation-local. A peer may
    // retain non-secret provider/account provenance but must reconnect itself.
    if(entityType=='balance_account'&&wire['source_type']=='connected'){
      wire['source_type']='manual';
    }
    return wire;
  }

  List<SyncChangeEnvelope> outboundChangesForPeer(String actorId){
    final peer=_normalizeActor(actorId);
    _requireTrustedPeer(peer);
    final rows=store.db.select('''
      SELECT j.*
      FROM sync_change_journal j
      LEFT JOIN sync_peer_acknowledgements a
        ON a.peer_actor_id=?
       AND a.origin_actor_id=j.origin_actor_id
      WHERE j.origin_actor_id<>?
        AND j.actor_sequence>COALESCE(a.actor_sequence,0)
      ORDER BY j.id
    ''',[peer,peer]);
    return rows.map((row)=>SyncChangeEnvelope(
      changeUid:row['change_uid'] as String,
      groupUid:row['group_uid'] as String,
      entityType:row['entity_type'] as String,
      entityUid:row['entity_uid'] as String,
      operation:row['operation'] as String,
      originActorId:row['origin_actor_id'] as String,
      actorSequence:row['actor_sequence'] as int,
      baseRevision:row['base_revision'] as int,
      entityRevision:row['entity_revision'] as int,
      baseVector:_decodeVector(row['base_vector_json']),
      payloadVersion:row['payload_version'] as int,
      payload:_wirePayload(row['entity_type'] as String,row['payload_json']),
    )).toList(growable:false);
  }

  Map<String,int> localHighWaterMarks(){
    final result=<String,int>{};
    for(final row in store.db.select(
      'SELECT origin_actor_id,MAX(actor_sequence) AS seq '
      'FROM sync_change_journal GROUP BY origin_actor_id',
    )){
      result[row['origin_actor_id'] as String]=(row['seq'] as int?)??0;
    }
    return result;
  }

  SyncBatch createBatchForPeer(String actorId){
    final peer=_normalizeActor(actorId);
    return SyncBatch(
      capabilities:capabilities,
      senderActorId:store.syncActorId,
      acknowledgedSequences:localHighWaterMarks(),
      changes:outboundChangesForPeer(peer),
    );
  }


  Map<String,int> _entityVector(String entityUid){
    return <String,int>{
      for(final row in store.db.select(
        'SELECT actor_id,actor_sequence FROM sync_entity_versions '
        'WHERE entity_uid=?',
        [entityUid],
      ))
        row['actor_id'] as String:row['actor_sequence'] as int,
    };
  }

  ({String localKey,bool deleted})? _entityState(String entityUid){
    final rows=store.db.select(
      'SELECT local_key,deleted FROM sync_metadata WHERE uid=?',
      [entityUid],
    );
    if(rows.isEmpty)return null;
    return (
      localKey:rows.single['local_key'] as String,
      deleted:(rows.single['deleted'] as int)==1,
    );
  }

  bool _isReceived(SyncChangeEnvelope change){
    return store.db.select(
      'SELECT 1 FROM sync_received_changes WHERE change_uid=? '
      'OR (origin_actor_id=? AND actor_sequence=?) LIMIT 1',
      [change.changeUid,change.originActorId,change.actorSequence],
    ).isNotEmpty;
  }

  int _originHighWater(String actorId){
    final row=store.db.select(
      'SELECT COALESCE(MAX(actor_sequence),0) AS seq '
      'FROM sync_change_journal WHERE origin_actor_id=?',
      [actorId],
    ).single;
    return (row['seq'] as int?)??0;
  }

  bool _vectorDominatesBase(
    Map<String,int> local,
    Map<String,int> incomingBase,
  ){
    for(final entry in local.entries){
      if(entry.value>(incomingBase[entry.key]??0))return false;
    }
    return true;
  }

  Map<String,int> _mergeResultVector(SyncChangeEnvelope change){
    final result=<String,int>{...change.baseVector};
    final existing=result[change.originActorId]??0;
    if(change.actorSequence>existing){
      result[change.originActorId]=change.actorSequence;
    }
    return result;
  }

  String _quoteIdentifier(String value)=>
      '"'+value.replaceAll('"','""')+'"';

  String _resolveRelationUid(String entityType,String uid){
    final rows=store.db.select(
      'SELECT local_key,deleted FROM sync_metadata '
      'WHERE entity_type=? AND uid=?',
      [entityType,uid],
    );
    if(rows.isEmpty||(rows.single['deleted'] as int)==1){
      throw StateError(
        'Incoming sync relationship references missing $entityType UID $uid.',
      );
    }
    return rows.single['local_key'] as String;
  }

  Map<String,Object?> _localPayload(SyncChangeEnvelope change){
    final policy=moneyCalendarSyncEntityPolicies[change.entityType];
    if(policy==null){
      throw StateError(
        'Entity type ${change.entityType} is not sync-allowlisted.',
      );
    }
    if(change.payloadVersion!=1){
      throw SyncCompatibilityException(
        'Unsupported payload version ${change.payloadVersion} for '
        '${change.entityType}.',
      );
    }
    final wire=change.payload;
    if(wire==null){
      if(change.operation=='delete')return <String,Object?>{};
      throw FormatException(
        'Incoming ${change.operation} for ${change.entityType} has no payload.',
      );
    }
    final local=<String,Object?>{};
    for(final field in policy.scalarFields){
      if(wire.containsKey(field))local[field]=wire[field];
    }
    for(final relation in policy.relations){
      if(!wire.containsKey(relation.wireField))continue;
      final uid=wire[relation.wireField];
      local[relation.localField]=uid==null
          ?null
          :_resolveRelationUid(relation.targetEntityType,uid.toString());
    }
    return local;
  }

  Map<String,Object?>? _currentLocalPayload(
    String entityType,
    String localKey,
  ){
    final policy=moneyCalendarSyncEntityPolicies[entityType];
    if(policy==null)return null;
    final rows=store.db.select(
      'SELECT * FROM ${_quoteIdentifier(policy.table)} '
      'WHERE ${_quoteIdentifier(policy.keyColumn)}=?',
      [localKey],
    );
    if(rows.isEmpty)return null;
    return <String,Object?>{
      for(final column in rows.single.keys)
        column:rows.single[column],
    };
  }

  Map<String,Object?>? _currentWirePayload(String entityUid){
    final state=_entityState(entityUid);
    if(state==null||state.deleted)return null;
    final meta=store.db.select(
      'SELECT entity_type FROM sync_metadata WHERE uid=?',
      [entityUid],
    ).single;
    final entityType=meta['entity_type'] as String;
    final local=_currentLocalPayload(entityType,state.localKey);
    if(local==null)return null;
    return _wirePayload(entityType,jsonEncode(local));
  }

  void _recordConflict(SyncChangeEnvelope change){
    final localVector=_entityVector(change.entityUid);
    final localPayload=_currentWirePayload(change.entityUid);
    store.db.execute('''
      INSERT OR IGNORE INTO sync_conflicts(
        conflict_uid,entity_type,entity_uid,incoming_change_uid,
        incoming_actor_id,incoming_actor_sequence,incoming_operation,
        incoming_base_vector_json,incoming_payload_json,
        local_vector_json,local_payload_json,status,created_at
      ) VALUES(
        lower(hex(randomblob(16))),?,?,?,?,?,?,?,?,?,?, 'open',
        strftime('%Y-%m-%dT%H:%M:%fZ','now')
      )
    ''',[
      change.entityType,
      change.entityUid,
      change.changeUid,
      change.originActorId,
      change.actorSequence,
      change.operation,
      jsonEncode(change.baseVector),
      change.payload==null?null:jsonEncode(change.payload),
      jsonEncode(localVector),
      localPayload==null?null:jsonEncode(localPayload),
    ]);
  }

  List<SyncChangeEnvelope> _preflightBatch(
    SyncBatch batch, {
    required List<SyncChangeEnvelope> conflicts,
    required void Function() countDuplicate,
  }){
    requireCompatible(batch.capabilities);
    final sender=_normalizeActor(batch.senderActorId);
    _requireTrustedPeer(sender);

    final expected=<String,int>{};
    final effectiveVectors=<String,Map<String,int>>{};
    final effectiveKnown=<String,bool>{};
    final effectiveDeleted=<String,bool>{};
    final accepted=<SyncChangeEnvelope>[];

    for(final change in batch.changes){
      _normalizeActor(change.originActorId);
      if(change.changeUid.trim().isEmpty||
          change.groupUid.trim().isEmpty||
          change.entityUid.trim().isEmpty){
        throw const FormatException('Incoming sync change identity is incomplete.');
      }
      if(!const <String>{'insert','update','delete'}
          .contains(change.operation)){
        throw FormatException(
          'Unsupported incoming sync operation ${change.operation}.',
        );
      }
      if(!moneyCalendarSyncEntityPolicies.containsKey(change.entityType)){
        throw FormatException(
          'Entity type ${change.entityType} is not sync-allowlisted.',
        );
      }
      if(change.actorSequence<=0){
        throw const FormatException(
          'Incoming sync actor sequence must be positive.',
        );
      }
      if(_isReceived(change)){
        countDuplicate();
        continue;
      }

      final origin=change.originActorId;
      final currentExpected=expected.putIfAbsent(
        origin,
        ()=>_originHighWater(origin)+1,
      );
      if(change.actorSequence!=currentExpected){
        throw StateError(
          'Out-of-order sync change for $origin: expected '
          '$currentExpected but received ${change.actorSequence}.',
        );
      }
      expected[origin]=currentExpected+1;

      final state=_entityState(change.entityUid);
      final known=effectiveKnown.putIfAbsent(
        change.entityUid,
        ()=>state!=null,
      );
      final deleted=effectiveDeleted.putIfAbsent(
        change.entityUid,
        ()=>state?.deleted??false,
      );
      final vector=effectiveVectors.putIfAbsent(
        change.entityUid,
        ()=>_entityVector(change.entityUid),
      );

      if(!_vectorDominatesBase(vector,change.baseVector)){
        conflicts.add(change);
        continue;
      }

      if(change.operation=='insert'&&known&&!deleted){
        conflicts.add(change);
        continue;
      }
      if(change.operation!='insert'&&!known){
        throw StateError(
          'Incoming ${change.operation} references unknown entity UID '
          '${change.entityUid}.',
        );
      }

      effectiveKnown[change.entityUid]=true;
      effectiveDeleted[change.entityUid]=change.operation=='delete';
      effectiveVectors[change.entityUid]=_mergeResultVector(change);
      accepted.add(change);
    }
    return accepted;
  }

  String _applyRow(SyncChangeEnvelope change){
    final policy=moneyCalendarSyncEntityPolicies[change.entityType]!;
    final state=_entityState(change.entityUid);

    if(change.operation=='delete'){
      if(state==null){
        throw StateError(
          'Cannot delete unknown entity UID ${change.entityUid}.',
        );
      }
      store.db.execute(
        'DELETE FROM ${_quoteIdentifier(policy.table)} '
        'WHERE ${_quoteIdentifier(policy.keyColumn)}=?',
        [state.localKey],
      );
      return state.localKey;
    }

    final values=_localPayload(change);
    if(state==null||state.deleted){
      if(policy.keyColumn!='id'){
        if(!values.containsKey(policy.keyColumn)){
          throw FormatException(
            'Incoming ${change.entityType} insert is missing '
            '${policy.keyColumn}.',
          );
        }
      }else{
        values.remove(policy.keyColumn);
      }
      final columns=values.keys.toList(growable:false);
      if(columns.isEmpty){
        throw FormatException(
          'Incoming ${change.entityType} insert has no fields.',
        );
      }
      final sql='INSERT INTO ${_quoteIdentifier(policy.table)} '
          '(${columns.map(_quoteIdentifier).join(',')}) VALUES '
          '(${List<String>.filled(columns.length,'?').join(',')})';
      store.db.execute(sql,columns.map((field)=>values[field]).toList());
      return policy.keyColumn=='id'
          ?store.db.lastInsertRowId.toString()
          :values[policy.keyColumn].toString();
    }

    final columns=values.keys
        .where((field)=>field!=policy.keyColumn)
        .toList(growable:false);
    if(columns.isNotEmpty){
      final assignments=columns
          .map((field)=>'${_quoteIdentifier(field)}=?')
          .join(',');
      store.db.execute(
        'UPDATE ${_quoteIdentifier(policy.table)} SET $assignments '
        'WHERE ${_quoteIdentifier(policy.keyColumn)}=?',
        <Object?>[
          ...columns.map((field)=>values[field]),
          state.localKey,
        ],
      );
    }
    return state.localKey;
  }

  void _storeAppliedChange(
    SyncChangeEnvelope change,
    String localKey,
    Map<String,Object?>? localPayload,
  ){
    final now=DateTime.now().toUtc().toIso8601String();
    final deleted=change.operation=='delete'?1:0;
    final existing=_entityState(change.entityUid);
    if(existing==null){
      store.db.execute('''
        INSERT INTO sync_metadata(
          entity_type,local_key,uid,created_at,updated_at,revision,deleted,
          last_actor_id,last_actor_sequence
        ) VALUES(?,?,?,?,?,?,?,?,?)
      ''',[
        change.entityType,localKey,change.entityUid,now,now,
        change.entityRevision,deleted,change.originActorId,
        change.actorSequence,
      ]);
    }else{
      store.db.execute('''
        UPDATE sync_metadata SET
          entity_type=?,local_key=?,updated_at=?,revision=?,deleted=?,
          last_actor_id=?,last_actor_sequence=?
        WHERE uid=?
      ''',[
        change.entityType,localKey,now,change.entityRevision,deleted,
        change.originActorId,change.actorSequence,change.entityUid,
      ]);
    }

    final resultVector=_mergeResultVector(change);
    for(final entry in resultVector.entries){
      store.db.execute('''
        INSERT INTO sync_entity_versions(
          entity_uid,actor_id,actor_sequence
        ) VALUES(?,?,?)
        ON CONFLICT(entity_uid,actor_id) DO UPDATE SET
          actor_sequence=MAX(actor_sequence,excluded.actor_sequence)
      ''',[change.entityUid,entry.key,entry.value]);
    }

    store.db.execute('''
      INSERT INTO sync_change_journal(
        change_uid,group_uid,entity_type,entity_uid,local_key,operation,
        origin_actor_id,actor_sequence,base_revision,entity_revision,
        base_vector_json,payload_version,payload_json,created_at
      ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)
    ''',[
      change.changeUid,change.groupUid,change.entityType,change.entityUid,
      localKey,change.operation,change.originActorId,change.actorSequence,
      change.baseRevision,change.entityRevision,jsonEncode(change.baseVector),
      change.payloadVersion,
      localPayload==null?null:jsonEncode(localPayload),
      now,
    ]);

    store.db.execute('''
      INSERT INTO sync_received_changes(
        change_uid,origin_actor_id,actor_sequence,group_uid,applied_at
      ) VALUES(?,?,?,?,?)
    ''',[
      change.changeUid,change.originActorId,change.actorSequence,
      change.groupUid,now,
    ]);
  }

  Future<SyncApplyResult> applyBatch(
    SyncBatch batch, {
    Future<void> Function(LocalDatabase store)? createSafetyBackup,
  }) async {
    final sender=_normalizeActor(batch.senderActorId);
    _requireTrustedPeer(sender);
    store.db.execute(
      'UPDATE sync_peers SET last_attempt_at=?,last_error=NULL '
      'WHERE peer_actor_id=?',
      [DateTime.now().toUtc().toIso8601String(),sender],
    );

    var duplicates=0;
    final conflicts=<SyncChangeEnvelope>[];
    late final List<SyncChangeEnvelope> accepted;
    try{
      accepted=_preflightBatch(
        batch,
        conflicts:conflicts,
        countDuplicate:()=>duplicates++,
      );
    }catch(error){
      store.db.execute(
        'UPDATE sync_peers SET last_error=? WHERE peer_actor_id=?',
        [error.toString(),sender],
      );
      rethrow;
    }

    recordPeerAcknowledgements(sender,batch.acknowledgedSequences);

    if(conflicts.isNotEmpty){
      store.db.execute('BEGIN IMMEDIATE');
      try{
        for(final conflict in conflicts){
          _recordConflict(conflict);
        }
        store.db.execute('COMMIT');
      }catch(_){
        store.db.execute('ROLLBACK');
        rethrow;
      }
      store.db.execute(
        'UPDATE sync_peers SET last_error=? WHERE peer_actor_id=?',
        ['Concurrent financial edit requires review.',sender],
      );
      return SyncApplyResult(
        appliedChanges:0,
        duplicateChanges:duplicates,
        conflictCount:conflicts.length,
        backupCreated:false,
      );
    }

    if(accepted.isEmpty){
      store.db.execute(
        'UPDATE sync_peers SET last_success_at=?,last_error=NULL '
        'WHERE peer_actor_id=?',
        [DateTime.now().toUtc().toIso8601String(),sender],
      );
      return SyncApplyResult(
        appliedChanges:0,
        duplicateChanges:duplicates,
        conflictCount:0,
        backupCreated:false,
      );
    }

    final backup=createSafetyBackup ??
        (LocalDatabase live) async {
          await BackupService.createSafetyBackup(
            live,
            reason:'before-sync',
          );
        };
    try{
      await backup(store);
    }catch(error){
      store.db.execute(
        'UPDATE sync_peers SET last_error=? WHERE peer_actor_id=?',
        [error.toString(),sender],
      );
      rethrow;
    }

    store.db.execute('BEGIN IMMEDIATE');
    try{
      store.db.execute(
        'INSERT INTO sync_apply_context(id,origin_actor_id,group_uid) '
        'VALUES(1,?,?)',
        [sender,accepted.first.groupUid],
      );
      for(final change in accepted){
        final localKey=_applyRow(change);
        final statePayload=change.operation=='delete'
            ?null
            :_currentLocalPayload(change.entityType,localKey);
        _storeAppliedChange(change,localKey,statePayload);
      }
      store.db.execute('DELETE FROM sync_apply_context WHERE id=1');

      final integrity=store.verifyIntegrity();
      if(integrity!='ok'){
        throw StateError(
          'Incoming sync batch failed database verification: $integrity',
        );
      }
      store.db.execute('COMMIT');
      store.refreshFinancialSnapshot();
    }catch(error){
      store.db.execute('ROLLBACK');
      store.db.execute(
        'UPDATE sync_peers SET last_error=? WHERE peer_actor_id=?',
        [error.toString(),sender],
      );
      rethrow;
    }

    final senderSequences=accepted
        .where((change)=>change.originActorId==sender)
        .map((change)=>change.actorSequence);
    final lastSenderSequence=senderSequences.isEmpty
        ?null
        :senderSequences.reduce((a,b)=>a>b?a:b);
    store.db.execute(
      'UPDATE sync_peers SET last_success_at=?,last_error=NULL,'
      'last_received_sequence=MAX(last_received_sequence,?) '
      'WHERE peer_actor_id=?',
      [
        DateTime.now().toUtc().toIso8601String(),
        lastSenderSequence??0,
        sender,
      ],
    );

    return SyncApplyResult(
      appliedChanges:accepted.length,
      duplicateChanges:duplicates,
      conflictCount:0,
      backupCreated:true,
    );
  }

  int purgeAcknowledgedTombstones(){
    final tombstones=store.db.select('''
      SELECT m.uid,m.entity_type,m.local_key,
             j.origin_actor_id,j.actor_sequence
      FROM sync_metadata m
      JOIN sync_change_journal j ON j.id=(
        SELECT MAX(j2.id) FROM sync_change_journal j2
        WHERE j2.entity_uid=m.uid
      )
      WHERE m.deleted=1 AND j.operation='delete'
    ''');
    final peers=store.db.select(
      'SELECT peer_actor_id FROM sync_peers',
    ).map((row)=>row['peer_actor_id'] as String).toList(growable:false);
    // Without a full-snapshot re-pair protocol, retain tombstones when this
    // installation has no peer history. Forgotten peers also block deletion
    // until their acknowledgement exists.
    if(peers.isEmpty)return 0;
    final purge=<String>[];
    for(final row in tombstones){
      final uid=row['uid'] as String;
      final origin=row['origin_actor_id'] as String;
      final sequence=row['actor_sequence'] as int;
      var acknowledged=true;
      for(final peer in peers){
        if(peer==origin)continue;
        final ack=store.db.select(
          'SELECT actor_sequence FROM sync_peer_acknowledgements '
          'WHERE peer_actor_id=? AND origin_actor_id=?',
          [peer,origin],
        );
        if(ack.isEmpty||(ack.single['actor_sequence'] as int)<sequence){
          acknowledged=false;
          break;
        }
      }
      if(acknowledged)purge.add(uid);
    }
    if(purge.isEmpty)return 0;

    store.db.execute('BEGIN IMMEDIATE');
    try{
      for(final uid in purge){
        store.db.execute(
          'DELETE FROM sync_entity_versions WHERE entity_uid=?',[uid],
        );
        store.db.execute(
          'DELETE FROM sync_change_journal WHERE entity_uid=?',[uid],
        );
        store.db.execute(
          'DELETE FROM sync_metadata WHERE uid=?',[uid],
        );
      }
      store.db.execute('COMMIT');
    }catch(_){
      store.db.execute('ROLLBACK');
      rethrow;
    }
    return purge.length;
  }
}

import 'dart:convert';

import '../app/app_metadata.dart';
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
    final trusted=store.db.select(
      'SELECT peer_actor_id FROM sync_peers WHERE trusted=1',
    ).map((row)=>row['peer_actor_id'] as String).toList(growable:false);
    final purge=<String>[];
    for(final row in tombstones){
      final uid=row['uid'] as String;
      final origin=row['origin_actor_id'] as String;
      final sequence=row['actor_sequence'] as int;
      var acknowledged=true;
      for(final peer in trusted){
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

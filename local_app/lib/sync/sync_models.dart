import 'dart:convert';

const int moneyCalendarSyncProtocolVersion=1;
const int moneyCalendarSyncPolicyVersion=1;

const Set<String> moneyCalendarRequiredSyncCapabilities=<String>{
  'uid-relations-v1',
  'causal-vectors-v1',
  'atomic-groups-v1',
  'idempotent-replay-v1',
  'conflict-store-v1',
};

class SyncCapabilities {
  final int protocolVersion;
  final int policyVersion;
  final int databaseSchemaVersion;
  final Set<String> features;

  const SyncCapabilities({
    required this.protocolVersion,
    required this.policyVersion,
    required this.databaseSchemaVersion,
    required this.features,
  });

  Map<String,Object?> toJson()=> <String,Object?>{
    'protocol_version':protocolVersion,
    'policy_version':policyVersion,
    'database_schema_version':databaseSchemaVersion,
    'features':features.toList()..sort(),
  };

  factory SyncCapabilities.fromJson(Map<String,Object?> json)=>SyncCapabilities(
    protocolVersion:json['protocol_version'] as int,
    policyVersion:json['policy_version'] as int,
    databaseSchemaVersion:json['database_schema_version'] as int,
    features:Set<String>.from(json['features'] as List),
  );
}

class SyncChangeEnvelope {
  final String changeUid;
  final String groupUid;
  final String entityType;
  final String entityUid;
  final String operation;
  final String originActorId;
  final int actorSequence;
  final int baseRevision;
  final int entityRevision;
  final Map<String,int> baseVector;
  final int payloadVersion;
  final Map<String,Object?>? payload;

  const SyncChangeEnvelope({
    required this.changeUid,
    required this.groupUid,
    required this.entityType,
    required this.entityUid,
    required this.operation,
    required this.originActorId,
    required this.actorSequence,
    required this.baseRevision,
    required this.entityRevision,
    required this.baseVector,
    required this.payloadVersion,
    required this.payload,
  });

  Map<String,Object?> toJson()=> <String,Object?>{
    'change_uid':changeUid,
    'group_uid':groupUid,
    'entity_type':entityType,
    'entity_uid':entityUid,
    'operation':operation,
    'origin_actor_id':originActorId,
    'actor_sequence':actorSequence,
    'base_revision':baseRevision,
    'entity_revision':entityRevision,
    'base_vector':baseVector,
    'payload_version':payloadVersion,
    'payload':payload,
  };

  factory SyncChangeEnvelope.fromJson(Map<String,Object?> json){
    final rawVector=(json['base_vector'] as Map?)??const <String,Object?>{};
    return SyncChangeEnvelope(
      changeUid:json['change_uid'] as String,
      groupUid:json['group_uid'] as String,
      entityType:json['entity_type'] as String,
      entityUid:json['entity_uid'] as String,
      operation:json['operation'] as String,
      originActorId:json['origin_actor_id'] as String,
      actorSequence:json['actor_sequence'] as int,
      baseRevision:json['base_revision'] as int,
      entityRevision:json['entity_revision'] as int,
      baseVector:<String,int>{
        for(final entry in rawVector.entries)
          entry.key.toString():(entry.value as num).toInt(),
      },
      payloadVersion:json['payload_version'] as int,
      payload:json['payload']==null
          ?null
          :Map<String,Object?>.from(json['payload'] as Map),
    );
  }

  String encode()=>jsonEncode(toJson());
}

class SyncBatch {
  final SyncCapabilities capabilities;
  final String senderActorId;
  final Map<String,int> acknowledgedSequences;
  final List<SyncChangeEnvelope> changes;

  const SyncBatch({
    required this.capabilities,
    required this.senderActorId,
    required this.acknowledgedSequences,
    required this.changes,
  });

  Map<String,Object?> toJson()=> <String,Object?>{
    'capabilities':capabilities.toJson(),
    'sender_actor_id':senderActorId,
    'acknowledged_sequences':acknowledgedSequences,
    'changes':changes.map((change)=>change.toJson()).toList(growable:false),
  };

  factory SyncBatch.fromJson(Map<String,Object?> json){
    final rawAck=(json['acknowledged_sequences'] as Map?)??const <String,Object?>{};
    return SyncBatch(
      capabilities:SyncCapabilities.fromJson(
        Map<String,Object?>.from(json['capabilities'] as Map),
      ),
      senderActorId:json['sender_actor_id'] as String,
      acknowledgedSequences:<String,int>{
        for(final entry in rawAck.entries)
          entry.key.toString():(entry.value as num).toInt(),
      },
      changes:(json['changes'] as List)
          .map((value)=>SyncChangeEnvelope.fromJson(
            Map<String,Object?>.from(value as Map),
          ))
          .toList(growable:false),
    );
  }
}

class SyncPeerStatus {
  final String actorId;
  final String displayName;
  final String identityFingerprint;
  final bool trusted;
  final DateTime pairedAt;
  final DateTime? lastAttemptAt;
  final DateTime? lastSuccessAt;
  final String? lastError;
  final int pendingChanges;

  const SyncPeerStatus({
    required this.actorId,
    required this.displayName,
    required this.identityFingerprint,
    required this.trusted,
    required this.pairedAt,
    required this.lastAttemptAt,
    required this.lastSuccessAt,
    required this.lastError,
    required this.pendingChanges,
  });
}


class SyncApplyResult {
  final int appliedChanges;
  final int duplicateChanges;
  final int conflictCount;
  final bool backupCreated;

  const SyncApplyResult({
    required this.appliedChanges,
    required this.duplicateChanges,
    required this.conflictCount,
    required this.backupCreated,
  });

  bool get hasConflicts=>conflictCount>0;
}

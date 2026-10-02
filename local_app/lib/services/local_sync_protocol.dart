import 'dart:convert';

const int localSyncProtocolVersion = 1;
const int localSyncPayloadVersion = 1;

const Set<String> localSyncAllowedEntityTypes = <String>{
  'recurring_payment',
  'payment_occurrence',
  'one_off',
  'balance_anchor',
  'balance_account',
  'balance_entry',
  'balance_reconciliation',
  'debt',
  'debt_repayment',
  'debt_payment_change',
  'debt_balance_anchor',
  'bank_holiday',
};

const Set<String> localSyncDeviceLocalDomains = <String>{
  'pin_verifier',
  'biometric_state',
  'database_key',
  'backup_location',
  'permission_state',
  'bank_connection_state',
  'bank_pending_transaction',
  'bank_sync_batch',
  'screen_privacy',
};

enum SyncVectorRelation { equal, localBefore, localAfter, concurrent }

Map<String, int> normalizedSyncVector(Object? value) {
  if (value == null) return <String, int>{};
  final source = value is String ? jsonDecode(value) : value;
  if (source is! Map) {
    throw const FormatException('Sync vector must be a map.');
  }
  final out = <String, int>{};
  for (final entry in source.entries) {
    final actor = entry.key.toString().trim().toLowerCase();
    final sequence = entry.value;
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(actor) ||
        sequence is! num ||
        sequence.toInt() < 0) {
      throw const FormatException('Sync vector contains invalid causal data.');
    }
    out[actor] = sequence.toInt();
  }
  return out;
}

SyncVectorRelation compareSyncVectors(
  Map<String, int> local,
  Map<String, int> remoteBase,
) {
  var localGreater = false;
  var remoteGreater = false;
  for (final actor in <String>{...local.keys, ...remoteBase.keys}) {
    final l = local[actor] ?? 0;
    final r = remoteBase[actor] ?? 0;
    if (l > r) localGreater = true;
    if (r > l) remoteGreater = true;
  }
  if (!localGreater && !remoteGreater) return SyncVectorRelation.equal;
  if (!localGreater && remoteGreater) return SyncVectorRelation.localBefore;
  if (localGreater && !remoteGreater) return SyncVectorRelation.localAfter;
  return SyncVectorRelation.concurrent;
}

class SyncProtocolCapabilities {
  final String appVersion;
  final int databaseSchema;
  final int protocolVersion;
  final Set<int> payloadVersions;
  final Set<String> entityTypes;

  const SyncProtocolCapabilities({
    required this.appVersion,
    required this.databaseSchema,
    this.protocolVersion = localSyncProtocolVersion,
    this.payloadVersions = const <int>{localSyncPayloadVersion},
    this.entityTypes = localSyncAllowedEntityTypes,
  });

  SyncCompatibility negotiate(SyncProtocolCapabilities peer) {
    if (protocolVersion != peer.protocolVersion) {
      return const SyncCompatibility(false, 'Sync protocol version mismatch.');
    }
    if (databaseSchema != peer.databaseSchema) {
      return const SyncCompatibility(false, 'Database schema mismatch.');
    }
    if (payloadVersions.intersection(peer.payloadVersions).isEmpty) {
      return const SyncCompatibility(false, 'No common sync payload version.');
    }
    if (!entityTypes.containsAll(peer.entityTypes) ||
        !peer.entityTypes.containsAll(entityTypes)) {
      return const SyncCompatibility(false, 'Sync entity capabilities differ.');
    }
    return const SyncCompatibility(true, null);
  }
}

class SyncCompatibility {
  final bool compatible;
  final String? reason;
  const SyncCompatibility(this.compatible, this.reason);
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
  final Map<String, int> baseVector;
  final int payloadVersion;
  final Map<String, Object?>? payload;
  final DateTime createdAt;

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
    required this.createdAt,
  });

  Map<String, int> get resultingVector => <String, int>{
    ...baseVector,
    originActorId: actorSequence,
  };

  Map<String, Object?> toMap() => <String, Object?>{
    'change_uid': changeUid,
    'group_uid': groupUid,
    'entity_type': entityType,
    'entity_uid': entityUid,
    'operation': operation,
    'origin_actor_id': originActorId,
    'actor_sequence': actorSequence,
    'base_revision': baseRevision,
    'entity_revision': entityRevision,
    'base_vector': baseVector,
    'payload_version': payloadVersion,
    'payload': payload,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  String toJson() => jsonEncode(toMap());

  factory SyncChangeEnvelope.fromMap(Map<String, Object?> map) {
    final changeUid = map['change_uid']?.toString().trim().toLowerCase() ?? '';
    final groupUid = map['group_uid']?.toString().trim().toLowerCase() ?? '';
    final entityUid = map['entity_uid']?.toString().trim().toLowerCase() ?? '';
    final actor = map['origin_actor_id']?.toString().trim().toLowerCase() ?? '';
    final entityType = map['entity_type']?.toString() ?? '';
    final operation = map['operation']?.toString() ?? '';
    final actorSequence = (map['actor_sequence'] as num?)?.toInt() ?? 0;
    final payloadVersion = (map['payload_version'] as num?)?.toInt() ?? 0;
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(changeUid) ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(groupUid) ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(entityUid) ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(actor) ||
        !localSyncAllowedEntityTypes.contains(entityType) ||
        !const <String>{'insert', 'update', 'delete'}.contains(operation) ||
        actorSequence < 1 ||
        payloadVersion != localSyncPayloadVersion) {
      throw const FormatException('Invalid sync change envelope.');
    }
    final rawPayload = map['payload'];
    Map<String, Object?>? payload;
    if (rawPayload != null) {
      if (rawPayload is! Map) {
        throw const FormatException('Sync payload must be an object.');
      }
      payload = rawPayload.map<String, Object?>(
        (key, value) => MapEntry(key.toString(), value),
      );
    }
    final createdAt = DateTime.tryParse(map['created_at']?.toString() ?? '');
    if (createdAt == null) {
      throw const FormatException('Sync change timestamp is invalid.');
    }
    return SyncChangeEnvelope(
      changeUid: changeUid,
      groupUid: groupUid,
      entityType: entityType,
      entityUid: entityUid,
      operation: operation,
      originActorId: actor,
      actorSequence: actorSequence,
      baseRevision: (map['base_revision'] as num?)?.toInt() ?? 0,
      entityRevision: (map['entity_revision'] as num?)?.toInt() ?? 0,
      baseVector: normalizedSyncVector(map['base_vector']),
      payloadVersion: payloadVersion,
      payload: payload,
      createdAt: createdAt,
    );
  }

  factory SyncChangeEnvelope.fromJson(String value) {
    final decoded = jsonDecode(value);
    if (decoded is! Map) {
      throw const FormatException('Sync change JSON must be an object.');
    }
    return SyncChangeEnvelope.fromMap(
      decoded.map<String, Object?>(
        (key, value) => MapEntry(key.toString(), value),
      ),
    );
  }
}

enum SyncBatchDisposition { applied, duplicate, conflict, dependencyMissing }

class SyncBatchApplyResult {
  final SyncBatchDisposition disposition;
  final int appliedChanges;
  final int duplicateChanges;
  final int conflictChanges;

  const SyncBatchApplyResult({
    required this.disposition,
    this.appliedChanges = 0,
    this.duplicateChanges = 0,
    this.conflictChanges = 0,
  });
}

class SyncConflictRecord {
  final int id;
  final String peerId;
  final SyncChangeEnvelope incoming;
  final Map<String, int> localVector;
  final DateTime createdAt;

  const SyncConflictRecord({
    required this.id,
    required this.peerId,
    required this.incoming,
    required this.localVector,
    required this.createdAt,
  });
}

class PairedSyncPeer {
  final String peerId;
  final String displayName;
  final String identityFingerprint;
  final bool trusted;
  final DateTime? lastSuccessfulSyncAt;
  final DateTime? lastAttemptedSyncAt;
  final String? lastError;

  const PairedSyncPeer({
    required this.peerId,
    required this.displayName,
    required this.identityFingerprint,
    required this.trusted,
    this.lastSuccessfulSyncAt,
    this.lastAttemptedSyncAt,
    this.lastError,
  });
}

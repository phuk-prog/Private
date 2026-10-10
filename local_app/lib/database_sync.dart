part of 'database.dart';

/// Same-Wi-Fi device sync: change capture, peers, conflicts and incoming batches.
extension LocalDatabaseSync on LocalDatabase {
  void _beginSyncWriteGroup() {
    final groupUid = _newSyncActorId();
    db.execute(
      'INSERT INTO sync_write_context(id,group_uid) VALUES(1,?) '
      'ON CONFLICT(id) DO UPDATE SET group_uid=excluded.group_uid',
      [groupUid],
    );
  }

  void _endSyncWriteGroup() {
    db.execute('DELETE FROM sync_write_context WHERE id=1');
  }

  String? _syncUidForLocalKey(String entityType, Object? localKey) {
    if (localKey == null) return null;
    final rows = db.select(
      'SELECT uid FROM sync_metadata WHERE entity_type=? AND local_key=?',
      [entityType, localKey.toString()],
    );
    return rows.isEmpty ? null : rows.single['uid']?.toString();
  }

  String? _syncLocalKeyForUid(String entityType, String uid) {
    final rows = db.select(
      'SELECT local_key FROM sync_metadata '
      'WHERE entity_type=? AND uid=? AND deleted=0',
      [entityType, uid],
    );
    return rows.isEmpty ? null : rows.single['local_key']?.toString();
  }

  Map<String, int> _syncVectorForUid(String uid) {
    return <String, int>{
      for (final row in db.select(
        'SELECT actor_id,actor_sequence FROM sync_entity_versions '
        'WHERE entity_uid=?',
        [uid],
      ))
        row['actor_id'].toString(): (row['actor_sequence'] as int?) ?? 0,
    };
  }

  Map<String, Object?> _wirePayload(String entityType, String? payloadJson) {
    if (payloadJson == null || payloadJson.trim().isEmpty) {
      return <String, Object?>{};
    }
    final decoded = jsonDecode(payloadJson);
    if (decoded is! Map) {
      throw const FormatException('Sync journal payload is not an object.');
    }
    final payload = decoded.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value),
    );
    for (final relationship
        in (LocalDatabase._syncRelationships[entityType] ??
                const <String, String>{})
            .entries) {
      final localValue = payload.remove(relationship.key);
      if (localValue == null) continue;
      final uid = _syncUidForLocalKey(relationship.value, localValue);
      if (uid == null) {
        throw StateError(
          'Sync relationship ${relationship.key} has no stable UID.',
        );
      }
      payload['${relationship.key}_uid'] = uid;
    }
    return payload;
  }

  Map<String, Object?> _localPayload(SyncChangeEnvelope change) {
    final payload = <String, Object?>{...?change.payload};
    for (final relationship
        in (LocalDatabase._syncRelationships[change.entityType] ??
                const <String, String>{})
            .entries) {
      if (payload.containsKey(relationship.key)) {
        throw FormatException(
          'Wire payload must encode ${relationship.key} by UID.',
        );
      }
      final wireKey = '${relationship.key}_uid';
      final uid = payload.remove(wireKey);
      if (uid == null) continue;
      final localKey = _syncLocalKeyForUid(relationship.value, uid.toString());
      if (localKey == null) {
        throw StateError('Missing sync parent ${relationship.value}:$uid');
      }
      payload[relationship.key] = int.tryParse(localKey) ?? localKey;
    }
    return payload;
  }

  List<SyncChangeEnvelope> outgoingSyncChanges({
    int afterJournalId = 0,
    int limit = 500,
  }) {
    if (limit < 1 || limit > 5000) {
      throw const FormatException('Sync change limit is out of range.');
    }
    return db
        .select(
          'SELECT id,change_uid,group_uid,entity_type,entity_uid,operation,'
          'origin_actor_id,actor_sequence,base_revision,entity_revision,'
          'base_vector_json,payload_version,payload_json,created_at '
          'FROM sync_change_journal WHERE id>? ORDER BY id LIMIT ?',
          [afterJournalId, limit],
        )
        .map(
          (row) => SyncChangeEnvelope(
            changeUid: row['change_uid'].toString(),
            groupUid: row['group_uid'].toString(),
            entityType: row['entity_type'].toString(),
            entityUid: row['entity_uid'].toString(),
            operation: row['operation'].toString(),
            originActorId: row['origin_actor_id'].toString(),
            actorSequence: (row['actor_sequence'] as int?) ?? 0,
            baseRevision: (row['base_revision'] as int?) ?? 0,
            entityRevision: (row['entity_revision'] as int?) ?? 0,
            baseVector: normalizedSyncVector(row['base_vector_json']),
            payloadVersion: (row['payload_version'] as int?) ?? 0,
            payload: _wirePayload(
              row['entity_type'].toString(),
              row['payload_json']?.toString(),
            ),
            createdAt:
                DateTime.tryParse(row['created_at'].toString())?.toUtc() ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          ),
        )
        .toList(growable: false);
  }

  void trustSyncPeer({
    required String peerId,
    required String displayName,
    required String identityFingerprint,
  }) {
    final normalized = _validateSyncActorId(peerId);
    if (displayName.trim().isEmpty || identityFingerprint.trim().isEmpty) {
      throw const FormatException('Trusted sync peer identity is incomplete.');
    }
    db.execute(
      'INSERT INTO sync_peers('
      'peer_id,display_name,identity_fingerprint,trusted'
      ') VALUES(?,?,?,1) '
      'ON CONFLICT(peer_id) DO UPDATE SET '
      'display_name=excluded.display_name,'
      'identity_fingerprint=excluded.identity_fingerprint,trusted=1',
      [
        normalized,
        displayName.trim(),
        identityFingerprint.trim().toLowerCase(),
      ],
    );
  }

  void forgetSyncPeer(String peerId) {
    db.execute('UPDATE sync_peers SET trusted=0 WHERE peer_id=?', [
      _validateSyncActorId(peerId),
    ]);
  }

  List<PairedSyncPeer> syncPeers() => db
      .select(
        'SELECT peer_id,display_name,identity_fingerprint,trusted,'
        'last_successful_sync_at,last_attempted_sync_at,last_error '
        'FROM sync_peers ORDER BY display_name,peer_id',
      )
      .map(
        (row) => PairedSyncPeer(
          peerId: row['peer_id'].toString(),
          displayName: row['display_name'].toString(),
          identityFingerprint: row['identity_fingerprint'].toString(),
          trusted: ((row['trusted'] as int?) ?? 0) == 1,
          lastSuccessfulSyncAt: _parseTimestamp(row['last_successful_sync_at']),
          lastAttemptedSyncAt: _parseTimestamp(row['last_attempted_sync_at']),
          lastError: row['last_error']?.toString(),
        ),
      )
      .toList(growable: false);

  bool _syncPeerTrusted(String peerId) {
    final rows = db.select('SELECT trusted FROM sync_peers WHERE peer_id=?', [
      peerId,
    ]);
    return rows.isNotEmpty && ((rows.single['trusted'] as int?) ?? 0) == 1;
  }

  void recordPeerAcknowledgement(
    String peerId,
    String actorId,
    int actorSequence,
  ) {
    final peer = _validateSyncActorId(peerId);
    final actor = _validateSyncActorId(actorId);
    if (!_syncPeerTrusted(peer) || actorSequence < 0) {
      throw const FormatException('Invalid sync acknowledgement.');
    }
    db.execute(
      'INSERT INTO sync_peer_acknowledgements('
      'peer_id,actor_id,actor_sequence,updated_at'
      ') VALUES(?,?,?,?) '
      'ON CONFLICT(peer_id,actor_id) DO UPDATE SET '
      'actor_sequence=MAX(sync_peer_acknowledgements.actor_sequence,'
      'excluded.actor_sequence),updated_at=excluded.updated_at',
      [peer, actor, actorSequence, DateTime.now().toUtc().toIso8601String()],
    );
  }

  int purgeAcknowledgedSyncTombstones() {
    final peers = db
        .select('SELECT peer_id FROM sync_peers WHERE trusted=1')
        .map((row) => row['peer_id'].toString())
        .toList();
    if (peers.isEmpty) return 0;

    var purged = 0;
    final tombstones = db.select(
      'SELECT m.uid,m.entity_type,m.local_key,j.origin_actor_id,'
      'j.actor_sequence FROM sync_metadata m '
      'JOIN sync_change_journal j ON j.entity_uid=m.uid '
      'AND j.entity_revision=m.revision '
      "WHERE m.deleted=1 AND j.operation='delete'",
    );
    for (final row in tombstones) {
      final actor = row['origin_actor_id'].toString();
      final sequence = (row['actor_sequence'] as int?) ?? 0;
      final allAcked = peers.every((peer) {
        final ack = db.select(
          'SELECT actor_sequence FROM sync_peer_acknowledgements '
          'WHERE peer_id=? AND actor_id=?',
          [peer, actor],
        );
        return ack.isNotEmpty &&
            ((ack.single['actor_sequence'] as int?) ?? -1) >= sequence;
      });
      if (!allAcked) continue;
      final uid = row['uid'].toString();
      db.execute('DELETE FROM sync_entity_versions WHERE entity_uid=?', [uid]);
      db.execute('DELETE FROM sync_metadata WHERE uid=?', [uid]);
      purged++;
    }
    return purged;
  }

  void _storeSyncConflict(
    String peerId,
    SyncChangeEnvelope change,
    Map<String, int> localVector,
  ) {
    db.execute(
      'INSERT INTO sync_conflicts('
      'peer_id,change_uid,group_uid,entity_type,entity_uid,envelope_json,'
      'local_vector_json,status,created_at'
      ") VALUES(?,?,?,?,?,?,?,'unresolved',?) "
      'ON CONFLICT(change_uid) DO NOTHING',
      [
        peerId,
        change.changeUid,
        change.groupUid,
        change.entityType,
        change.entityUid,
        change.toJson(),
        jsonEncode(localVector),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }

  List<SyncConflictRecord> unresolvedSyncConflicts() => db
      .select(
        "SELECT id,peer_id,envelope_json,local_vector_json,created_at "
        "FROM sync_conflicts WHERE status='unresolved' ORDER BY id",
      )
      .map(
        (row) => SyncConflictRecord(
          id: row['id'] as int,
          peerId: row['peer_id'].toString(),
          incoming: SyncChangeEnvelope.fromJson(
            row['envelope_json'].toString(),
          ),
          localVector: normalizedSyncVector(row['local_vector_json']),
          createdAt:
              DateTime.tryParse(row['created_at'].toString())?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        ),
      )
      .toList(growable: false);

  void resolveSyncConflictKeepingLocal(int conflictId) {
    final rows = db.select(
      "SELECT peer_id,change_uid FROM sync_conflicts "
      "WHERE id=? AND status='unresolved'",
      [conflictId],
    );
    if (rows.isEmpty) throw StateError('Sync conflict no longer exists.');
    final row = rows.single;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(
        "UPDATE sync_conflicts SET status='resolved_local' WHERE id=?",
        [conflictId],
      );
      db.execute(
        'INSERT OR REPLACE INTO sync_incoming_receipts('
        'change_uid,peer_id,disposition,received_at'
        ") VALUES(?,?,'kept_local',?)",
        [
          row['change_uid'],
          row['peer_id'],
          DateTime.now().toUtc().toIso8601String(),
        ],
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  Map<String, Object?> _metadataByUid(String uid) {
    final rows = db.select(
      'SELECT entity_type,local_key,revision,deleted FROM sync_metadata '
      'WHERE uid=?',
      [uid],
    );
    return rows.isEmpty
        ? <String, Object?>{}
        : Map<String, Object?>.from(rows.single);
  }

  void _mergeIncomingVector(String entityUid, Map<String, int> vector) {
    for (final entry in vector.entries) {
      db.execute(
        'INSERT INTO sync_entity_versions(entity_uid,actor_id,actor_sequence) '
        'VALUES(?,?,?) ON CONFLICT(entity_uid,actor_id) DO UPDATE SET '
        'actor_sequence=MAX(sync_entity_versions.actor_sequence,'
        'excluded.actor_sequence)',
        [entityUid, entry.key, entry.value],
      );
    }
  }

  void _applyIncomingChange(String peerId, SyncChangeEnvelope change) {
    final table = LocalDatabase._syncTables[change.entityType];
    final keyColumn = LocalDatabase._syncKeyColumns[change.entityType];
    if (table == null || keyColumn == null) {
      throw const FormatException('Unsupported sync entity.');
    }

    final metadata = _metadataByUid(change.entityUid);
    String? localKey = metadata['local_key']?.toString();
    Map<String, Object?> localPayload = _localPayload(change);
    final columns = db
        .select('PRAGMA table_info("${table.replaceAll('"', '""')}")')
        .map((row) => row['name'].toString())
        .toSet();
    if (localPayload.keys.any((key) => !columns.contains(key))) {
      throw const FormatException('Sync payload contains unknown columns.');
    }

    if (change.operation == 'delete') {
      if (localKey != null && !localKey.startsWith('remote:')) {
        db.execute('DELETE FROM $table WHERE $keyColumn=?', [
          int.tryParse(localKey) ?? localKey,
        ]);
      }
      localKey ??= 'remote:${change.entityUid}';
    } else {
      if (change.entityType == 'bank_holiday') {
        final key = localPayload[keyColumn]?.toString();
        if (key == null || key.isEmpty) {
          throw const FormatException('Bank-holiday sync payload has no date.');
        }
        localKey = key;
      } else if (localKey != null && !localKey.startsWith('remote:')) {
        localPayload[keyColumn] = int.tryParse(localKey) ?? localKey;
      } else {
        localPayload.remove(keyColumn);
      }

      final insertColumns = localPayload.keys.toList(growable: false);
      if (insertColumns.isEmpty) {
        throw const FormatException('Sync payload is empty.');
      }
      final placeholders = List.filled(insertColumns.length, '?').join(',');
      final values = insertColumns
          .map((column) => localPayload[column])
          .toList();
      if (localPayload.containsKey(keyColumn)) {
        final updates = insertColumns
            .where((column) => column != keyColumn)
            .map((column) => '$column=excluded.$column')
            .join(',');
        db.execute(
          'INSERT INTO $table(${insertColumns.join(',')}) '
          'VALUES($placeholders) ON CONFLICT($keyColumn) DO UPDATE SET $updates',
          values,
        );
      } else {
        db.execute(
          'INSERT INTO $table(${insertColumns.join(',')}) VALUES($placeholders)',
          values,
        );
        localKey = db.lastInsertRowId.toString();
      }
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final previousRevision = (metadata['revision'] as int?) ?? 0;
    final nextRevision = max(previousRevision + 1, change.entityRevision);
    final existingUid = db.select('SELECT uid FROM sync_metadata WHERE uid=?', [
      change.entityUid,
    ]);
    if (existingUid.isNotEmpty) {
      db.execute(
        'UPDATE sync_metadata SET entity_type=?,local_key=?,updated_at=?,'
        'revision=?,deleted=?,last_actor_id=?,last_actor_sequence=? '
        'WHERE uid=?',
        [
          change.entityType,
          localKey,
          now,
          nextRevision,
          change.operation == 'delete' ? 1 : 0,
          change.originActorId,
          change.actorSequence,
          change.entityUid,
        ],
      );
    } else {
      db.execute(
        'INSERT INTO sync_metadata('
        'entity_type,local_key,uid,created_at,updated_at,revision,deleted,'
        'last_actor_id,last_actor_sequence'
        ') VALUES(?,?,?,?,?,?,?,?,?)',
        [
          change.entityType,
          localKey,
          change.entityUid,
          now,
          now,
          nextRevision,
          change.operation == 'delete' ? 1 : 0,
          change.originActorId,
          change.actorSequence,
        ],
      );
    }

    final storedPayload = change.operation == 'delete'
        ? change.payload
        : localPayload;
    db.execute(
      'INSERT INTO sync_change_journal('
      'change_uid,group_uid,entity_type,entity_uid,local_key,operation,'
      'origin_actor_id,actor_sequence,base_revision,entity_revision,'
      'base_vector_json,payload_version,payload_json,created_at'
      ') VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        change.changeUid,
        change.groupUid,
        change.entityType,
        change.entityUid,
        localKey,
        change.operation,
        change.originActorId,
        change.actorSequence,
        change.baseRevision,
        change.entityRevision,
        jsonEncode(change.baseVector),
        change.payloadVersion,
        storedPayload == null ? null : jsonEncode(storedPayload),
        change.createdAt.toUtc().toIso8601String(),
      ],
    );
    _mergeIncomingVector(change.entityUid, change.resultingVector);
    db.execute(
      'INSERT INTO sync_incoming_receipts('
      'change_uid,peer_id,disposition,received_at'
      ") VALUES(?,?,'applied',?)",
      [change.changeUid, peerId, now],
    );
  }

  SyncBatchApplyResult applyIncomingSyncBatch(
    String peerId,
    List<SyncChangeEnvelope> changes, {
    bool forceConflicts = false,
  }) {
    final peer = _validateSyncActorId(peerId);
    if (!_syncPeerTrusted(peer)) {
      throw const FormatException('Incoming sync peer is not trusted.');
    }
    if (changes.isEmpty) {
      return const SyncBatchApplyResult(
        disposition: SyncBatchDisposition.duplicate,
      );
    }
    final group = changes.first.groupUid;
    if (changes.any((change) => change.groupUid != group)) {
      throw const FormatException(
        'Incoming sync batch must contain one atomic change group.',
      );
    }

    final pending = <SyncChangeEnvelope>[];
    var duplicates = 0;
    var conflicts = 0;
    var dependencyMissing = false;

    for (final change in changes) {
      if (!localSyncAllowedEntityTypes.contains(change.entityType)) {
        throw const FormatException('Incoming sync entity is not allowlisted.');
      }
      final receipt = db.select(
        'SELECT disposition FROM sync_incoming_receipts WHERE change_uid=?',
        [change.changeUid],
      );
      if (receipt.isNotEmpty) {
        duplicates++;
        continue;
      }
      final localVector = _syncVectorForUid(change.entityUid);
      final relation = compareSyncVectors(localVector, change.baseVector);
      if (!forceConflicts && relation == SyncVectorRelation.localBefore) {
        dependencyMissing = true;
        continue;
      }
      if (!forceConflicts &&
          (relation == SyncVectorRelation.localAfter ||
              relation == SyncVectorRelation.concurrent)) {
        _storeSyncConflict(peer, change, localVector);
        conflicts++;
        continue;
      }
      pending.add(change);
    }

    db.execute(
      'UPDATE sync_peers SET last_attempted_sync_at=?,last_error=? '
      'WHERE peer_id=?',
      [
        DateTime.now().toUtc().toIso8601String(),
        dependencyMissing
            ? 'dependency_missing'
            : conflicts > 0
            ? 'conflict'
            : null,
        peer,
      ],
    );

    if (conflicts > 0) {
      return SyncBatchApplyResult(
        disposition: SyncBatchDisposition.conflict,
        duplicateChanges: duplicates,
        conflictChanges: conflicts,
      );
    }
    if (dependencyMissing) {
      return SyncBatchApplyResult(
        disposition: SyncBatchDisposition.dependencyMissing,
        duplicateChanges: duplicates,
      );
    }
    if (pending.isEmpty) {
      return SyncBatchApplyResult(
        disposition: SyncBatchDisposition.duplicate,
        duplicateChanges: duplicates,
      );
    }

    final previousSnapshot = _financialSnapshot;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('INSERT OR REPLACE INTO sync_apply_context(id) VALUES(1)');
      for (final change in pending) {
        _applyIncomingChange(peer, change);
      }
      db.execute('DELETE FROM sync_apply_context');
      final health = verifyIntegrity();
      if (health != 'ok') {
        throw StateError('Incoming sync validation failed: $health');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      db.execute(
        'UPDATE sync_peers SET last_successful_sync_at=?,last_error=NULL '
        'WHERE peer_id=?',
        [now, peer],
      );
      db.execute('COMMIT');
      _invalidateFinancialSnapshot();
      return SyncBatchApplyResult(
        disposition: SyncBatchDisposition.applied,
        appliedChanges: pending.length,
        duplicateChanges: duplicates,
      );
    } catch (_) {
      db.execute('ROLLBACK');
      _financialSnapshot = previousSnapshot;
      rethrow;
    }
  }

  SyncBatchApplyResult resolveSyncConflictUsingRemote(int conflictId) {
    final rows = db.select(
      "SELECT peer_id,envelope_json FROM sync_conflicts "
      "WHERE id=? AND status='unresolved'",
      [conflictId],
    );
    if (rows.isEmpty) throw StateError('Sync conflict no longer exists.');
    final row = rows.single;
    final result = applyIncomingSyncBatch(
      row['peer_id'].toString(),
      <SyncChangeEnvelope>[
        SyncChangeEnvelope.fromJson(row['envelope_json'].toString()),
      ],
      forceConflicts: true,
    );
    db.execute(
      "UPDATE sync_conflicts SET status='resolved_remote' WHERE id=?",
      [conflictId],
    );
    return result;
  }
}

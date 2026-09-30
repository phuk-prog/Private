import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/services/local_sync_protocol.dart';

void main() {
  test('causal vectors distinguish equal sequential and concurrent state', () {
    const a = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const b = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    expect(
      compareSyncVectors(<String, int>{a: 1}, <String, int>{a: 1}),
      SyncVectorRelation.equal,
    );
    expect(
      compareSyncVectors(<String, int>{a: 1}, <String, int>{a: 2}),
      SyncVectorRelation.localBefore,
    );
    expect(
      compareSyncVectors(<String, int>{a: 2}, <String, int>{a: 1}),
      SyncVectorRelation.localAfter,
    );
    expect(
      compareSyncVectors(<String, int>{a: 2}, <String, int>{a: 1, b: 1}),
      SyncVectorRelation.concurrent,
    );
  });

  test(
    'capability negotiation fails closed on protocol or schema mismatch',
    () {
      const current = SyncProtocolCapabilities(
        appVersion: '0.0.6',
        databaseSchema: 9,
      );
      expect(
        current
            .negotiate(
              const SyncProtocolCapabilities(
                appVersion: '0.0.6',
                databaseSchema: 10,
              ),
            )
            .compatible,
        false,
      );
      expect(
        current
            .negotiate(
              const SyncProtocolCapabilities(
                appVersion: '0.0.6',
                databaseSchema: 9,
                protocolVersion: 2,
              ),
            )
            .compatible,
        false,
      );
    },
  );

  test('wire envelope round trips only allowlisted typed sync data', () {
    const actor = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final change = SyncChangeEnvelope(
      changeUid: '11111111111111111111111111111111',
      groupUid: '22222222222222222222222222222222',
      entityType: 'one_off',
      entityUid: '33333333333333333333333333333333',
      operation: 'insert',
      originActorId: actor,
      actorSequence: 1,
      baseRevision: 0,
      entityRevision: 1,
      baseVector: const <String, int>{},
      payloadVersion: 1,
      payload: const <String, Object?>{
        'name': 'Synthetic',
        'amount_cents': -100,
      },
      createdAt: DateTime.utc(2026, 9, 30),
    );
    final decoded = SyncChangeEnvelope.fromJson(change.toJson());
    expect(decoded.entityType, 'one_off');
    expect(decoded.resultingVector, <String, int>{actor: 1});
    expect(
      () => SyncChangeEnvelope.fromMap(<String, Object?>{
        ...change.toMap(),
        'entity_type': 'pin_verifier',
      }),
      throwsA(isA<FormatException>()),
    );
  });
}

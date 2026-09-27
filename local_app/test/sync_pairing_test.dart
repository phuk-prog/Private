import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/sync/sync_pairing.dart';

void main(){
  const actorA='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const actorB='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  late SyncIdentityKeyPair identityA;
  late SyncIdentityKeyPair identityB;

  setUp(()async{
    identityA=await SyncIdentityKeyPair.fromSeed(
      List<int>.generate(32,(index)=>index+1),
    );
    identityB=await SyncIdentityKeyPair.fromSeed(
      List<int>.generate(32,(index)=>200-index),
    );
  });

  test('pairing mutually authenticates both persistent device identities', ()async{
    final now=DateTime.utc(2026,9,27,10);
    final host=await SyncPairingHostSession.create(
      actorId:actorA,
      displayName:'Phone A',
      identity:identityA,
      now:now,
      randomBytes:(length)=>List<int>.generate(
        length,
        (index)=>(length+index)%256,
      ),
    );
    final join=await SyncPairingJoinSession.create(
      encodedInvite:host.invite.encode(),
      actorId:actorB,
      displayName:'Phone B',
      identity:identityB,
      now:now.add(const Duration(seconds:5)),
      randomBytes:(length)=>List<int>.generate(
        length,
        (index)=>(80+index)%256,
      ),
    );

    final accepted=await host.acceptRequest(
      join.request,
      now:now.add(const Duration(seconds:10)),
    );
    final inviter=await join.acceptConfirmation(
      accepted.confirmation,
      now:now.add(const Duration(seconds:15)),
    );

    expect(accepted.peer.actorId,actorB);
    expect(accepted.peer.displayName,'Phone B');
    expect(accepted.peer.identityFingerprint,identityB.fingerprint);
    expect(inviter.actorId,actorA);
    expect(inviter.displayName,'Phone A');
    expect(inviter.identityFingerprint,identityA.fingerprint);
  });

  test('pairing invitation is one-use and rejects replay', ()async{
    final now=DateTime.utc(2026,9,27,11);
    final host=await SyncPairingHostSession.create(
      actorId:actorA,
      displayName:'Phone A',
      identity:identityA,
      now:now,
    );
    final join=await SyncPairingJoinSession.create(
      encodedInvite:host.invite.encode(),
      actorId:actorB,
      displayName:'Phone B',
      identity:identityB,
      now:now.add(const Duration(seconds:1)),
    );

    final accepted=await host.acceptRequest(
      join.request,
      now:now.add(const Duration(seconds:2)),
    );
    await join.acceptConfirmation(
      accepted.confirmation,
      now:now.add(const Duration(seconds:3)),
    );

    await expectLater(
      host.acceptRequest(
        join.request,
        now:now.add(const Duration(seconds:4)),
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      join.acceptConfirmation(
        accepted.confirmation,
        now:now.add(const Duration(seconds:4)),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('expired pairing invitation fails closed', ()async{
    final now=DateTime.utc(2026,9,27,12);
    final host=await SyncPairingHostSession.create(
      actorId:actorA,
      displayName:'Phone A',
      identity:identityA,
      now:now,
      lifetime:const Duration(minutes:1),
    );

    await expectLater(
      SyncPairingJoinSession.create(
        encodedInvite:host.invite.encode(),
        actorId:actorB,
        displayName:'Phone B',
        identity:identityB,
        now:now.add(const Duration(minutes:2)),
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('tampered pairing invitation signature fails closed', ()async{
    final now=DateTime.utc(2026,9,27,13);
    final host=await SyncPairingHostSession.create(
      actorId:actorA,
      displayName:'Phone A',
      identity:identityA,
      now:now,
    );
    final original=host.invite;
    final tampered=SyncPairingInvite(
      version:original.version,
      inviteId:original.inviteId,
      inviterActorId:original.inviterActorId,
      inviterDisplayName:'Imposter',
      inviterIdentityPublicKey:original.inviterIdentityPublicKey,
      inviterFingerprint:original.inviterFingerprint,
      pairingSecret:original.pairingSecret,
      createdAt:original.createdAt,
      expiresAt:original.expiresAt,
      signature:original.signature,
    );

    await expectLater(
      SyncPairingJoinSession.create(
        encodedInvite:tampered.encode(),
        actorId:actorB,
        displayName:'Phone B',
        identity:identityB,
        now:now.add(const Duration(seconds:1)),
      ),
      throwsA(isA<FormatException>()),
    );
  });
}

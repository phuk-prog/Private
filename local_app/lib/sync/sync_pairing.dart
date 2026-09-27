import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as legacy_crypto;
import 'package:cryptography/cryptography.dart';

const int moneyCalendarPairingProtocolVersion=1;
const Duration moneyCalendarPairingInviteLifetime=Duration(minutes:5);
const Duration moneyCalendarMaximumPairingInviteLifetime=Duration(minutes:10);

String _encodeBytes(List<int> value)=>
    base64UrlEncode(value).replaceAll('=','');

List<int> _decodeBytes(String value){
  final remainder=value.length%4;
  final padded=remainder==0
      ?value
      :value+List<String>.filled(4-remainder,'=').join();
  return base64Url.decode(padded);
}

List<int> _secureRandomBytes(int length){
  final random=Random.secure();
  return List<int>.generate(length,(_)=>random.nextInt(256));
}

bool _constantTimeEquals(List<int> a,List<int> b){
  if(a.length!=b.length)return false;
  var different=0;
  for(var i=0;i<a.length;i++){
    different|=a[i]^b[i];
  }
  return different==0;
}

String syncIdentityFingerprint(List<int> publicKeyBytes)=>
    legacy_crypto.sha256.convert(publicKeyBytes).toString();

String _validateActorId(String value){
  final normalized=value.trim().toLowerCase();
  if(!RegExp(r'^[0-9a-f]{32}$').hasMatch(normalized)){
    throw ArgumentError.value(
      value,
      'actorId',
      'Expected 32 hexadecimal characters.',
    );
  }
  return normalized;
}

List<int> _jsonTranscript(List<Object?> values)=>
    utf8.encode(jsonEncode(values));

class SyncIdentityKeyPair {
  final List<int> _seed;
  final List<int> publicKeyBytes;
  final String fingerprint;

  SyncIdentityKeyPair._({
    required List<int> seed,
    required this.publicKeyBytes,
    required this.fingerprint,
  }) : _seed=List<int>.unmodifiable(seed);

  static Future<SyncIdentityKeyPair> fromSeed(List<int> seed) async {
    if(seed.length!=32){
      throw ArgumentError.value(seed.length,'seed','Ed25519 seed must be 32 bytes.');
    }
    final algorithm=Ed25519();
    final keyPair=await algorithm.newKeyPairFromSeed(List<int>.from(seed));
    try{
      final publicKey=await keyPair.extractPublicKey();
      final publicBytes=List<int>.unmodifiable(publicKey.bytes);
      return SyncIdentityKeyPair._(
        seed:seed,
        publicKeyBytes:publicBytes,
        fingerprint:syncIdentityFingerprint(publicBytes),
      );
    }finally{
      keyPair.destroy();
    }
  }

  static Future<SyncIdentityKeyPair> generate() =>
      fromSeed(_secureRandomBytes(32));

  String get encodedPublicKey=>_encodeBytes(publicKeyBytes);

  Future<List<int>> sign(List<int> message) async {
    final algorithm=Ed25519();
    final keyPair=await algorithm.newKeyPairFromSeed(_seed);
    try{
      final signature=await algorithm.sign(message,keyPair:keyPair);
      return List<int>.unmodifiable(signature.bytes);
    }finally{
      keyPair.destroy();
    }
  }

  static Future<bool> verify({
    required List<int> message,
    required List<int> signatureBytes,
    required List<int> publicKeyBytes,
  }) async {
    if(publicKeyBytes.length!=32||signatureBytes.isEmpty)return false;
    final publicKey=SimplePublicKey(
      publicKeyBytes,
      type:KeyPairType.ed25519,
    );
    return Ed25519().verify(
      message,
      signature:Signature(signatureBytes,publicKey:publicKey),
    );
  }
}

class SyncAuthenticatedPeer {
  final String actorId;
  final String displayName;
  final String identityPublicKey;
  final String identityFingerprint;

  const SyncAuthenticatedPeer({
    required this.actorId,
    required this.displayName,
    required this.identityPublicKey,
    required this.identityFingerprint,
  });
}

class SyncPairingInvite {
  final int version;
  final String inviteId;
  final String inviterActorId;
  final String inviterDisplayName;
  final String inviterIdentityPublicKey;
  final String inviterFingerprint;
  final String pairingSecret;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String signature;

  const SyncPairingInvite({
    required this.version,
    required this.inviteId,
    required this.inviterActorId,
    required this.inviterDisplayName,
    required this.inviterIdentityPublicKey,
    required this.inviterFingerprint,
    required this.pairingSecret,
    required this.createdAt,
    required this.expiresAt,
    required this.signature,
  });

  List<int> _signedBody()=>_jsonTranscript(<Object?>[
    'money-calendar-pairing-invite',
    version,
    inviteId,
    inviterActorId,
    inviterDisplayName,
    inviterIdentityPublicKey,
    inviterFingerprint,
    pairingSecret,
    createdAt.toUtc().toIso8601String(),
    expiresAt.toUtc().toIso8601String(),
  ]);

  Map<String,Object?> toJson()=> <String,Object?>{
    'version':version,
    'invite_id':inviteId,
    'inviter_actor_id':inviterActorId,
    'inviter_display_name':inviterDisplayName,
    'inviter_identity_public_key':inviterIdentityPublicKey,
    'inviter_fingerprint':inviterFingerprint,
    'pairing_secret':pairingSecret,
    'created_at':createdAt.toUtc().toIso8601String(),
    'expires_at':expiresAt.toUtc().toIso8601String(),
    'signature':signature,
  };

  String encode()=>_encodeBytes(utf8.encode(jsonEncode(toJson())));

  factory SyncPairingInvite.decode(String encoded){
    final decoded=jsonDecode(utf8.decode(_decodeBytes(encoded)));
    if(decoded is! Map){
      throw const FormatException('Pairing invitation is invalid.');
    }
    final json=Map<String,Object?>.from(decoded);
    return SyncPairingInvite(
      version:(json['version'] as num).toInt(),
      inviteId:json['invite_id'] as String,
      inviterActorId:json['inviter_actor_id'] as String,
      inviterDisplayName:json['inviter_display_name'] as String,
      inviterIdentityPublicKey:json['inviter_identity_public_key'] as String,
      inviterFingerprint:json['inviter_fingerprint'] as String,
      pairingSecret:json['pairing_secret'] as String,
      createdAt:DateTime.parse(json['created_at'] as String).toUtc(),
      expiresAt:DateTime.parse(json['expires_at'] as String).toUtc(),
      signature:json['signature'] as String,
    );
  }

  Future<void> verify({required DateTime now}) async {
    if(version!=moneyCalendarPairingProtocolVersion){
      throw const FormatException('Unsupported pairing invitation version.');
    }
    _validateActorId(inviterActorId);
    if(inviterDisplayName.trim().isEmpty){
      throw const FormatException('Pairing invitation device name is missing.');
    }
    final publicKey=_decodeBytes(inviterIdentityPublicKey);
    if(publicKey.length!=32){
      throw const FormatException('Pairing invitation identity key is invalid.');
    }
    if(syncIdentityFingerprint(publicKey)!=inviterFingerprint){
      throw const FormatException('Pairing invitation fingerprint does not match its identity key.');
    }
    final secret=_decodeBytes(pairingSecret);
    if(secret.length!=32){
      throw const FormatException('Pairing invitation secret is invalid.');
    }
    if(_decodeBytes(inviteId).length!=16){
      throw const FormatException('Pairing invitation identifier is invalid.');
    }
    final lifetime=expiresAt.difference(createdAt);
    if(lifetime<=Duration.zero||lifetime>moneyCalendarMaximumPairingInviteLifetime){
      throw const FormatException('Pairing invitation lifetime is invalid.');
    }
    final current=now.toUtc();
    if(current.isBefore(createdAt)||!current.isBefore(expiresAt)){
      throw const FormatException('Pairing invitation has expired.');
    }
    final signatureBytes=_decodeBytes(signature);
    final valid=await SyncIdentityKeyPair.verify(
      message:_signedBody(),
      signatureBytes:signatureBytes,
      publicKeyBytes:publicKey,
    );
    if(!valid){
      throw const FormatException('Pairing invitation signature is invalid.');
    }
  }
}

class SyncPairingRequest {
  final String inviteId;
  final String joinerActorId;
  final String joinerDisplayName;
  final String joinerIdentityPublicKey;
  final String joinerFingerprint;
  final String nonce;
  final String secretProof;
  final String signature;

  const SyncPairingRequest({
    required this.inviteId,
    required this.joinerActorId,
    required this.joinerDisplayName,
    required this.joinerIdentityPublicKey,
    required this.joinerFingerprint,
    required this.nonce,
    required this.secretProof,
    required this.signature,
  });
}

class SyncPairingConfirmation {
  final String inviteId;
  final String inviterActorId;
  final String joinerActorId;
  final String nonce;
  final String confirmationMac;
  final String signature;

  const SyncPairingConfirmation({
    required this.inviteId,
    required this.inviterActorId,
    required this.joinerActorId,
    required this.nonce,
    required this.confirmationMac,
    required this.signature,
  });
}

class SyncPairingAcceptance {
  final SyncPairingConfirmation confirmation;
  final SyncAuthenticatedPeer peer;

  const SyncPairingAcceptance({
    required this.confirmation,
    required this.peer,
  });
}

List<int> _requestTranscript(
  SyncPairingInvite invite, {
  required String joinerActorId,
  required String joinerDisplayName,
  required String joinerIdentityPublicKey,
  required String joinerFingerprint,
  required String nonce,
})=>_jsonTranscript(<Object?>[
  'money-calendar-pairing-request',
  moneyCalendarPairingProtocolVersion,
  invite.inviteId,
  invite.inviterActorId,
  invite.inviterIdentityPublicKey,
  joinerActorId,
  joinerDisplayName,
  joinerIdentityPublicKey,
  joinerFingerprint,
  nonce,
]);

List<int> _confirmationTranscript(
  SyncPairingInvite invite,
  SyncPairingRequest request,
)=>_jsonTranscript(<Object?>[
  'money-calendar-pairing-confirmation',
  moneyCalendarPairingProtocolVersion,
  invite.inviteId,
  invite.inviterActorId,
  invite.inviterIdentityPublicKey,
  request.joinerActorId,
  request.joinerIdentityPublicKey,
  request.nonce,
  request.secretProof,
]);

List<int> _mac(List<int> secret,List<int> transcript)=>
    legacy_crypto.Hmac(legacy_crypto.sha256,secret).convert(transcript).bytes;

List<int> _signatureMessage(
  String kind,
  List<int> transcript,
  List<int> proof,
)=>_jsonTranscript(<Object?>[
  kind,
  _encodeBytes(transcript),
  _encodeBytes(proof),
]);

class SyncPairingHostSession {
  final SyncPairingInvite invite;
  final SyncIdentityKeyPair _identity;
  bool _consumed=false;

  SyncPairingHostSession._(this.invite,this._identity);

  static Future<SyncPairingHostSession> create({
    required String actorId,
    required String displayName,
    required SyncIdentityKeyPair identity,
    DateTime? now,
    Duration lifetime=moneyCalendarPairingInviteLifetime,
    List<int> Function(int length)? randomBytes,
  }) async {
    final actor=_validateActorId(actorId);
    final name=displayName.trim();
    if(name.isEmpty)throw ArgumentError('Device name is required.');
    if(lifetime<=Duration.zero||lifetime>moneyCalendarMaximumPairingInviteLifetime){
      throw ArgumentError('Pairing invitation lifetime is outside the supported range.');
    }
    final source=randomBytes??_secureRandomBytes;
    final created=(now??DateTime.now()).toUtc();
    final unsigned=SyncPairingInvite(
      version:moneyCalendarPairingProtocolVersion,
      inviteId:_encodeBytes(source(16)),
      inviterActorId:actor,
      inviterDisplayName:name,
      inviterIdentityPublicKey:identity.encodedPublicKey,
      inviterFingerprint:identity.fingerprint,
      pairingSecret:_encodeBytes(source(32)),
      createdAt:created,
      expiresAt:created.add(lifetime),
      signature:'',
    );
    final signature=await identity.sign(unsigned._signedBody());
    final invite=SyncPairingInvite(
      version:unsigned.version,
      inviteId:unsigned.inviteId,
      inviterActorId:unsigned.inviterActorId,
      inviterDisplayName:unsigned.inviterDisplayName,
      inviterIdentityPublicKey:unsigned.inviterIdentityPublicKey,
      inviterFingerprint:unsigned.inviterFingerprint,
      pairingSecret:unsigned.pairingSecret,
      createdAt:unsigned.createdAt,
      expiresAt:unsigned.expiresAt,
      signature:_encodeBytes(signature),
    );
    return SyncPairingHostSession._(invite,identity);
  }

  Future<SyncPairingAcceptance> acceptRequest(
    SyncPairingRequest request, {
    DateTime? now,
  }) async {
    if(_consumed){
      throw StateError('This pairing invitation has already been used.');
    }
    await invite.verify(now:now??DateTime.now());
    if(request.inviteId!=invite.inviteId){
      throw const FormatException('Pairing request does not match this invitation.');
    }
    final actor=_validateActorId(request.joinerActorId);
    if(actor==invite.inviterActorId){
      throw const FormatException('A device cannot pair with itself.');
    }
    if(request.joinerDisplayName.trim().isEmpty){
      throw const FormatException('Pairing request device name is missing.');
    }
    final publicKey=_decodeBytes(request.joinerIdentityPublicKey);
    if(publicKey.length!=32||
        syncIdentityFingerprint(publicKey)!=request.joinerFingerprint){
      throw const FormatException('Pairing request identity is invalid.');
    }
    if(_decodeBytes(request.nonce).length!=16){
      throw const FormatException('Pairing request nonce is invalid.');
    }
    final transcript=_requestTranscript(
      invite,
      joinerActorId:actor,
      joinerDisplayName:request.joinerDisplayName.trim(),
      joinerIdentityPublicKey:request.joinerIdentityPublicKey,
      joinerFingerprint:request.joinerFingerprint,
      nonce:request.nonce,
    );
    final expectedProof=_mac(_decodeBytes(invite.pairingSecret),transcript);
    final suppliedProof=_decodeBytes(request.secretProof);
    if(!_constantTimeEquals(expectedProof,suppliedProof)){
      throw const FormatException('Pairing request secret proof is invalid.');
    }
    final validSignature=await SyncIdentityKeyPair.verify(
      message:_signatureMessage('request',transcript,suppliedProof),
      signatureBytes:_decodeBytes(request.signature),
      publicKeyBytes:publicKey,
    );
    if(!validSignature){
      throw const FormatException('Pairing request signature is invalid.');
    }

    final confirmationTranscript=_confirmationTranscript(invite,request);
    final confirmationMac=_mac(
      _decodeBytes(invite.pairingSecret),
      confirmationTranscript,
    );
    final signature=await _identity.sign(
      _signatureMessage(
        'confirmation',
        confirmationTranscript,
        confirmationMac,
      ),
    );
    _consumed=true;
    return SyncPairingAcceptance(
      peer:SyncAuthenticatedPeer(
        actorId:actor,
        displayName:request.joinerDisplayName.trim(),
        identityPublicKey:request.joinerIdentityPublicKey,
        identityFingerprint:request.joinerFingerprint,
      ),
      confirmation:SyncPairingConfirmation(
        inviteId:invite.inviteId,
        inviterActorId:invite.inviterActorId,
        joinerActorId:actor,
        nonce:request.nonce,
        confirmationMac:_encodeBytes(confirmationMac),
        signature:_encodeBytes(signature),
      ),
    );
  }
}

class SyncPairingJoinSession {
  final SyncPairingInvite invite;
  final SyncPairingRequest request;
  final SyncIdentityKeyPair _identity;
  bool _completed=false;

  SyncPairingJoinSession._(this.invite,this.request,this._identity);

  static Future<SyncPairingJoinSession> create({
    required String encodedInvite,
    required String actorId,
    required String displayName,
    required SyncIdentityKeyPair identity,
    DateTime? now,
    List<int> Function(int length)? randomBytes,
  }) async {
    final invite=SyncPairingInvite.decode(encodedInvite);
    final current=now??DateTime.now();
    await invite.verify(now:current);
    final actor=_validateActorId(actorId);
    if(actor==invite.inviterActorId){
      throw ArgumentError('A device cannot pair with itself.');
    }
    final name=displayName.trim();
    if(name.isEmpty)throw ArgumentError('Device name is required.');
    final source=randomBytes??_secureRandomBytes;
    final nonce=_encodeBytes(source(16));
    final transcript=_requestTranscript(
      invite,
      joinerActorId:actor,
      joinerDisplayName:name,
      joinerIdentityPublicKey:identity.encodedPublicKey,
      joinerFingerprint:identity.fingerprint,
      nonce:nonce,
    );
    final proof=_mac(_decodeBytes(invite.pairingSecret),transcript);
    final signature=await identity.sign(
      _signatureMessage('request',transcript,proof),
    );
    final request=SyncPairingRequest(
      inviteId:invite.inviteId,
      joinerActorId:actor,
      joinerDisplayName:name,
      joinerIdentityPublicKey:identity.encodedPublicKey,
      joinerFingerprint:identity.fingerprint,
      nonce:nonce,
      secretProof:_encodeBytes(proof),
      signature:_encodeBytes(signature),
    );
    return SyncPairingJoinSession._(invite,request,identity);
  }

  Future<SyncAuthenticatedPeer> acceptConfirmation(
    SyncPairingConfirmation confirmation, {
    DateTime? now,
  }) async {
    if(_completed){
      throw StateError('Pairing confirmation has already been accepted.');
    }
    await invite.verify(now:now??DateTime.now());
    if(confirmation.inviteId!=invite.inviteId||
        confirmation.inviterActorId!=invite.inviterActorId||
        confirmation.joinerActorId!=request.joinerActorId||
        confirmation.nonce!=request.nonce){
      throw const FormatException('Pairing confirmation does not match the request.');
    }
    final transcript=_confirmationTranscript(invite,request);
    final expectedMac=_mac(_decodeBytes(invite.pairingSecret),transcript);
    final suppliedMac=_decodeBytes(confirmation.confirmationMac);
    if(!_constantTimeEquals(expectedMac,suppliedMac)){
      throw const FormatException('Pairing confirmation secret proof is invalid.');
    }
    final inviterPublicKey=_decodeBytes(invite.inviterIdentityPublicKey);
    final valid=await SyncIdentityKeyPair.verify(
      message:_signatureMessage('confirmation',transcript,suppliedMac),
      signatureBytes:_decodeBytes(confirmation.signature),
      publicKeyBytes:inviterPublicKey,
    );
    if(!valid){
      throw const FormatException('Pairing confirmation signature is invalid.');
    }
    _completed=true;
    return SyncAuthenticatedPeer(
      actorId:invite.inviterActorId,
      displayName:invite.inviterDisplayName,
      identityPublicKey:invite.inviterIdentityPublicKey,
      identityFingerprint:invite.inviterFingerprint,
    );
  }
}

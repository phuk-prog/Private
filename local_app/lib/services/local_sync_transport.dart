import 'dart:typed_data';

abstract interface class LocalSyncTransport {
  Future<void> startPairing();
  Future<void> stopPairing();
  Future<List<LocalSyncPeer>> discoverPeers();
  Future<LocalSyncSession> connect(LocalSyncPeer peer);
}

class LocalSyncPeer {
  final String deviceId;
  final String displayName;
  final String pairingFingerprint;
  const LocalSyncPeer({
    required this.deviceId,
    required this.displayName,
    required this.pairingFingerprint,
  });
}

abstract interface class LocalSyncSession {
  String get peerDeviceId;
  bool get authenticated;
  bool get encrypted;
  Future<void> sendEncrypted(Uint8List payload);
  Future<Uint8List?> receiveEncrypted();
  Future<void> close();
}

class LocalSyncPolicy {
  final bool enabled;
  final bool requireSameTrustedWifi;
  final bool requireExplicitPairing;
  final bool requireAuthenticatedEncryption;

  const LocalSyncPolicy({
    this.enabled = false,
    this.requireSameTrustedWifi = true,
    this.requireExplicitPairing = true,
    this.requireAuthenticatedEncryption = true,
  });

  bool permits(LocalSyncSession session) =>
      enabled &&
      (!requireAuthenticatedEncryption ||
          (session.authenticated && session.encrypted));
}

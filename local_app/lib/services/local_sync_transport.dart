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

class LocalSyncStatus {
  final bool paired;
  final bool connected;
  final DateTime? lastSuccessfulSyncAt;
  final String? lastError;

  const LocalSyncStatus({
    this.paired = false,
    this.connected = false,
    this.lastSuccessfulSyncAt,
    this.lastError,
  });

  bool get needsAttention => paired && lastError != null;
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

  bool permitsPeer(LocalSyncPeer peer) =>
      enabled &&
      requireExplicitPairing &&
      peer.deviceId.trim().isNotEmpty &&
      peer.pairingFingerprint.trim().isNotEmpty;

  bool permits(LocalSyncSession session) =>
      enabled &&
      (!requireAuthenticatedEncryption ||
          (session.authenticated && session.encrypted));
}

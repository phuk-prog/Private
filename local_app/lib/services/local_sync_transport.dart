import 'dart:typed_data';

abstract interface class LocalSyncDiscovery {
  Future<void> startPairing();
  Future<void> stopPairing();
  Future<List<LocalSyncPeer>> discoverPeers();
}

abstract interface class LocalSyncConnector {
  Future<LocalSyncSession> connect(LocalSyncPeer peer);
}

abstract interface class LocalSyncTransport
    implements LocalSyncDiscovery, LocalSyncConnector {}

class CompositeLocalSyncTransport implements LocalSyncTransport {
  final LocalSyncDiscovery discovery;
  final LocalSyncConnector connector;

  const CompositeLocalSyncTransport({
    required this.discovery,
    required this.connector,
  });

  @override
  Future<void> startPairing() => discovery.startPairing();

  @override
  Future<void> stopPairing() => discovery.stopPairing();

  @override
  Future<List<LocalSyncPeer>> discoverPeers() => discovery.discoverPeers();

  @override
  Future<LocalSyncSession> connect(LocalSyncPeer peer) =>
      connector.connect(peer);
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
  final bool foregroundOnly;
  final Duration sessionTimeout;

  const LocalSyncPolicy({
    this.enabled = false,
    this.requireSameTrustedWifi = true,
    this.requireExplicitPairing = true,
    this.requireAuthenticatedEncryption = true,
    this.foregroundOnly = true,
    this.sessionTimeout = const Duration(seconds: 30),
  });

  bool canStart({required bool appForeground}) =>
      enabled && (!foregroundOnly || appForeground);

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

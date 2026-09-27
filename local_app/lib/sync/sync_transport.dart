import 'dart:async';

import 'sync_models.dart';

class SyncDiscoveredService {
  final String serviceId;
  final String displayName;
  final String endpointHint;
  final bool userApproved;

  const SyncDiscoveredService({
    required this.serviceId,
    required this.displayName,
    required this.endpointHint,
    required this.userApproved,
  });
}

class SyncDiscoveryRequest {
  final Duration timeout;
  final bool userApprovedOnly;

  const SyncDiscoveryRequest({
    required this.timeout,
    required this.userApprovedOnly,
  });
}

/// Platform discovery stays behind this boundary.
///
/// Android's implementation should prefer NsdManager and the Android 17
/// system service picker instead of broad LAN access when practical. Other
/// adapters (including mDNS wrappers used on older platforms) must not leak
/// into the record-sync engine.
abstract interface class SyncDiscoveryAdapter {
  Future<List<SyncDiscoveredService>> discover(SyncDiscoveryRequest request);
  Future<void> stop();
}

/// A transport implementation must already provide an authenticated,
/// encrypted session using a reviewed protocol (for example TLS or a reviewed
/// Noise implementation). The record-sync layer never constructs its own
/// socket crypto from raw primitives.
abstract interface class SyncSecureSessionTransport {
  String get protocolName;

  Future<SyncBatch> exchange({
    required SyncDiscoveredService peer,
    required SyncBatch outbound,
  });

  Future<void> close();
}

/// Enforces the initial foreground-only sync policy and bounded operations.
class SyncForegroundCoordinator {
  static const Duration defaultOperationTimeout=Duration(seconds:20);
  static const int defaultMaximumAttempts=4;

  final SyncDiscoveryAdapter discovery;
  final SyncSecureSessionTransport transport;
  final Duration operationTimeout;
  final int maximumAttempts;

  bool _foreground=false;

  SyncForegroundCoordinator({
    required this.discovery,
    required this.transport,
    this.operationTimeout=defaultOperationTimeout,
    this.maximumAttempts=defaultMaximumAttempts,
  }){
    if(operationTimeout<=Duration.zero){
      throw ArgumentError('Sync operation timeout must be positive.');
    }
    if(maximumAttempts<1||maximumAttempts>6){
      throw ArgumentError('Sync maximum attempts must be between 1 and 6.');
    }
  }

  bool get isForeground=>_foreground;

  Future<void> setForeground(bool value) async {
    if(_foreground==value)return;
    _foreground=value;
    if(!value){
      try{
        await discovery.stop();
      }finally{
        await transport.close();
      }
    }
  }

  void _requireForeground(){
    if(!_foreground){
      throw StateError(
        'Same-WiFi sync is foreground-only and stops when the app is backgrounded.',
      );
    }
  }

  Duration _boundedTimeout(Duration requested){
    if(requested<=Duration.zero)return operationTimeout;
    return requested>operationTimeout?operationTimeout:requested;
  }

  Future<List<SyncDiscoveredService>> discover({
    bool userApprovedOnly=false,
    Duration? timeout,
  }) {
    _requireForeground();
    final bounded=_boundedTimeout(timeout??operationTimeout);
    return discovery.discover(
      SyncDiscoveryRequest(
        timeout:bounded,
        userApprovedOnly:userApprovedOnly,
      ),
    ).timeout(bounded);
  }

  Future<SyncBatch> exchange({
    required SyncDiscoveredService peer,
    required SyncBatch outbound,
  }) {
    _requireForeground();
    return transport.exchange(
      peer:peer,
      outbound:outbound,
    ).timeout(operationTimeout);
  }

  Duration retryDelayForAttempt(int attempt){
    if(attempt<=0)return Duration.zero;
    if(attempt>=maximumAttempts){
      throw StateError('Sync retry limit reached.');
    }
    const delays=<Duration>[
      Duration.zero,
      Duration(seconds:2),
      Duration(seconds:5),
      Duration(seconds:10),
      Duration(seconds:20),
    ];
    final index=attempt.clamp(0,delays.length-1).toInt();
    return delays[index];
  }
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/sync/sync_models.dart';
import 'package:money_calendar/sync/sync_transport.dart';

class _FakeDiscovery implements SyncDiscoveryAdapter {
  final List<SyncDiscoveredService> services;
  final Duration delay;
  int stopCalls=0;
  SyncDiscoveryRequest? lastRequest;

  _FakeDiscovery(
    this.services, {
    this.delay=Duration.zero,
  });

  @override
  Future<List<SyncDiscoveredService>> discover(
    SyncDiscoveryRequest request,
  ) async {
    lastRequest=request;
    if(delay>Duration.zero)await Future<void>.delayed(delay);
    return services;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

class _FakeTransport implements SyncSecureSessionTransport {
  final Duration delay;
  int closeCalls=0;

  _FakeTransport({this.delay=Duration.zero});

  @override
  String get protocolName=>'synthetic-reviewed-session';

  @override
  Future<void> close() async {
    closeCalls++;
  }

  @override
  Future<SyncBatch> exchange({
    required SyncDiscoveredService peer,
    required SyncBatch outbound,
  }) async {
    if(delay>Duration.zero)await Future<void>.delayed(delay);
    return outbound;
  }
}

SyncBatch _batch()=>const SyncBatch(
  capabilities:SyncCapabilities(
    protocolVersion:1,
    policyVersion:1,
    databaseSchemaVersion:1,
    features:<String>{},
  ),
  senderActorId:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  acknowledgedSequences:<String,int>{},
  changes:<SyncChangeEnvelope>[],
);

void main(){
  test('foreground coordinator blocks discovery and exchange in background', ()async{
    final discovery=_FakeDiscovery(const <SyncDiscoveredService>[]);
    final transport=_FakeTransport();
    final coordinator=SyncForegroundCoordinator(
      discovery:discovery,
      transport:transport,
    );

    expect(
      ()=>coordinator.discover(),
      throwsA(isA<StateError>()),
    );
    expect(
      ()=>coordinator.exchange(
        peer:const SyncDiscoveredService(
          serviceId:'peer',
          displayName:'Peer',
          endpointHint:'local',
          userApproved:true,
        ),
        outbound:_batch(),
      ),
      throwsA(isA<StateError>()),
    );

    await coordinator.setForeground(true);
    expect(coordinator.isForeground,true);

    await coordinator.setForeground(false);
    expect(coordinator.isForeground,false);
    expect(discovery.stopCalls,1);
    expect(transport.closeCalls,1);
  });

  test('discovery adapters are swappable behind one interface', ()async{
    const first=SyncDiscoveredService(
      serviceId:'first',
      displayName:'First',
      endpointHint:'nsd://first',
      userApproved:true,
    );
    const second=SyncDiscoveredService(
      serviceId:'second',
      displayName:'Second',
      endpointHint:'mdns://second',
      userApproved:false,
    );

    for(final service in const <SyncDiscoveredService>[first,second]){
      final discovery=_FakeDiscovery(<SyncDiscoveredService>[service]);
      final coordinator=SyncForegroundCoordinator(
        discovery:discovery,
        transport:_FakeTransport(),
      );
      await coordinator.setForeground(true);
      final result=await coordinator.discover(userApprovedOnly:true);
      expect(result.single.serviceId,service.serviceId);
      expect(discovery.lastRequest!.userApprovedOnly,true);
    }
  });

  test('foreground coordinator bounds slow discovery and transport', ()async{
    final discovery=_FakeDiscovery(
      const <SyncDiscoveredService>[],
      delay:const Duration(milliseconds:50),
    );
    final transport=_FakeTransport(
      delay:const Duration(milliseconds:50),
    );
    final coordinator=SyncForegroundCoordinator(
      discovery:discovery,
      transport:transport,
      operationTimeout:const Duration(milliseconds:10),
    );
    await coordinator.setForeground(true);

    await expectLater(
      coordinator.discover(timeout:const Duration(seconds:1)),
      throwsA(isA<TimeoutException>()),
    );
    expect(
      discovery.lastRequest!.timeout,
      const Duration(milliseconds:10),
    );

    await expectLater(
      coordinator.exchange(
        peer:const SyncDiscoveredService(
          serviceId:'peer',
          displayName:'Peer',
          endpointHint:'local',
          userApproved:true,
        ),
        outbound:_batch(),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('retry backoff is bounded and stops at configured attempt limit', (){
    final coordinator=SyncForegroundCoordinator(
      discovery:_FakeDiscovery(const <SyncDiscoveredService>[]),
      transport:_FakeTransport(),
      maximumAttempts:4,
    );

    expect(coordinator.retryDelayForAttempt(0),Duration.zero);
    expect(coordinator.retryDelayForAttempt(1),const Duration(seconds:2));
    expect(coordinator.retryDelayForAttempt(2),const Duration(seconds:5));
    expect(coordinator.retryDelayForAttempt(3),const Duration(seconds:10));
    expect(
      ()=>coordinator.retryDelayForAttempt(4),
      throwsA(isA<StateError>()),
    );
  });
}

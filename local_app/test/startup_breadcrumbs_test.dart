import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/services/startup_breadcrumbs.dart';

void main(){
  late Directory dir;
  late StartupBreadcrumbStore store;

  setUp((){
    dir=Directory.systemTemp.createTempSync('money_calendar_startup_breadcrumbs_');
    store=StartupBreadcrumbStore(
      '${dir.path}${Platform.pathSeparator}startup_state.json',
    );
  });

  tearDown((){
    if(dir.existsSync())dir.deleteSync(recursive:true);
  });

  test('interrupted startup is counted on the next attempt without private data', ()async{
    final first=await store.beginAttempt(
      now:DateTime.utc(2026,9,27,9),
    );
    expect(first.consecutiveFailures,0);
    await store.markPhase('database_worker');

    final second=await store.beginAttempt(
      now:DateTime.utc(2026,9,27,9,1),
    );
    expect(second.consecutiveFailures,1);
    expect(second.lastFailurePhase,'database_worker');

    final raw=File(store.path).readAsStringSync();
    expect(raw,contains('database_worker'));
    expect(raw,isNot(contains('balance')));
    expect(raw,isNot(contains('pin')));
    expect(raw,isNot(contains('passphrase')));
  });

  test('two consecutive failed attempts recommend Recovery Mode', ()async{
    await store.beginAttempt(now:DateTime.utc(2026,9,27,10));
    var state=await store.recordFailure(
      'database_key',
      now:DateTime.utc(2026,9,27,10,0,1),
    );
    expect(state.consecutiveFailures,1);
    expect(state.recoveryRecommended,false);

    await store.beginAttempt(now:DateTime.utc(2026,9,27,10,1));
    state=await store.recordFailure(
      'database_worker',
      now:DateTime.utc(2026,9,27,10,1,1),
    );
    expect(state.consecutiveFailures,2);
    expect(state.recoveryRecommended,true);
    expect(state.lastFailurePhase,'database_worker');
  });

  test('successful first usable frame resets crash-loop state', ()async{
    await store.beginAttempt(now:DateTime.utc(2026,9,27,11));
    await store.recordFailure('database_open');
    await store.beginAttempt(now:DateTime.utc(2026,9,27,11,1));

    await store.markSuccess(now:DateTime.utc(2026,9,27,11,2));

    final state=await store.read();
    expect(state.inProgress,false);
    expect(state.consecutiveFailures,0);
    expect(state.lastFailurePhase,isNull);
    expect(state.lastSuccessAt,DateTime.utc(2026,9,27,11,2));
  });

  test('waiting at a deliberate unlock screen is not treated as a crash', ()async{
    await store.beginAttempt(now:DateTime.utc(2026,9,27,12));
    await store.markPhase('secure_storage');
    await store.suspendAttempt();

    final next=await store.beginAttempt(
      now:DateTime.utc(2026,9,27,12,5),
    );

    expect(next.consecutiveFailures,0);
    expect(next.recoveryRecommended,false);
  });

  test('phase names are restricted to privacy-safe tokens', ()async{
    await store.beginAttempt();
    await store.markPhase('account balance £1234');
    final state=await store.read();
    expect(state.currentPhase,'unknown');
  });
}

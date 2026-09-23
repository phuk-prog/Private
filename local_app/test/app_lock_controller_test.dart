import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/services/app_lock_controller.dart';

void main() {
  test('immediate lock applies to inactive/hidden app exits', () {
    final controller=AppLockController(
      pinEnabled:true,
      lockTimeoutSeconds:0,
      screenPrivacyEnabled:true,
      initiallyUnlocked:true,
    );
    addTearDown(controller.dispose);

    controller.handleLifecycleState(
      AppLifecycleState.inactive,
      DateTime(2026,9,23,12),
    );

    expect(controller.unlocked,false);
    expect(controller.privacyHidden,true);

    controller.handleLifecycleState(
      AppLifecycleState.resumed,
      DateTime(2026,9,23,12,0,1),
    );
    expect(controller.privacyHidden,false);
    expect(controller.unlocked,false);
  });

  test('timed lock uses elapsed background time', () {
    final controller=AppLockController(
      pinEnabled:true,
      lockTimeoutSeconds:60,
      screenPrivacyEnabled:true,
      initiallyUnlocked:true,
    );
    addTearDown(controller.dispose);

    controller.handleLifecycleState(
      AppLifecycleState.paused,
      DateTime(2026,9,23,12),
    );
    controller.handleLifecycleState(
      AppLifecycleState.resumed,
      DateTime(2026,9,23,12,0,30),
    );
    expect(controller.unlocked,true);

    controller.handleLifecycleState(
      AppLifecycleState.paused,
      DateTime(2026,9,23,12,1),
    );
    controller.handleLifecycleState(
      AppLifecycleState.resumed,
      DateTime(2026,9,23,12,2,1),
    );
    expect(controller.unlocked,false);
  });

  test('disabled PIN never locks financial UI', () {
    final controller=AppLockController(
      pinEnabled:false,
      lockTimeoutSeconds:0,
      screenPrivacyEnabled:true,
      initiallyUnlocked:false,
    );
    addTearDown(controller.dispose);

    controller.handleLifecycleState(
      AppLifecycleState.hidden,
      DateTime(2026,9,23,12),
    );
    expect(controller.unlocked,true);
    expect(controller.privacyHidden,true);

    controller.handleLifecycleState(
      AppLifecycleState.resumed,
      DateTime(2026,9,23,12,1),
    );
    expect(controller.unlocked,true);
  });
}

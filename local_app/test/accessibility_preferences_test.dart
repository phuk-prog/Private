import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/accessibility_preferences.dart';

void main() {
  test('system reduce motion cannot be disabled by app preference', () {
    expect(
      effectiveDisableAnimations(
        systemDisableAnimations:true,
        appReduceAnimation:false,
      ),
      true,
    );
    expect(
      effectiveDisableAnimations(
        systemDisableAnimations:false,
        appReduceAnimation:true,
      ),
      true,
    );
    expect(
      effectiveDisableAnimations(
        systemDisableAnimations:false,
        appReduceAnimation:false,
      ),
      false,
    );
  });

  test('small app text preference never shrinks enlarged system text', () {
    final scaler=moneyTextScaler(
      const TextScaler.linear(2.0),
      'small',
    );
    expect(scaler.scale(16),32);
  });

  test('large app text preference enlarges default system text', () {
    final scaler=moneyTextScaler(
      TextScaler.noScaling,
      'large',
    );
    expect(scaler.scale(16),closeTo(18.24,0.001));
  });

  test('normal app text preference preserves system text scaling', () {
    final scaler=moneyTextScaler(
      const TextScaler.linear(1.5),
      'normal',
    );
    expect(scaler.scale(16),24);
  });
}

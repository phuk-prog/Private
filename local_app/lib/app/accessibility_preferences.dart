import 'package:flutter/painting.dart';

bool effectiveDisableAnimations({
  required bool systemDisableAnimations,
  required bool appReduceAnimation,
}) => systemDisableAnimations || appReduceAnimation;

TextScaler moneyTextScaler(TextScaler platformScaler, String appTextSize) {
  final multiplier = switch (appTextSize) {
    'small' => 0.92,
    'large' => 1.14,
    _ => 1.0,
  };
  if (multiplier == 1.0) return platformScaler;
  return _MoneyPreferenceTextScaler(platformScaler, multiplier);
}

class _MoneyPreferenceTextScaler extends TextScaler {
  final TextScaler platformScaler;
  final double multiplier;

  const _MoneyPreferenceTextScaler(this.platformScaler, this.multiplier);

  @override
  double scale(double fontSize) {
    final platformScaled = platformScaler.scale(fontSize);

    // An app-level request for smaller text must never undo an accessibility
    // enlargement chosen in the operating system.
    if (multiplier < 1.0 && platformScaled > fontSize) {
      return platformScaled;
    }

    final adjusted = platformScaled * multiplier;
    final minimum = fontSize * 0.85;
    return adjusted < minimum ? minimum : adjusted;
  }

  @override
  double get textScaleFactor => scale(1.0);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _MoneyPreferenceTextScaler &&
          other.platformScaler == platformScaler &&
          other.multiplier == multiplier;

  @override
  int get hashCode => Object.hash(platformScaler, multiplier);
}

import 'package:flutter/painting.dart';

bool effectiveDisableAnimations({
  required bool systemDisableAnimations,
  required bool appReduceAnimation,
}) =>
    systemDisableAnimations || appReduceAnimation;

TextScaler moneyTextScaler(
  TextScaler system,
  String preference,
) {
  final preferredScale=switch(preference){
    'large'=>1.14,
    'small'=>0.92,
    _=>1.0,
  };
  return _MoneyPreferenceTextScaler(
    system:system,
    preferredScale:preferredScale,
  );
}

class _MoneyPreferenceTextScaler implements TextScaler {
  final TextScaler system;
  final double preferredScale;

  const _MoneyPreferenceTextScaler({
    required this.system,
    required this.preferredScale,
  });

  @override
  double scale(double fontSize) {
    final systemScaled=system.scale(fontSize);
    final preferred=fontSize*preferredScale;
    if(systemScaled>fontSize){
      return systemScaled>=preferred ? systemScaled : preferred;
    }
    return preferred;
  }

  @override
  double get textScaleFactor => scale(1);
}

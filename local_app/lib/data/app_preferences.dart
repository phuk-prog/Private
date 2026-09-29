/// One immutable presentation snapshot. Authentication secrets and financial
/// records are deliberately excluded.
class AppPreferences {
  final String currencyCode;
  final String dateFormat;
  final String themeMode;
  final int layoutStyle;
  final String accentColor;
  final String layoutDensity;
  final bool highContrast;
  final int brightnessLevel;
  final bool reduceAnimation;
  final String textSize;

  AppPreferences.fromRow(Map<String, Object?> row)
    : currencyCode = (row['currency_code'] as String?) ?? 'GBP',
      dateFormat = (row['date_format'] as String?) ?? 'DD/MM/YYYY',
      themeMode = (row['theme_mode'] as String?) ?? 'dark',
      layoutStyle = (row['layout_style'] as int?) ?? 0,
      accentColor = (row['accent_color'] as String?) ?? 'teal',
      layoutDensity = (row['layout_density'] as String?) ?? 'comfortable',
      highContrast = row['high_contrast'] == 1,
      brightnessLevel = ((row['brightness_level'] as int?) ?? 1)
          .clamp(1, 3)
          .toInt(),
      reduceAnimation = row['reduce_animation'] == 1,
      textSize = (row['text_size'] as String?) ?? 'normal';

  String get currencySymbol => switch (currencyCode) {
    'EUR' => '€',
    'USD' => String.fromCharCode(36),
    _ => '£',
  };

  /// Privacy-safe settings-only transfer payload. Financial records,
  /// authentication material, provider tokens and encryption keys are never
  /// represented by this model.
  Map<String, Object?> toSafeSettingsMap() => {
    'currency_code': currencyCode,
    'date_format': dateFormat,
    'theme_mode': themeMode,
    'layout_style': layoutStyle,
    'accent_color': accentColor,
    'layout_density': layoutDensity,
    'high_contrast': highContrast,
    'brightness_level': brightnessLevel,
    'reduce_animation': reduceAnimation,
    'text_size': textSize,
  };

}

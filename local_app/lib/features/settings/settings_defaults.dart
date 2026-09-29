class SettingsDefaults {
  static const Map<String, Object?> appearance = {
    'theme_mode': 'dark',
    'layout_style': 0,
    'brightness_level': 1,
    'text_size': 'normal',
    'layout_density': 'comfortable',
    'accent_color': 'teal',
  };

  static const Map<String, Object?> accessibility = {
    'high_contrast': false,
    'reduce_animation': false,
    'text_size': 'normal',
  };

  static const Map<String, Object?> calendar = {
    'low_balance_threshold_cents': 0,
  };

  static const Map<String, Object?> notifications = {
    'enabled': false,
    'quiet_hours_enabled': false,
    'hours_before': <int>[24],
  };

  static Map<String, Object?> forSection(String sectionId) => switch (sectionId) {
    'appearance' => Map.of(appearance),
    'accessibility' => Map.of(accessibility),
    'calendar' => Map.of(calendar),
    'notifications' => Map.of(notifications),
    _ => const <String, Object?>{},
  };
}

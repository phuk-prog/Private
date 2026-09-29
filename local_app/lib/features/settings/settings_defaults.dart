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

  static const Map<String, Object?> moneyRegional = {
    'currency_code': 'GBP',
    'date_format': 'DD/MM/YYYY',
  };

  static const Map<String, Object?> sync = {
    'enabled': false,
    'trusted_wifi_only': true,
    'explicit_pairing': true,
  };

  static const Map<String, Object?> backup = {
    'online_enabled': false,
    'wifi_only': true,
    'automatic_every_days': 0,
    'retention_count': 3,
  };

  static const Map<String, Object?> notifications = {
    'enabled': false,
    'quiet_hours_enabled': false,
    'quiet_hours_start': 22,
    'quiet_hours_end': 7,
    'categories': <String>['payments'],
    'hours_before': <int>[24],
  };

  static Map<String, Object?> forSection(String sectionId) =>
      switch (sectionId) {
        'appearance' => Map.of(appearance),
        'accessibility' => Map.of(accessibility),
        'calendar' => Map.of(calendar),
        'money_regional' => Map.of(moneyRegional),
        'sync' => Map.of(sync),
        'backup' => Map.of(backup),
        'notifications' => Map.of(notifications),
        _ => const <String, Object?>{},
      };
}

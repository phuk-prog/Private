class SettingsUndo<T> {
  final T previousValue;
  final DateTime expiresAt;

  const SettingsUndo({
    required this.previousValue,
    required this.expiresAt,
  });

  bool isAvailable(DateTime now) => now.isBefore(expiresAt);
}

class SettingsApplyPolicy {
  static const Duration undoWindow = Duration(seconds: 10);

  static const Set<String> consequentialSettings = {
    'pin',
    'biometric',
    'database_encryption',
    'release_channel',
    'bank_connection',
    'bank_disconnect',
    'sync_device_remove',
    'online_backup_disconnect',
    'restore_backup',
    'reset_financial_data',
    'delete_financial_data',
  };

  static const Set<String> restartRequiredSettings = {
    'theme_engine',
    'database_encryption',
  };

  static bool requiresConfirmation(String settingId) =>
      consequentialSettings.contains(settingId);

  static bool requiresRestart(String settingId) =>
      restartRequiredSettings.contains(settingId);

  static bool allowsTemporaryUndo(String settingId) =>
      !requiresConfirmation(settingId) && !requiresRestart(settingId);

  static SettingsUndo<T> createUndo<T>(T previousValue, DateTime now) =>
      SettingsUndo(
        previousValue: previousValue,
        expiresAt: now.add(undoWindow),
      );
}

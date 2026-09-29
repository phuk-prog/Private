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
    'restore_backup',
    'reset_financial_data',
    'delete_financial_data',
  };

  static bool requiresConfirmation(String settingId) =>
      consequentialSettings.contains(settingId);

  static SettingsUndo<T> createUndo<T>(T previousValue, DateTime now) =>
      SettingsUndo(
        previousValue: previousValue,
        expiresAt: now.add(undoWindow),
      );
}

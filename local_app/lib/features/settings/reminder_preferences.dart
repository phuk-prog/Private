class ReminderPreferences {
  final bool enabled;
  final bool quietHoursEnabled;
  final int quietHoursStart;
  final int quietHoursEnd;
  final Set<String> categories;
  final List<int> hoursBefore;

  const ReminderPreferences({
    this.enabled = false,
    this.quietHoursEnabled = false,
    this.quietHoursStart = 22,
    this.quietHoursEnd = 7,
    this.categories = const {'payments'},
    this.hoursBefore = const [24],
  });

  ReminderPreferences copyWith({
    bool? enabled,
    bool? quietHoursEnabled,
    int? quietHoursStart,
    int? quietHoursEnd,
    Set<String>? categories,
    List<int>? hoursBefore,
  }) => ReminderPreferences(
    enabled: enabled ?? this.enabled,
    quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
    quietHoursStart: quietHoursStart ?? this.quietHoursStart,
    quietHoursEnd: quietHoursEnd ?? this.quietHoursEnd,
    categories: categories ?? this.categories,
    hoursBefore: hoursBefore ?? this.hoursBefore,
  );

  static const Set<String> supportedCategories = {
    'payments',
    'debts',
    'low_balance',
    'backup',
  };

  static const Set<int> standardHours = {0, 1, 6, 24, 48, 72, 168};

  static bool validHours(List<int> values) =>
      values.isNotEmpty &&
      values.toSet().length == values.length &&
      values.every((value) => value >= 0);

  bool get hasValidQuietHours =>
      quietHoursStart >= 0 &&
      quietHoursStart <= 23 &&
      quietHoursEnd >= 0 &&
      quietHoursEnd <= 23;

  bool get hasValidCategories =>
      categories.isNotEmpty && categories.every(supportedCategories.contains);

  bool get usesCustomTiming =>
      hoursBefore.any((value) => !standardHours.contains(value));
}

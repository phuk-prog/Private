class ReminderPreferences {
  final bool enabled;
  final bool quietHoursEnabled;
  final Set<String> categories;
  final List<int> hoursBefore;

  const ReminderPreferences({
    this.enabled = false,
    this.quietHoursEnabled = false,
    this.categories = const {'payments'},
    this.hoursBefore = const [24],
  });

  ReminderPreferences copyWith({
    bool? enabled,
    bool? quietHoursEnabled,
    Set<String>? categories,
    List<int>? hoursBefore,
  }) => ReminderPreferences(
    enabled: enabled ?? this.enabled,
    quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
    categories: categories ?? this.categories,
    hoursBefore: hoursBefore ?? this.hoursBefore,
  );

  static const Set<int> standardHours = {0, 1, 6, 24, 48, 72, 168};

  static bool validHours(List<int> values) =>
      values.isNotEmpty &&
      values.toSet().length == values.length &&
      values.every((value) => value >= 0);

  bool get usesCustomTiming =>
      hoursBefore.any((value) => !standardHours.contains(value));
}

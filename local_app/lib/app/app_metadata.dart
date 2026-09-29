// Shared visible release identity. CI assigns each signed Android build a
// monotonically increasing versionCode, which the updater reads at runtime.
const String appDisplayVersion = '0.0.5';
const int appBuildCode = int.fromEnvironment(
  'MONEY_CALENDAR_BUILD_CODE',
  defaultValue: 5,
);
const String androidPackageId = 'uk.local.moneycalendar.money_calendar';
const int currentDatabaseSchemaVersion = 9;

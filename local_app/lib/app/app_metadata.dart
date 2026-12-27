// Release identity is injected from pubspec.yaml by CI for trusted builds.
// Non-release/dev execution intentionally uses an unmistakable fallback.
const String appDisplayVersion = String.fromEnvironment(
  'MONEY_CALENDAR_VERSION_NAME',
  defaultValue: '0.0.0-dev',
);
const int appBuildCode = int.fromEnvironment(
  'MONEY_CALENDAR_BUILD_CODE',
  defaultValue: 0,
);
const String androidPackageId = 'uk.local.moneycalendar.money_calendar';
const int currentDatabaseSchemaVersion = 10;

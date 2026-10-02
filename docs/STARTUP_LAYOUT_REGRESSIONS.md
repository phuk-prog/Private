# Money Calendar — Historical Startup & Layout Regressions

Last reviewed: 27 September 2026

These named scenarios preserve failures that occurred during Money Calendar development. They are regression requirements, not descriptions of current known failures.

## MC-START-01 — Eager five-tab startup termination

**Historical symptom:** constructing/loading all five primary destinations during startup could terminate or crash the Android app before the Calendar became usable.

**Required invariant:** cold startup must build only the shell and the initially selected Calendar branch; inactive heavy branches remain lazy until selected.

**Current automated evidence:** `startup_smoke_test.dart` verifies completed onboarding reaches Calendar without exception and reuses the single startup financial snapshot. Page smoke tests retain lazy-tab coverage.

**Still required in Android execution:** repeat cold starts on minimum/mid/current API levels with empty and large synthetic histories, then open all five tabs one by one and verify no startup crash, ANR or unexpected full-snapshot duplication.

## MC-LAYOUT-01 — Layout picker rebuild freeze

**Historical symptom:** applying a layout while the Appearance route was still closing could freeze/rebuild at the wrong time.

**Required invariant:** applying a layout must close the Appearance surface first, wait for Flutter's completed route/frame transition, then rebuild application appearance. Never depend on a fixed millisecond delay.

**Current source protection:** layout application waits on `WidgetsBinding.instance.endOfFrame` rather than the former fixed 80 ms timing workaround.

**Still required in Flutter/Android execution:** repeatedly switch among all 16 layouts, including rapid changes, wide presets and large text, and verify navigation remains responsive with finance state unchanged.

## MC-START-02 — Startup frame-settling timeout

**Historical symptom:** startup/widget tests could fail or hang when they relied on broad `pumpAndSettle` behavior while timers/animations/background startup work remained active.

**Required invariant:** startup tests should use deterministic bounded pumps for the first usable frame whenever possible; background/periodic work must not be required before Calendar interaction is available.

**Current automated evidence:** the completed-onboarding startup test uses bounded pumps and asserts the first usable Calendar frame and exactly one full financial-snapshot load.

**Still required:** profile/device tests must measure first usable Calendar frame independently from deferred backup/diagnostic work.

## Regression handling rule

If one of these symptoms reappears, identify it by the scenario ID above before creating a new workaround. Do not hide a regression with retries, arbitrary delays, eager preloading or disabled checks. Record the failing commit/device conditions and add or strengthen the smallest deterministic regression test that reproduces it.

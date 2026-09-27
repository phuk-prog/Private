# Startup and Layout Regression Scenarios

This file preserves known Money Calendar reliability failures as named regression
scenarios. When a similar symptom returns, compare it against these scenarios before
assuming the root cause is the same.

## MC-STARTUP-001 — eager five-tab startup termination

**Historical symptom:** Android could terminate or appear to crash while the main shell
was opening because Calendar, Recurring, Balance, Debts and Settings were all being
constructed eagerly during cold start.

**Current prevention:**
- Calendar is the only primary destination mounted initially.
- Recurring, Balance, Debts and Settings are added to the IndexedStack only after first
  selection.
- The startup database preparation/snapshot work is performed before the shell is shown.

**Regression coverage:**
- `page_smoke_test.dart` — `cold start keeps heavy tabs lazy and repeated navigation stays stable`.
- `startup_smoke_test.dart` — completed onboarding opens Calendar first.

**Failure signature to check:** if startup fails before any secondary tab is selected,
inspect whether a navigation/layout refactor has reintroduced eager construction before
investigating the individual tab widgets.

## MC-LAYOUT-001 — layout-picker rebuild freeze

**Historical symptom:** applying a layout from the Appearance dialog could freeze or
stall Android when `MaterialApp` was rebuilt while the selector/settings route was
still active. A temporary fixed 80 ms delay reduced the symptom but depended on device
speed.

**Current prevention:**
- The layout choice is saved first.
- Appearance is dismissed.
- The outer workflow waits for the dialog route to finish and then waits for Flutter's
  actual `endOfFrame` boundary before rebuilding `MaterialApp`.
- There is no fixed millisecond timing workaround.

**Regression coverage:**
- `page_smoke_test.dart` — all 16 layouts are repeatedly rebuilt.
- `page_smoke_test.dart` — source regression assertion rejects the old
  `Duration(milliseconds:80)` workaround.

**Failure signature to check:** if a layout application stalls, verify route dismissal
and frame coordination first; do not add a larger arbitrary delay.

## MC-STARTUP-002 — startup test frame-settling timeout

**Historical symptom:** widget/bootstrap tests could wait indefinitely for
`pumpAndSettle` because startup work or post-frame tasks continued scheduling frames.

**Current prevention:**
- startup smoke tests use bounded explicit pumps where the first usable frame is the
  assertion target,
- automatic Safety Backup is deferred to Flutter idle priority and a database worker,
- startup phase work records privacy-safe breadcrumbs rather than relying on an
  unbounded settling loop.

**Regression coverage:**
- `startup_smoke_test.dart` — fresh and completed-onboarding startup paths use explicit
  frame advancement.
- automatic backup worker tests verify the heavy backup path is isolated from the UI.

**Failure signature to check:** if a startup test times out, identify the component
continuing to schedule frames; do not replace the timeout with a longer unbounded wait.

## Investigation rule

These scenarios document symptoms and proven historical causes, not a license to force
new failures into an old diagnosis. For a recurrence, capture the current startup phase,
local privacy-safe diagnostic type, changed commit and affected lifecycle point before
choosing a fix.

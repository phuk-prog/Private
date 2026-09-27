# Accessibility Device Acceptance

Automated widget tests enforce Flutter's Android tap-target, labelled-tap-target and text-contrast guidelines across the five primary destinations. The following checks remain part of release-device acceptance because they depend on Android accessibility services and real rendering.

## TalkBack

Run on a supported Android phone with TalkBack enabled and no financial production data:

1. Launch from a cold start. Confirm the app name, lock/recovery state and Calendar purpose are announced without exposing hidden financial content.
2. Move through Calendar, Forecast and Activity. Each day must announce its date, end-of-day balance or unknown state, event count, low-balance status and available actions.
3. Navigate Calendar → Recurring → Balance → Debts → Settings. Selected navigation state must be announced.
4. Open and close every edit flow. Fields require meaningful labels, validation errors must be reachable, and destructive actions must identify what will be deleted.
5. Lock/background the app. Underlying finance semantics must disappear while the privacy/lock overlay is active.
6. Enable large system text and repeat the five primary destinations. Controls must remain reachable without clipped financial values.
7. Enable Android Remove animations / Reduce motion and confirm Money Calendar does not reintroduce motion through its own preference.
8. Verify Forecast and low-balance states are understandable without colour alone.
9. On a hardware keyboard or switch-access device, traverse primary navigation and settings controls in a predictable order with a visible focus indicator.

Record device model, Android/API level, font scale and any failing control in the release verification notes. Do not use real financial data in screenshots or recordings.

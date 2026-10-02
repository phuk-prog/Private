# Android device, API and form-factor acceptance matrix

Use synthetic/demo finance data only. This matrix is required before a release
is called device-verified; widget tests are supporting evidence, not a
substitute for Android execution.

| Lane | Android/API | Form factor | Orientation | Accessibility / lifecycle | Required focus |
| --- | --- | --- | --- | --- | --- |
| Minimum | API 24 | compact phone | portrait | normal + large system text | cold start, onboarding, app lock, Calendar, Recurring, Balance, Debts, Settings, backup/restore preview |
| Mid | API 30 | phone | portrait + landscape | high contrast, Reduce Motion, background/resume, process recreation | navigation state, dialogs, date pickers, file-picker return, local database continuity |
| Target | pinned Flutter toolchain target SDK | current phone | portrait + landscape | normal + large text, screen privacy | full primary flows, update verification handoff, permissions, lifecycle |
| Wide | pinned target SDK | tablet / >= 1000 logical px | landscape + portrait fallback | large text, keyboard focus, high contrast | both wide-focused presets plus all five destinations |
| Physical profile | supported current Android device | representative phone | portrait | normal + large text | startup, month change, Forecast, long lists, layout switching, backup/import performance and jank |

For every lane record the app commit, Flutter version, Android version/API,
device/emulator model, logical resolution, density, font/display scale, selected
preset and result. A failure must use privacy-safe synthetic repro steps.

The release-critical lane must additionally install the previous trusted signed
build, create synthetic data, update in place to the candidate, verify package
and signer identity/data migration, create and restore a Recovery Backup, and
exercise reinstall/device-transfer recovery. Those install/update/restore steps
remain tracked by S15-03.

Process-recreation acceptance must confirm that app lock fails closed when
required, recovery-required state remains blocking, primary navigation/drafts
restore according to policy, and no financial write is repeated. Large-text
acceptance must include long currency values and every preset; status and
destructive meaning must remain understandable without colour alone.

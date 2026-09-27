# TalkBack acceptance — Money Calendar

Use this script on a real Android device or emulator with TalkBack enabled. Use synthetic/demo finance data only. Never capture real balances, payment names, PINs, Recovery Backup passphrases, bank credentials or other private financial data in screenshots, recordings or logs.

## Acceptance environment

Record the app commit, Android API level, device/form factor, orientation, display size, font size, high-contrast setting, Reduce Motion setting and selected Money Calendar preset. Run at least one normal phone portrait pass and one large-text pass. The broader release matrix remains tracked separately.

## Core acceptance rules

A pass requires all interactive controls to have meaningful spoken labels and roles; selected/expanded/disabled states to be announced; focus order to follow the visual/task order; focus to remain trapped in modal dialogs and return to a sensible control after close; financial values to include enough context to distinguish money in/out, current/projected balances and debt values; Calendar dates to announce date, end-of-day balance, event count and balance-check/low-balance state where applicable; validation and destructive confirmations to be understandable without colour; and no private content to remain operable behind the screen-privacy/app-lock overlay.

## Manual flow

1. **Onboarding.** Start from a fresh synthetic install. Traverse every page with swipe navigation, confirm the page heading and controls are announced in order, and complete setup without sight.
2. **App lock.** Enable a synthetic PIN, background/resume the app and confirm focus lands on the PIN field or biometric action. Verify the lock overlay hides underlying controls from TalkBack. After unlock, confirm focus returns to usable app content.
3. **Calendar.** Confirm month navigation, Today, zoom controls, opening/closing balances and every visible day cell have meaningful spoken context. Open a day and verify starting balance, each movement and ending balance are distinguishable. Long-press a day and verify quick actions are named.
4. **Recurring.** Navigate to Recurring and complete a synthetic add/edit/pause/resume/duplicate/delete-with-Undo flow. Confirm form labels, direction, frequency, effective date, working-day rule, validation messages and popup actions are announced.
5. **Balance.** Add a synthetic account and perform a synthetic balance check. Confirm available cash, liabilities and net position are spoken as different concepts; connected-account restrictions must explain why an action is unavailable.
6. **Debts.** Add a synthetic debt, record a payment, update current balance, archive/reopen and inspect correction/payment history. Confirm opening balance, current amount owed, projected payments and balance corrections are not announced as the same concept.
7. **Settings.** Traverse every settings category. Confirm switches, dropdowns, selected values and destructive/security controls announce state and consequences. Change a safe appearance preference and confirm focus remains predictable.
8. **Backup and restore.** Open Backup & sync, inspect Safety Backup and Recovery Backup controls, and enter the restore flow using a synthetic backup. Confirm backup type, encryption/passphrase expectations, compatibility/count preview and final destructive replacement confirmation are spoken before any restore.
9. **Layout picker.** Open the 16-preset picker. Confirm each preview has a useful name/selection state, keyboard/TalkBack focus does not enter decorative demo-only elements unnecessarily, and applying/cancelling returns focus predictably.
10. **Validation and errors.** Trigger representative empty/invalid account, recurring, debt, PIN, backup-frequency and Recovery passphrase errors. Confirm the error is announced, identifies the field/problem and moves or retains focus where correction can begin.
11. **Dialogs and destructive actions.** Exercise recurring/debt deletion, financial reset and other available destructive confirmations with synthetic data. Confirm Cancel/destructive actions are unambiguous, focus cannot escape behind the dialog and focus returns sensibly after dismissal.
12. **Dynamic changes.** Trigger save success/failure, Undo, backup completion and a finance recalculation. Confirm critical outcomes are announced or remain discoverable without relying on a brief visual-only colour/snackbar cue.

## Result record

For each step record **Pass**, **Fail** or **Blocked**, the exact app commit, device/API/configuration and a short privacy-safe observation. A failure needs the control/surface, spoken output or missing state, expected output, and reproducible steps using synthetic data. Do not attach private user data. Any blocker affecting finance correctness, app lock/privacy, destructive confirmation, restore, or navigation is release-blocking until resolved and re-tested.

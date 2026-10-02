# Money Calendar — Full App Audit Review Queue

Date: 2026-09-26

## Approved online-feature UX decisions — 29 September 2026

- Keep Money Calendar local-first and fully usable offline.
- Allow tightly scoped networking only for app updates, read-only banking and same-Wi-Fi device sync; no analytics, ads, telemetry or background tracking.
- Settings structure: **Backup & recovery**, **Connections**, **Updates**.
- Connections owns Home Wi-Fi pairing/device management and read-only connected banking.
- Wi-Fi pairing: QR/one-time code, explicit fingerprint confirmation, authenticated encryption, Sync now/open-app sync, Forget/Re-pair, no persistent background service initially.
- Banking: provider-independent architecture, Moneyhub first, read-only only, refresh on app open/manual Refresh, review-first reconciliation with optional trusted auto-correction.
- Updates: one-button signed flow from Check → release notes → download → verify → verified Safety Backup → Install; manual APK remains Advanced fallback.
- Do not embed GitHub tokens, Moneyhub secrets or bank credentials in the APK. Real update/banking buttons may be exposed only when their secure endpoint/provider configuration exists and the action can complete.

All 200 findings from the completed 16-section full app audit have been approved for implementation. There are currently no undecided audit items in this review queue.

Approved audit work is preserved in `docs/MONEY_CALENDAR_APPROVED_AUDIT_BACKLOG.md`.

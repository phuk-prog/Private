# Money Calendar — Master Upgrade Register

Date: 2026-09-26  
Baseline source of truth: `main` at `9e49ce06d51461c0cd6ea66fe5fde39e37c9928d`  
Planning branch: `roadmap-code-ready`  
Release metadata is frozen at Money Calendar 0.05 / Android build 5 / Flutter `0.0.5+5`.

## Purpose

This register is the deduplicated planning index for Money Calendar. It combines:

- the approved product roadmap;
- current implementation evidence on GitHub;
- the existing 20-task code-readiness plan;
- missing approved requirements found during cross-checking; and
- additional product/UX/architecture/testing improvements found during the deeper audit.

A row is an **upgrade package**, not one tiny feature. Detailed roadmap requirements remain authoritative inside the relevant package.

## Status definitions

- **DONE** — implemented in current `main` and should be preserved/regression-tested rather than rebuilt.
- **PARTIAL** — useful implementation exists, but the approved end-state is not complete.
- **PLANNED** — approved requirement, not yet materially implemented as an end-to-end feature.
- **NEWLY APPROVED** — post-audit recommendation approved on 2026-09-26; planned work, not a claim of implementation.

## Summary

| Status | Packages |
|---|---:|
| DONE | 13 |
| PARTIAL | 12 |
| PLANNED | 20 |
| NEWLY APPROVED | 10 |
| **Total** | **55** |

There are therefore **42 approved packages that still need work**: 12 partial + 20 planned + 10 newly approved audit recommendations. All post-audit recommendations in this register are now approved.

---

## DONE — preserve and regression-test

### D01 — Local-first encrypted authoritative database
Encrypted local SQLite remains authoritative; finance use works without cloud dependence. Preserve database-key handling, migration compatibility and offline-first behavior.

### D02 — PIN, biometric and lifecycle-lock foundation
4/6-digit PIN, Argon2id verifier path, legacy verifier migration, secure storage, failed-attempt throttling, biometric fallback and lifecycle locking are implemented foundations.

### D03 — Screen privacy foundation
Screen/recent-app privacy exists, persists correctly, and defaults off. Preserve the explicit opt-in default.

### D04 — Privacy/network/secret CI guardrails
Current CI rejects unapproved INTERNET/network/telemetry code, broad storage/media/location/contact permissions, committed signing key material and obvious hard-coded signing credentials.

### D05 — Android identity, signing and update-verification foundation
Permanent package identity, signing identity, signer digest verification, version/build checks and downloaded-APK verification foundations exist.

### D06 — Reproducible dependency foundation
Flutter dependencies are locked and CI enforces the committed lockfile.

### D07 — Exact financial amount parsing
Interactive finance editors use exact decimal-to-minor-unit parsing rather than floating-point money conversion. Preserve rejection of unsupported fractional precision.

### D08 — Calendar core interaction upgrade
Visible end-of-day totals, full-week normal view, pinch zoom/pan, accessible zoom controls, progressive detail, event indicators, future-day distinction, Today/recenter, long-press actions and Calendar semantics are implemented.

### D09 — Sixteen structurally distinct layout presets
All 16 approved presets exist with meaningful variation in navigation, calendar structure, add-button placement, geometry, light/dark treatment and wide-screen intent. Phone/wide navigation fixes are already present.

### D10 — Provider-neutral connected-banking semantics foundation
Typed provider-neutral bank persistence, pending/booked separation, booked-balance reconciliation foundations, provenance, ordering, consent lifecycle and disconnect behavior exist without live credentials being enabled.

### D11 — Banking-aware backup/restore safety foundation
Portable copies sanitize device/banking connection state; restore preserves imported history while requiring reconnection and has regression coverage.

### D12 — Recurring/debt calculation foundation
Recurring working-day behavior, custom recurrence intervals, historical occurrence preservation foundations, debt repayment overrides, payoff projection and final-payment capping exist.

### D13 — Local diagnostics and safe UI recovery
Privacy-conscious local error capture and safe UI recovery exist and should remain non-fatal to finance operation.

---

## PARTIAL — implemented foundation, approved end-state incomplete

### P01 — Settings information architecture and appearance controls
Grouped settings, appearance controls and many required options exist, but Settings is still too concentrated in one large screen/dialog flow. Full category pages, exact Apply/Cancel live preview behavior and complete appearance subgroups remain.

### P02 — Financial forms, validation and unsaved-change protection
Exact parsing and some unsaved-change dialogs exist, but validation is not yet a shared form system with consistent inline field errors, validity state, first-error focus and Save/Apply gating.

### P03 — History, audit and safe Undo
Audit history and several local Undo behaviors exist, but there is no complete durable History & Undo Centre or exact snapshot/compensating-action model. Recurring/debt deletion reconstruction risks remain.

### P04 — Backup/recovery system
Safety Backups, Recovery Backups, restore preview/rollback and automatic safety backup foundations exist. Still needed: robust reopen/integrity/semantic/checksum verification, backup health, unified bounded retention, change-aware Recovery Backup, user-selected automatic Recovery Backup destination and bounded-memory export.

### P05 — Accounts, balance checks and reconciliation
Cash/liability account concepts, balance entries, bank provenance and reconciliation storage exist. Still needed: Calendar inclusion policy, long-term-asset separation, fresh-vs-carried provenance UX, full per-account reconciliation state, manual-vs-connected verification distinction and inherited per-account thresholds.

### P06 — Calendar day detail and Activity
Day breakdown, Activity and filtering foundations exist. Still needed: deterministic per-event running balances with full source/account actionability, complete day grouping/totals, transfer classification and the approved final detail model.

### P07 — Debt dashboard and detail experience
Current debt UI already shows outstanding values, payoff timing, future schedule, recorded payments and corrections. It still needs dedicated dashboard/detail/editor separation, approved summary metrics/sorts and advanced debt modeling.

### P08 — Onboarding
Current onboarding explains privacy, balances, recurring rules, accounts, debt, backup and appearance. It does not yet implement the approved Start fresh / Restore / Import first choice, restore-before-device-security flow, or the complete skippable multi-account initial setup.

### P09 — Import workflow
Excel parsing, validation, preview, safety backup and rollback foundations exist. It still behaves as a legacy replacement workflow rather than the full batch-based merge/reconcile Import Centre.

### P10 — App Health and Offline Help
Basic help, technical information, database verification and diagnostics export exist. Full App Health coverage and searchable contextual Offline Help remain.

### P11 — Update experience
Version/channel settings and package/signer/version verification foundations exist. The approved pre-install screen still needs release notes, migration impact, compatibility, verified pre-update backup state and stronger Stable/Test workflow presentation.

### P12 — Accessibility and adaptive layouts
Calendar semantics, high contrast, reduced animation, responsive phone fixes and two wide-focused layouts exist. A complete 48dp floor, maximum text-scaling validation, keyboard/focus behavior, screen-reader coverage and adaptive list-detail behavior across the app remain incomplete.

---

## PLANNED — approved and still to implement

### A01 — Shared financial-record classification
One deterministic source for income, spending, transfer, balance correction, liability payment and planned/actual classification, reused by Calendar, reports, import and reconciliation.

### A02 — Calendar account inclusion, filtering and thresholds
Per-account Include in Calendar available cash, optional Calendar account filter, account-type defaults and per-account low-balance threshold inheritance.

### A03 — Safe-to-spend and planning-period engine
Conservative Safe-to-spend, explicit overrides, Calendar-month/payday-cycle planning and user-selected payday source.

### A04 — Recurring dashboard/detail/editor upgrade
Dedicated Add/Edit pages, item detail, Due soon/Later/Paused/Ended groups, monthly in/out/net summary, Fixed/Estimated, account assignment, per-occurrence exceptions and notice/reminder metadata.

### A05 — Advanced debt model
Optional APR, interest, fees, promotional periods, variable minimum-payment rules, factual sorts and non-mutating extra-payment scenario comparisons.

### A06 — Forecast scrubber and direct What-if entry
Interactive exact-date balance scrubber, threshold/balance-check markers, payday range and direct scenario entry.

### A07 — Full Settings pages and live appearance workflow
Category hub plus dedicated pages, true live preview, exact Cancel restoration, visual-only Restore preset defaults, favourites/recent presets, per-preset overrides and optional automatic light/dark switching.

### A08 — Global search, Quick Add and navigation-state preservation
Local app-wide search/direct jump, layout-adaptive Quick Add, context preservation and correct Android Back behavior.

### A09 — Atomic linked transfers
Two-sided linked transfer records, idempotent matching, neutral principal treatment, cross-currency fee semantics and suggestion-only own-account detection.

### A10 — Goals, sinking funds, reserves and refunds/reimbursements
Virtual earmarks, reserve consumption/rollover, target/contribution planning, conservative STS treatment and refund/reimbursement lifecycle.

### A11 — Full multi-currency and FX model
Per-account/per-transaction ISO currency, base/reporting currency, isolated Calendar currency views, cross-currency transfer detail, dated FX history, manual offline rates and explicit missing-rate behavior.

### A12 — Import Centre
Traceable import batches, merge/reconcile default, rollback consequences, deterministic duplicates, possible-duplicate review, reusable profiles and CSV/OFX/QFX/CAMT support where feasible.

### A13 — Review Inbox, deterministic rules, splits, notes and tags
Ambiguous/unmatched review workflow, user-confirmed local rules, exact split preservation and universal notes/tags.

### A14 — Reports, watchlists and saved What-if scenarios
Actual-first reports, explicit planned overlays, watchlists, prior-period comparisons and saved hypothetical deltas with selective atomic Apply.

### A15 — Net Worth
Separate Net Worth page, manual assets/non-calendar liabilities, dated valuation history, linked debts and strict isolation from Calendar cash.

### A16 — Encrypted local attachments
Receipt/file attachment support encrypted locally by default, with any future cloud storage separately opt-in and device-encrypted.

### A17 — Alerts Centre and local-only notifications
In-app alerts independent of OS permission, optional local notifications, generic private lock-screen content by default, snooze/dismiss/handle actions and no cloud push.

### A18 — Same-WiFi sync and pairing
QR/one-time-code pairing, per-device cryptographic identity, foreground-only sync, Safety Backup before incoming data, record/delta sync, conflict review and paired-device management.

### A19 — Security/privacy upgrades
Re-authentication before sensitive settings changes, separate privacy-screen timing from lock timing, and optional Hide amounts mode with temporary authenticated reveal.

### A20 — Household sharing
Optional explicit shared subsets, per-member/device cryptographic identity, end-to-end encryption, private device/security data boundaries and explicit add/remove/revocation behavior.

---

## NEWLY APPROVED — post-audit recommendations

### N01 — Modularize the large feature files — APPROVED 2026-09-26
Break up the very large Calendar, Database, Settings and layout files; remove feature dependence on `part of main.dart` over time. Keep finance behavior unchanged while reducing blast radius.

### N02 — Introduce clear repositories/controllers/domain services — APPROVED 2026-09-26
Separate persistence, finance rules, view state and presentation so screens stop owning too much database/business logic. Prefer small internal abstractions before adopting a heavy state-management dependency.

### N03 — Canonical typed transaction metadata — APPROVED 2026-09-26
Define one durable transaction record vocabulary for payee/display name, original description, amount/currency, account, category, tags, notes, planned/actual, pending/booked, review/reconciliation state, source, transfer/recurring/import linkage and attachment state.

### N04 — Shared finance field/component and content-design system — APPROVED 2026-09-26
Create reusable money/date/account/category controls with prefix/suffix formatting, inline errors, hints and consistent terminology. Perform a dedicated copy pass on labels, helper text, confirmations and empty/error messages.

### N05 — Semantic design-token + layout-recipe architecture — APPROVED 2026-09-26
Separate visual tokens (surface/color/type/spacing/borders/motion) from structural recipes (navigation/header/calendar/list/detail). Preserve the 16 distinct experiences without duplicating finance logic.

### N06 — Golden/visual regression matrix for all presets — APPROVED 2026-09-26
Automated screenshots for all 16 presets across representative phone, landscape/wide and large-text conditions, with overflow and accessibility checks.

### N07 — Large-data performance, lazy lists and isolate policy — APPROVED 2026-09-26
Add synthetic long-history/import/forecast benchmarks, lazy/paginated querying/rendering for large lists and use short-lived isolates only for measured CPU-heavy work. Keep database mutation serialized.

### N08 — Stronger invariant and fault-injection testing — APPROVED 2026-09-26
Add property/invariant tests for finance calculations plus injected failures around migrations, backup, restore, import, sync and scenario Apply to prove rollback/atomicity.

### N09 — Foreground lifecycle coordinator — APPROVED 2026-09-26
Coordinate app resume/lock/privacy/backup/sync/update checks through one lifecycle boundary to avoid duplicate triggers and finance-state races while preserving the no-persistent-background-service rule.

### N10 — Stronger build provenance and supply-chain reporting — APPROVED 2026-09-26
Consider SBOM generation, dependency vulnerability reporting, artifact provenance and less manually version-specific CI checks while retaining strict signer/package/version/permission enforcement.

---

## Recommended execution order

1. Preserve DONE items with regression tests.
2. Resolve safety/data-risk PARTIAL items first: P02, P03, P04, P05.
3. Before large feature migrations, implement N01/N02 only as far as needed to reduce risk.
4. Lock canonical financial data semantics: A01, A02, A09, A11 and N03.
5. Complete planning/finance features: A03, A04, A05, A10.
6. Complete core UX: A06, A07, A08 and the remainder of P01/P06/P07/P08/P12.
7. Complete data workflows: A12–A16.
8. Complete recovery/integration: A17–A20 plus remaining P04/P10/P11.
9. Implement N04–N10 where they materially improve confidence/maintainability; all are approved planning work.
10. Version/build/release changes remain a separate explicit future action.

## Non-negotiable invariants

- No silent change to finance semantics.
- No loss or duplication of user money records during migration.
- No ads, analytics, telemetry, hidden remote services or cloud AI categorisation.
- Optional network features must not make manual/offline finance operation dependent on a network.
- Original monetary values/currencies remain authoritative.
- Transfers/corrections/liability payments must not distort spending.
- Destructive and migration-sensitive changes require preview/recoverability appropriate to their risk.
- Accessibility overrides decoration.
- Current package/signing identity must be preserved.
- No release/version bump while this register is being implemented unless separately approved.

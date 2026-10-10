# Money Calendar — Approved Audit Implementation Backlog

Date: 2026-09-26

All findings below came from the completed 16-section full app audit and were approved for implementation on 2026-09-26. This file preserves the approved audit work after removal from the active review queue.

Current-state notice (2 October 2026): historical progress sections, counters, PR references and deferred/source-only instructions below describe their dated snapshots. Use `MONEY_CALENDAR_AUDIT_STATE.json` for changing item status and `../MONEY_CALENDAR_CONTEXT.md` for current execution policy. The state snapshot checked on 2 October records 39 not yet implemented and 99 not yet verified; a successful CI run does not by itself close every outstanding audit requirement. The user now authorizes merging the current update automatically after its exact head passes all required checks and signed APK verification/delivery gates; older no-merge instructions do not govern that authorized update.


## Priority 0 — Upload-efficiency and modularisation foundation

This user-approved engineering improvement must be completed **before continuing ordinary audit implementation**, because it reduces the size, conflict risk and review cost of nearly every later automated change. It is implementation infrastructure and does **not** add to or subtract from the original 200-audit-item counts.

Work in this order:

1. **Separate static audit specification from changing audit state.** Keep this approved backlog mostly immutable. Add a small machine-readable audit-state/checkpoint file for per-item implementation/verification state, counters, latest commit and current stage. Stop appending routine batch history to this large backlog/context.
2. **Split the highest-change large UI files at stable feature boundaries without changing behaviour.** Prioritise Calendar (~99 KB), Settings (~74 KB) and layout/theme code (~54 KB). Keep public behaviour and financial rules unchanged; initially use conservative Dart parts/imports where that avoids risky rewrites.
3. **Split oversized tests alongside their domains.** Prioritise the large database test file (~95 KB) and other repeatedly edited broad smoke suites so small changes update focused tests rather than monolithic files.
4. **Modularise the database layer only behind existing financial/migration tests.** Split by real responsibilities (migrations, finance snapshot/repositories, recurring, debts, preferences, backup/audit) rather than arbitrary file size. Do not combine this refactor with financial-rule/schema changes.
5. **Then resume the approved audit backlog** using smaller independently changeable modules. Prefer focused file edits and atomic commits; avoid touching large static/context files unless their authoritative content genuinely changes.

Acceptance criteria for this foundation:
- routine implementation batches update the small state/checkpoint file instead of rewriting the ~134 KB approved backlog;
- the large Calendar/Settings/layout files are decomposed into cohesive units with no user-visible behaviour change;
- database modularisation preserves schema, migrations and financial invariants and is covered by existing/focused tests;
- CI/build paths and imports remain deterministic;
- rollback is possible as coherent commits;
- full deferred verification remains required before any refactor is considered verified.

See `docs/MONEY_CALENDAR_UPLOAD_EFFICIENCY_PLAN.md` for the implementation boundaries and sequencing.

## Reconciled progress — 27 September 2026

Reviewed development branch: `audit-implementation-source-only`, source commit [`eb7d289`](https://github.com/phuk-prog/Private/commit/eb7d28979ce41086789a6f5444e2ff6de68a3d44).

**200 audit items: 33 complete, 84 partial, 83 open/unverified. Remaining: 167.**

- Complete means the requested implementation is present with focused test evidence or direct structural inspection and passing CI. It does not mean merged, released, or Android-device acceptance-tested.
- Partial means relevant work exists but the original requirement or explicitly required verification is incomplete.
- Open/unverified means there is no sufficient evidence to close the item. It must not be reported as definitely untouched.
- Partial and open/unverified items retain unchecked boxes. Count remaining as all unchecked items.
- These are the original 200 audit entries, including overlapping requirements; they are not 200 equally sized or independent features.
- All 16 sections still contain remaining work.
- The reviewed source passed [CI run 36337395557](https://github.com/phuk-prog/Private/actions/runs/36337395557): 198 unit/widget tests, analysis, and the Android debug verification build. Signing/release jobs were skipped on this PR run.
- Test-only run 36337110875 reproduced both linked-debt partial-write cases and the root-dialog privacy gap (195 existing tests passed). The reviewed source fixes all three regressions.
- GitHub checks at reconciliation time: `main` at `c88b7b8f771bd06cca366537322ee83a1e59fffa` is unprotected; the repository ruleset list is empty; [PR #22](https://github.com/phuk-prog/Private/pull/22) is open and draft.
- This reconciliation does not replace the final 16-section re-audit or device/release acceptance checks.

| Section | Total | Complete | Partial | Open / unverified | Remaining |
|---|---:|---:|---:|---:|---:|
| 1 | 8 | 5 | 2 | 1 | 3 |
| 2 | 11 | 3 | 4 | 4 | 8 |
| 3 | 10 | 4 | 5 | 1 | 6 |
| 4 | 13 | 0 | 9 | 4 | 13 |
| 5 | 17 | 0 | 6 | 11 | 17 |
| 6 | 17 | 1 | 8 | 8 | 16 |
| 7 | 17 | 2 | 6 | 9 | 15 |
| 8 | 19 | 4 | 8 | 7 | 15 |
| 9 | 22 | 9 | 6 | 7 | 13 |
| 10 | 9 | 0 | 5 | 4 | 9 |
| 11 | 9 | 0 | 7 | 2 | 9 |
| 12 | 9 | 2 | 4 | 3 | 7 |
| 13 | 8 | 0 | 1 | 7 | 8 |
| 14 | 8 | 0 | 4 | 4 | 8 |
| 15 | 11 | 1 | 3 | 7 | 10 |
| 16 | 12 | 2 | 6 | 4 | 10 |
| **Total** | **200** | **33** | **84** | **83** | **167** |

Priority for continuation: unresolved P0 data-loss/security items, including restore/domain validation, sensitive async re-authentication and protected release controls. Do not reopen completed items without new evidence.

## Continuing implementation count — 27 September 2026

User-supplied baseline at `70cc856`: **103 not yet implemented / 167 not yet verified**.
This batch uploads S06-06, S13-07 and S15-06: **100 not yet implemented / 167 not yet verified**.
This is an implementation-upload counter, not a claim that partial acceptance or
verification gaps are closed. The historical reconciliation table above remains
at its stated reviewed commit. All three audit checkboxes remain unchecked.

Next smaller batch uploads S07-08: **99 not yet implemented / 167 not yet verified**.
It also fixes non-advancing counter loops encountered in the touched layout
previews, which could otherwise hang preview construction. No validation ran
for this batch, as explicitly requested; all changes remain unverified.

Next three-item source batch uploads S06-15, S04-10 and S10-04:
**96 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Preferences are batched per root rebuild; persistent caching and
streamed/device-calibrated backup export remain explicitly outstanding.
Restore preset defaults preserves accessibility. No checks ran.

Next three-item source-only test/accessibility batch uploads S11-09, S12-03 and S12-04:
**93 not yet implemented / 167 not yet verified** on the implementation-upload
counter. This batch adds tests/manual acceptance evidence only and changes no
finance logic, database schema, permissions or signing behavior. Checks remain deferred.

Next three-item custom-control accessibility batch uploads S11-01, S11-05 and S12-08:
**90 not yet implemented / 167 not yet verified** on the implementation-upload
counter. It adds explicit 48×48 custom hit bounds, selected/button semantics and
deterministic picker focus order. No finance/data/security behavior changes; checks remain deferred.

Next three-item appearance consistency/performance batch uploads S09-19, S10-06 and S13-08:
**87 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Appearance controls now use deterministic live root refresh, approved
group ordering, and a regression that prevents visual rebuilds from decoding finance again. Checks remain deferred.

Next three-item dependency/provenance batch uploads S14-02, S15-07 and S16-07:
**84 not yet implemented / 167 not yet verified** on the implementation-upload
counter. It adds a standard-library dependency policy gate, deterministic
CycloneDX SBOM evidence and carries the SBOM into signed-release artifacts. Live vulnerability/license data and signed provenance remain deferred.

Next two-item UI consistency/accessibility batch uploads S11-06 and S12-07:
**82 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Preset theming now covers additional Material control families and
low-balance day detail has explicit icon/text status independent of colour. Checks remain deferred.

Next three-item device/layout stress batch uploads S12-05, S15-04 and S15-10:
**79 not yet implemented / 167 not yet verified** on the implementation-upload
counter. It adds all-preset large-text/wide source coverage, repeated lifecycle/
zoom/layout stress and an explicit Android API/form-factor acceptance matrix. Device execution remains deferred.

Next three-item form/accessibility batch uploads S09-20, S11-04 and S12-09:
**76 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Recurring/Debt forms now use inline focused validation with semantic live
regions, and widget coverage includes a persisted Recurring create/delete/Undo flow. Checks remain deferred.

Next three-item wide/focus/contrast batch uploads S10-07, S11-07 and S12-06:
**73 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Wide presets gain a pinned landscape workspace, rail/drawer focus groups
are explicit, and rendered high-contrast checks cover all 16 presets. Checks remain deferred.

Next three-item Calendar interaction/matrix batch uploads S08-05, S08-07 and S08-18:
**70 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Production pinch/page-scroll ownership is explicit and the synthetic
Calendar matrix now spans all presets, core balance states, month shapes and zoom ownership. Checks remain deferred.

Next three-item navigation/design/async batch uploads S07-14, S10-09 and S11-02:
**67 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Navigation resize/Back regressions, structural design tokens and a shared
keyed async-action guard are now source-implemented. Checks remain deferred.

Next three-item Back/navigation-safety batch uploads S07-04, S07-05 and S07-09:
**64 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Contextual history, dirty-editor PopScope protection and explicit Android
predictive-Back opt-in are now source-implemented. Checks/device acceptance remain deferred.

Next three-item route/pageless batch uploads S07-06, S07-13 and S07-17:
**61 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Substantial Settings categories are route-backed, lock coverage includes
those routes, and full pages share the Reduce-Motion-aware route policy. Checks remain deferred.

## Batch-upload mode — 27 September 2026

The user requested all pending implementation uploads before checks. PR #23 is draft. The workflow skips automatic CI only for draft PRs from `audit-implementation-source-only`; marking this PR ready for review triggers the full pipeline. Other PRs, main pushes and manual dispatches retain checks. Keep uploaded-but-unverified items unchecked and separate from the 33 verified completions. Do not merge main or publish a release.

## Completion rule

After the approved audit backlog is implemented, run the complete 16-section full app audit again from the current GitHub `main` state. Re-check security/privacy, data safety, financial correctness, backup/restore, sync, startup, navigation, every page, layouts/themes, controls, accessibility, performance, dependencies, tests/CI and updates/releases. Do not treat implementation as complete until the re-audit is clean or every remaining finding is explicitly documented and prioritised.

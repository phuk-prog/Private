# Audit backlog triage — 29 November 2026

Scope: the 99 audit items in `MONEY_CALENDAR_AUDIT_STATE.json` that are not yet
`verified` (54 uploaded, 26 open, 19 partial). Item text comes from the approved
backlog (`docs/MONEY_CALENDAR_APPROVED_AUDIT_BACKLOG.md`, removed in commit
`0c7bf33`; recover with `git show 0c7bf33^:docs/MONEY_CALENDAR_APPROVED_AUDIT_BACKLOG.md`).
Priorities (P0/P1/P2) are the backlog's own.

Change made with this triage: **S02-10** moved `open` -> `partial`. `database.dart`
is split into `lib/database/{schema,sync,bank,backup}.dart` (5,661 -> ~2,780 lines);
recurring, debt, preferences and snapshot code are still in the main file.
Counts stay at 45 not implemented / 99 not verified.

## Tier 1 — Verify first: 10 P0 `uploaded` items (no new code)

Safety-critical and already implemented. They need verification on an exact CI head,
not more code. The full local suite (356 tests), analyzer and coverage gate pass on the
current branch, so a green CI run on PR #49 can close them, provided each item's own
evidence (tests named in the backlog) is confirmed in that run.

S02-03 restore validation, S03-03 recurring/bank-match suppression, S04-01 verified
Safety Backup before destructive actions, S04-02 no recovery claim without verified
rollback, S04-04 strict Excel row validation, S05-04 sync atomicity, S05-08 verified,
atomic sync apply, S07-04 Back semantics, S07-05 unsaved-edit protection,
S09-10 fail-safe PIN/security-state changes.

## Tier 2 — Verify next: 44 P1/P2 `uploaded` items

Same treatment, lower risk. Group by theme so one targeted CI/test review closes each:

- Backup/recovery: S01-07, S02-11, S04-08, S04-10
- Startup/reliability: S06-08, S06-09, S06-10, S06-15
- Navigation/UI: S07-06, S07-13, S07-16, S07-17, S08-10, S08-12, S08-15, S08-18
- Settings/debts/appearance: S09-11, S09-16, S09-17, S09-19, S09-20, S10-04, S10-06
- Controls/accessibility/perf: S11-01..05, S11-08, S11-09, S12-06, S12-09, S13-05, S13-08
- CI/dependencies/release: S14-02, S14-06, S15-07, S15-08, S15-09, S15-10, S16-07, S16-11, S16-12
- Sync tests: S05-17

Caveats: S07-16 (process-death/state-restoration tests) and S06-08 (automatic backup
still starts immediately and uses synchronous DB work) have notes that read like
unfinished work. Check them before verifying rather than bulk-promoting.
S08-15 says "keep open" in its own note; read it first.

## Tier 3 — Implement next: small, repo-only, no device or admin access

Good next PRs, roughly in order:

1. **S10-08** (P1, open) store stable preset ids instead of list indices. Data-integrity
   risk if presets are ever reordered; needs a migration.
2. **S09-14** (P1, partial) define same-day recurring edit/pause/resume semantics + tests.
3. **S09-13** (P1, partial) remove irrelevant due-day/working-day combinations.
4. **S10-03** (P1, partial) deterministic preset defaults and override inheritance
   (pairs with S10-08).
5. **S14-04** (P1, partial) adversarial/resource-exhaustion Excel fixtures (decompression
   bombs, huge sheets); parser is a high-risk input.
6. **S02-08**, **S04-12**, **S06-12** (P1, partial) migration fixtures for every schema
   version, failure-injection and end-to-end bootstrap/recovery tests.
7. **S06-03** (P0, partial) bound current-month projection work so startup does not
   replay unbounded history. The only partial P0 that is plain code.
8. **S02-04** (P1, partial) finish relational integrity constraints/indexes.
9. **S02-10** (P2, partial) finish splitting `database.dart` (recurring, debts, preferences, snapshot).
10. **S10-01**, **S10-02**, **S08-06** (P1, partial) make presets and previews structurally
    real. Large UI work, lower risk to data.

## Tier 4 — Needs a decision or a larger design (multi-PR projects)

- **Database off the UI isolate:** S02-06, S06-01 (both P0/P1). Also unblocks S06-08.
  Touches every call site; do behind the new `lib/database/` modules.
- **Drift migration:** S02-07 (P1). Decide whether it is still wanted before S02-06.
- **Bounded/lazy snapshots:** S06-07 (P1).
- **Sync transport stack:** S05-05 (P0 pairing), S05-13, S05-15, S05-16, S05-11. A
  single design effort. Settings currently says sync is unavailable; none of these
  should ship piecemeal.
- **Navigation re-architecture:** S07-07, S07-10, S07-11, S07-12, S07-15.
- **Holiday dataset:** S03-07 (P1), needs a data-source decision.
- **Update/release system:** S16-04, S16-06, S16-08, S16-09, S16-10, S14-05
  (`open_filex` removal depends on the update flow design).

## Tier 5 — Blocked on access outside the repo

Cannot be completed from code alone:

- **GitHub admin:** S01-08 (protect `main`, currently unprotected), S16-03 (protected
  release-signing environment) — both P0/P1 and quick for a repo admin. Do these first.
- **Devices / profile builds:** S06-13, S06-14, S13-06 (profile-mode perf budgets),
  S15-02 (`integration_test/`), S15-03 (signed install/update/restore device tests).
- **Other:** S15-05 (all-16-preset goldens; code work, but baselines need a pinned render
  environment), S15-11 (PR #22 pinch logic; depends on that PR).

## Suggested order

1. Repo admin: S01-08, S16-03.
2. Get PR #49 CI green, then verify the Tier 1 items.
3. Tier 3 items 1-4 and 7 (S10-08, S09-14, S09-13, S10-03, S06-03).
4. Verify Tier 2 by theme.
5. Decide Tier 4 direction (isolate, sync, update system) before starting any of it.


## Settings task completion review — 13 December 2026

The current development baseline is PR #49 at
`43f0a1b77eee76b6434fef705fb11f1fd3c47e43`, with successful CI run #832
(`46309076023`). That run is baseline evidence, not proof of the changes in this
batch. The state map contains 101 verified, 54 uploaded, 25 open and 20 partial
items: 45 not yet implemented and 99 not yet verified. Earlier checkpoint totals
and device waivers remain historical records; none is silently converted into
current device or CI evidence.

This batch corrects settings destinations, health-check status and availability
messaging. It also extracts database preferences, Calendar grid/forecast views,
and focused settings modules. S02-10 remains partial because recurring/debt and
snapshot persistence still share the main database module. The sync transport,
notification scheduler and authenticated update feed remain separate projects.
No audit item is promoted before its own acceptance evidence is established.

New regression suites: `settings_health_test.dart` covers neutral/busy/success,
invalid results, failure/retry, duplicate checks and disposal; and
`settings_destinations_test.dart` covers every settings search entry, return
navigation and narrow/wide large-text reachability. Existing database, backup,
Calendar, update-verifier, security and accessibility tests remain required.

Local verification completed against source
`edd38ff36c4c014ec7e34b8ea3eea5fe8830c888`: all 381 Flutter tests and 14 Python
gate tests passed, formatting was clean and analysis found no issues. All 24
coverage gates passed, including 100% for the new health controller and 80.08%
for the extracted database preferences (80% minimum retained). The canonical
preflight has no blockers; source/fixture warnings were reviewed, and the broad
filename exclusions in its leftover scanner were supplemented with a source
scan. Independent review found no blocking defect. This is local verification,
not a new GitHub build, physical-device acceptance or signed APK delivery.

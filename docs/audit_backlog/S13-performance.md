# Section 13 — Performance

Evidence reviewed: [lib/features/recurring/recurring_tab.dart](../../local_app/lib/features/recurring/recurring_tab.dart), [lib/features/debts/debts_tab.dart](../../local_app/lib/features/debts/debts_tab.dart), [lib/features/calendar/calendar_tab.dart](../../local_app/lib/features/calendar/calendar_tab.dart), [lib/app/home.dart](../../local_app/lib/app/home.dart), [lib/database.dart](../../local_app/lib/database.dart).

- [ ] S13-01 · **P1 — Cache/batch Recurring next-occurrence calculations.** The Recurring page repeatedly generates holidays and up to ~1100 days of occurrences per rule during sort and row rendering, and calls the same calculation multiple times per item. Compute one bounded next-occurrence result per rule/change and reuse it.

  **S13-01 — Partial (implementation uploaded; checks pending):** Recurring now builds one shared bounded holiday preview window per screen build and computes each displayed rule's next occurrence once for sorting/rendering; the draft preview reuses the same window. Keep open until the deferred analysis/widget checks pass.
- [ ] S13-02 · **P1 — Stop reloading the complete financial snapshot after every small mutation.** `MoneyCalendarHome._refresh` performs a full snapshot reload and month reprojection after each financial change. Move to domain/range-scoped invalidation and incremental repository updates while keeping correctness tests.

  **S13-02 — Open / unverified:** Home._refresh still reloads the full snapshot after mutations.
- [ ] S13-03 · **P1 — Move integrity/diagnostic database scans off the UI isolate.** “Verify data” and Help/App health currently call database verification synchronously from UI flows; run integrity/foreign-key checks through the database worker with progress/cancellation-safe UI.

  **S13-03 — Open / unverified:** Integrity and diagnostic scans still execute synchronously on UI paths.
- [ ] S13-04 · **P1 — Cache debt projections and avoid rendering unbounded future schedules on every rebuild.** Debt cards can generate up to thousands of future payments per debt. Compute summaries lazily and page/expand the detailed future schedule on demand.

  **S13-04 — Partial (implementation uploaded; checks pending):** Debt cards now reuse payoff projections across UI-only rebuilds while the immutable financial snapshot objects are unchanged, clear the cache when the snapshot/day changes, and bound future-payment row construction to 24 entries at a time with explicit incremental expansion. Keep open until deferred analysis/widget/performance checks confirm the cache and paging behavior.
- [ ] S13-05 · **P1 — Use lazy list/sliver builders for potentially long finance/history pages.** Recurring, debts, activity/history and future-payment lists should not construct every row eagerly once realistic multi-year datasets exist.

  **S13-05 — Partial (implementation uploaded; checks pending):** Debt future schedules now render in 24-row increments and Forecast Upcoming expands in 80-item pages rather than eagerly constructing the full visible list. Other finance/history surfaces still need lazy/sliver conversion and deferred long-history profiling.
- [ ] S13-06 · **P1 — Enforce the profile-mode performance budgets defined in Section 6.** Measure startup, Calendar month change, first-open of each tab, long-list scrolling, Forecast, layout switching, backup/import and large-history interaction on representative real Android hardware/profile mode.

  **S13-06 — Open / unverified:** No enforced real-device/profile performance budget suite is present.
- [ ] S13-07 · **P2 — Add binary/app-size budgets.** Track APK/AAB size and native dependency growth; investigate regressions with Flutter size analysis so adding themes, native libraries or sync support cannot silently bloat releases.

  **S13-07 — Partial (implementation uploaded; checks pending):** Offline CI gates now enforce separate debug APK/release APK/AAB archive ceilings and uncompressed native-library totals per ABI, retaining JSON size inventories. Synthetic gate tests cover ABI separation, bundle paths, oversize archives and native growth. Initial ceilings are explicitly uncalibrated until a real build runs; see docs/QUALITY_GATES.md.
- [ ] S13-08 · **P2 — Profile theme/layout rebuild cost.** Applying appearance changes should not rebuild/reload finance state unnecessarily; verify that purely visual changes stay below frame/jank budgets.

  **S13-08 — Partial (implementation uploaded; checks pending):** Added a root-rebuild regression proving theme/accent/density changes reuse the already-loaded immutable financial snapshot and do not trigger another full snapshot decode. Real Android profile-mode frame/jank measurements and explicit timing budgets remain deferred.

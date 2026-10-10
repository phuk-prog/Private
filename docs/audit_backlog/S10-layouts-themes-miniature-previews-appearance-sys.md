# Section 10 — Layouts, themes, miniature previews & appearance system

Evidence reviewed: [lib/layout_designs.dart](../../local_app/lib/layout_designs.dart), [lib/features/settings/settings_tab.dart](../../local_app/lib/features/settings/settings_tab.dart), [lib/database.dart](../../local_app/lib/database.dart), [test/layout_designs_test.dart](../../local_app/test/layout_designs_test.dart).

- [ ] S10-01 · **P1 — Make all 16 presets genuinely different across the whole app, not just palette/navigation.** Calendar, Recurring, Balance, Debts and Settings should each use preset-specific information hierarchy, spacing, card composition, control placement and density while preserving the same financial semantics and accessibility invariants.

  **S10-01 — Partial:** Sixteen presets and navigation/geometry variants exist; whole-app structural differentiation is incomplete.
- [ ] S10-02 · **P1 — Make miniature/full previews faithfully render the production layout structure.** The current picker changes colours/navigation, but `_MiniCalendar` and `_DemoCalendar` use largely the same generic Calendar composition regardless of `calendarStructure`. Reuse the real design-system/layout composition with synthetic data so preview and applied UI cannot drift.

  **S10-02 — Partial:** Synthetic miniature/full previews exist; they do not faithfully share all production compositions.
- [ ] S10-03 · **P1 — Separate preset selection from user overrides.** Persist the chosen preset and optional overrides (accent, brightness, density, surfaces/borders, navigation preferences, Calendar display, accessibility) as distinct state so selecting a preset has deterministic defaults without destroying deliberate accessibility/user customisation.

  **S10-03 — Partial:** Preferences are stored separately in places, but deterministic preset defaults/override inheritance are incomplete.
- [ ] S10-04 · **P1 — Add “Restore preset defaults”.** Reset only the current preset’s optional appearance overrides while preserving financial data and accessibility overrides that must take precedence over decoration.

  **S10-04 — Partial (implementation uploaded; checks pending):** Appearance now offers a guarded, confirmed Restore preset defaults action. A single SQL UPDATE restores the preset accent and comfortable density; preset selection, Theme mode, brightness, text scaling, high contrast, Reduce animation, currency/date and financial data are preserved. Apply waits for the Appearance route’s completed frame. Validation remains deferred.
- [ ] S10-05 · **P1 — Do not silently overwrite Theme mode when applying a layout.** `_chooseAppLayout` currently changes `themeMode` to the preset’s native light/dark value. Let the preview show the preset’s native recommendation, but preserve System/Light/Dark unless the user explicitly chooses to change it.

  **S10-05 — Partial (implementation uploaded; checks pending):** Applying a layout now changes only the layout preset and preserves the user’s independent Theme mode instead of silently forcing the preset’s native light/dark value. Keep open until deferred widget/analyze checks verify Appearance behavior.
- [ ] S10-06 · **P1 — Rebuild Appearance around the approved control groups.** Use explicit sections: Presets; Colour & Brightness; Surfaces & Borders; Layout & Navigation; Calendar Display; Accessibility. Provide live preview where safe, then one Apply action for structural changes instead of mixing immediate-save and next-launch behavior.

  **S10-06 — Partial (implementation uploaded; checks pending):** Appearance now follows the approved group order exactly: Presets; Colour & Brightness; Surfaces & Borders; Layout & Navigation; Calendar Display; Accessibility. Non-structural controls apply live through one root refresh path; structural preset selection keeps miniature preview plus explicit Save & apply. Full staged override preview/commit remains deferred.
- [ ] S10-07 · **P1 — Give the two wide-focused presets a deliberate landscape-first composition without hard-locking orientation by default.** Their previews and applied UI should clearly differ on wide screens, while retaining a safe portrait fallback for accessibility and device rotation.

  **S10-07 — Partial (implementation uploaded; checks pending):** The two wide-focused presets now use a deliberate landscape workspace with a larger pinned day-details pane in production and matching synthetic preview composition, while widths below 900 logical pixels fall back to the normal portrait Calendar. Widget coverage asserts the pinned workspace appears only on wide surfaces. Deferred visual/device review remains.
- [ ] S10-08 · **P1 — Store stable preset identifiers instead of relying on list index.** `layout_style` currently maps directly to the ordered list index. Introduce stable IDs/keys and a migration so reordering, inserting or retiring presets cannot silently change an existing user’s chosen design.

  **S10-08 — Open / unverified:** Persistent layout_style still addresses the ordered preset list by integer/index.
- [ ] S10-09 · **P2 — Add preset design tokens for typography, spacing, icon treatment, surface depth and component geometry.** Reduce per-screen hard-coded dimensions and make each preset internally coherent rather than applying only colours/radii around otherwise shared widgets.

  **S10-09 — Partial (implementation uploaded; checks pending):** Added shared structural preset tokens for page spacing, section gaps, title/body typography, icon sizing, border depth and control padding, and wired them into ThemeData/card/app-bar/list-tile/button styling. Token catalogue tests require multiple structural signatures across the 16 presets. More screen-specific composition tokens and deferred visual review remain.

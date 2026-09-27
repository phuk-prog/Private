# Full Dart Formatting Migration

The application predates the audit's deterministic-formatting requirement and much of `lib/` and `test/` uses compact legacy formatting. Enabling a whole-repository `dart format --set-exit-if-changed` gate before normalizing that baseline would make every CI run fail for unrelated formatting.

Current staging therefore enforces deterministic formatting for release tooling immediately. The one-time full `lib/` + `test/` formatting pass is deferred to the final Work batch, where it can be applied as a dedicated mechanical commit, reviewed separately from behavior changes, and followed by the full analyzer/test/build suite. After that baseline commit, CI should expand the formatting gate to `lib test tool`.

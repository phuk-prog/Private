# Direct Dependency Review — 2026-09-27

This review is intentionally one dependency at a time. Money Calendar does not bulk-upgrade packages that sit on financial import, cryptography, storage, authentication or native Android paths.

## crypto

- Current pin: `3.0.6`
- Current upstream stable reviewed: `3.0.7`
- Upstream change: formatting, performance improvements and updated web/Wasm interop.
- Money Calendar decision: **defer the pin change to the final Work/build batch**. There is no security fix called out for 3.0.7 and the app already depends on this package for checksums and backup/update verification. Upgrade only with the locked dependency diff plus backup/update checksum regression tests.

## excel_plus

- Current pin: `2.22.0`
- Current upstream stable reviewed: `2.23.0`
- Upstream change: completes R1C1 `INDIRECT` support for whole rows/columns.
- Money Calendar decision: **defer the pin change to the final Work/build batch**. The feature is unrelated to the supported financial import schema. Any upgrade must run malformed/ambiguous workbook fixtures, exact minor-unit parsing, row rejection, resource-limit and atomic import tests before acceptance.

## sqlite3

- Current pin: `3.6.0`
- Current upstream stable reviewed: `3.6.0`
- Money Calendar uses the package hook with `source: sqlite3mc`, not the system SQLite library.
- No version change is required in this review.

## Other direct dependencies

Other exact direct pins remain unchanged in this milestone. Their necessity and permission/native impact are reviewed in `TOOLCHAIN_AND_SUPPLY_CHAIN.md`. Native/package removal work such as replacing `open_filex` is deferred to the final Work/native-device batch because installer handoff must be tested on Android before removing the dependency.

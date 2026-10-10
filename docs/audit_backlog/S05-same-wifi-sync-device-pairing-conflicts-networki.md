# Section 5 — Same-WiFi sync, device pairing, conflicts & networking architecture

Evidence reviewed: [lib/database.dart](../../local_app/lib/database.dart), [lib/secure_auth.dart](../../local_app/lib/secure_auth.dart), [lib/features/settings/settings_tab.dart](../../local_app/lib/features/settings/settings_tab.dart), [test/database_test.dart](../../local_app/test/database_test.dart), [pubspec.yaml](../../local_app/pubspec.yaml).

- [ ] S05-01 · **P0 — Replace scalar revision conflict logic with device-aware causal versioning.** A single integer `revision` can collide when two devices edit the same record offline, and wall-clock timestamps are not authoritative enough to pick a financial winner. Add a stable installation/device identity plus per-device sequence/base-version or equivalent causal metadata that can distinguish sequential updates from true concurrent edits.

  **S05-01 — Partial:** Actor identities, per-device sequence/version vectors and local tests exist; peer causal comparison and conflict decisions are not complete.
- [ ] S05-02 · **P0 — Make stable sync UIDs authoritative across devices and encode relationships by UID, never local integer IDs.** Debt repayments, debt balance anchors, recurring occurrences, linked accounts and other related records currently reference local row IDs. The wire format and apply layer must resolve relationships through stable cross-device UIDs so imported records cannot attach to the wrong local row.

  **S05-02 — Partial:** Entity UIDs exist; journal relationship payloads still contain local row IDs and no complete UID resolution/apply layer exists.
- [ ] S05-03 · **P0 — Add a durable idempotent change journal rather than relying on row triggers alone.** Record every outbound mutation with immutable operation/change IDs, origin device, sequence, entity UID, base version, payload/version and deletion state. Incoming changes must be safe to replay after interruption without duplicating money movement or incrementing revisions repeatedly.

  **S05-03 — Partial:** A durable outbound journal exists; incoming replay/idempotence and acknowledgement handling are not implemented.
- [ ] S05-04 · **P0 — Preserve transaction-level atomicity across sync.** Multi-row financial operations such as balance checks, linked liability corrections, recurring-history freezes and debt deletion must travel/apply as one logical change group. A peer must never observe only half of a financial operation if transfer is interrupted.

  **S05-04 — Partial:** Some local operations have change groups; all multi-row operations and atomic incoming group application remain incomplete.
- [ ] S05-05 · **P0 — Build authenticated pairing with per-device cryptographic identity.** Pair by QR/one-time code using short-lived high-entropy pairing material and persistent device public keys stored/trusted locally. Do not reuse the app PIN, database encryption key or backup passphrase as a sync secret. Provide mutual authentication, replay protection, key rotation/re-pairing and explicit Forget device/revocation.

  **S05-05 — Open / unverified:** No authenticated QR/code pairing or persistent peer cryptographic trust implementation is present.
- [ ] S05-06 · **P0 — Store unresolved concurrent edits instead of applying last-writer-wins.** Edit/edit and edit/delete conflicts must enter a local conflict/review store containing both versions and their provenance. Distinct independent records may merge automatically, but Money Calendar must never silently overwrite a concurrent financial edit.

  **S05-06 — Open / unverified:** No unresolved concurrent-edit review store/apply workflow is present.
- [ ] S05-07 · **P0 — Fix current sync-metadata identity/revision edge cases before enabling transport.** `INSERT OR REPLACE`, delete/reinsert paths and natural-key entities such as bank holidays can bypass or confuse current insert/update/delete trigger semantics, leave stale tombstones or assign a new logical identity. Replace these write paths with identity-preserving operations and add tombstone-resurrection tests.

  **S05-07 — Partial (implementation uploaded; checks pending):** Existing conflict upserts and undo paths preserve identities. Uploaded follow-up now reuses tombstoned numeric IDs when a deleted balance anchor, debt payment change or debt balance anchor is recreated for the same stable date/business key, so its original sync UID is revived instead of creating a second logical identity. Recurring/debt undo no longer performs an extra manual metadata revision bump after insert triggers already journal the resurrection, and no-op historical occurrence relinking is suppressed. Regressions assert UID/ID reuse, insert-delete-insert tombstone history and metadata revision equality with the latest journal entry. Keep open until deferred full checks and the broader incoming-sync/conflict-application audit pass.
- [ ] S05-08 · **P0 — Safety-backup and atomically validate every incoming sync apply.** Before applying an incoming batch, create and verify a Safety Backup. Apply into one transaction/staging layer, run schema/domain/integrity checks, then commit. On any failure, leave the pre-sync finance state intact and report the peer/batch as failed.

  **S05-08 — Open / unverified:** No incoming sync batch apply pipeline with verified backup and atomic validation is present.
- [ ] S05-09 · **P1 — Define an explicit sync allowlist and field policy.** Financial records approved for sync must be enumerated with a versioned schema. PIN/biometric state, database keys, secure-storage secrets, backup locations, permissions and device-local settings stay local. Live banking consent/session/operational tables remain unsynced; decide deliberately which non-secret provider/account provenance is portable.

  **S05-09 — Partial:** Triggers enumerate local financial entities, but no complete versioned wire allowlist/device-local field policy exists.
- [ ] S05-10 · **P1 — Add protocol/schema capability negotiation before exchanging data.** Peers must exchange app version, database schema, sync-protocol version and feature capabilities, then refuse or downgrade safely when compatibility is not proven. Never apply a record payload whose schema/invariants the receiving build does not understand.

  **S05-10 — Open / unverified:** No peer protocol/schema capability negotiation is implemented.
- [ ] S05-11 · **P1 — Use a privacy-preserving Android local-discovery adapter designed for Android 17+.** Prefer Android `NsdManager`/DNS-SD with the system service picker where practical so users approve the peer rather than the app broadly scanning the LAN. Handle Android 17 `ACCESS_LOCAL_NETWORK` rules explicitly, support older Android versions safely, and request only the minimum networking permissions when same-WiFi sync is enabled.

  **S05-11 — Open / unverified:** No Android local-discovery/system-picker adapter is implemented.
- [ ] S05-12 · **P1 — Keep service discovery swappable.** Bonsoir is a viable maintained cross-platform mDNS wrapper for older/current NSD/Bonjour discovery, but do not couple the sync engine to it or rely on it as the sole Android 17 path until system-picker/local-network-permission support is verified. Discovery, transport and record-sync layers must remain separate.

  **S05-12 — Open / unverified:** No swappable service-discovery abstraction is implemented.
- [ ] S05-13 · **P1 — Use a reviewed authenticated-encryption session protocol, not ad-hoc crypto.** The existing `cryptography` dependency provides X25519/Ed25519/AEAD primitives, but protocol construction must follow a reviewed handshake design or a thoroughly audited/pinned Noise/TLS implementation. Bind device identities and pairing transcript into session authentication and use monotonic sequence/nonces to reject replay.

  **S05-13 — Open / unverified:** No reviewed authenticated sync session protocol is implemented.
- [ ] S05-14 · **P1 — Track durable per-peer acknowledgements and safe tombstone retention.** Keep the last acknowledged change sequence/version per paired device. Do not purge deletion tombstones until every still-trusted peer has acknowledged them or a documented re-pair/full-resync rule makes removal safe.

  **S05-14 — Open / unverified:** No durable per-peer acknowledgements or safe tombstone-purge policy is implemented.
- [ ] S05-15 · **P1 — Add paired-device management and transparent sync status.** Show device name/identity fingerprint, last successful sync, last attempted sync, pending changes, conflicts, permission state and errors. Provide Sync now and Forget device. Keep normal finance use fully functional when networking is off or denied.

  **S05-15 — Open / unverified:** Settings describes sync as unavailable; no paired-device status/management UI exists.
- [ ] S05-16 · **P1 — Keep sync foreground-only initially.** Sync on explicit Sync now and app open/resume while both devices are reachable; do not add a persistent background service, wake lock or broad LAN scanning. Use bounded timeouts/backoff and stop cleanly when the app is backgrounded or the user disables sync.

  **S05-16 — Open / unverified:** Sync transport is not enabled; the required foreground sync flow/timeouts are not implemented.
- [ ] S05-17 · **P1 — Build deterministic two-database sync simulation tests before any real socket transport.** Test first pairing/full seed, repeated idempotent delivery, offline edits on both devices, edit/edit conflict, edit/delete conflict, deletion/recreation, parent-child ordering, interrupted batches, duplicate packets, out-of-order packets, lost acknowledgements, forgotten/re-paired peers and schema-version mismatch using synthetic finance data only.

  **S05-17 — Open / unverified:** Local journal tests exist, but no deterministic two-database delivery/conflict simulation suite is present.

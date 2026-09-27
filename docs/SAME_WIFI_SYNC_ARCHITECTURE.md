# Same-WiFi Sync Architecture

Status: **approved, security/data engine implemented, network transport intentionally disabled**.

Money Calendar remains fully usable with networking denied or absent. The Android
manifest must not gain broad local-network or internet access until the approved
transport is implemented and verified.

## Non-negotiable invariants

- Financial data remains local-first and authoritative on the user's own devices.
- Incoming sync never uses last-writer-wins for concurrent financial edits.
- Every incoming mutating batch is preflighted, gated by a verified Safety Backup,
  applied transactionally, and checked for database/domain integrity before commit.
- Stable cross-device UIDs are authoritative on the wire. Local integer row IDs are
  never relationship identifiers across devices.
- PINs, biometrics, database encryption keys, secure-storage secrets, backup paths,
  permissions, banking consent/session state and other installation-local trust state
  never sync.
- Sync stays foreground-only initially. No persistent background service, wake lock or
  broad LAN scan is approved.
- Discovery, authenticated session transport and record-sync logic are separate layers.

## Implemented layers

### Record sync engine

The current engine provides:

- device-aware causal version vectors,
- a durable immutable change journal,
- idempotent receipt tracking,
- logical transaction groups,
- stable UID relationship translation,
- a versioned entity/field allowlist,
- conflict storage for concurrent edit/edit and edit/delete cases,
- per-peer acknowledgements,
- conservative tombstone retention,
- protocol/database/capability negotiation,
- deterministic two-database simulations,
- installation-local peer trust records.

Connected-bank consent/session identity is deliberately stripped from sync payloads.
Portable account provenance may be retained only where the allowlist explicitly permits
it.

### Device identity and pairing core

Each installation can hold a persistent Ed25519 identity seed in secure storage.
The private seed is not exposed through the pairing model.

Pairing invitations are:

- versioned,
- short lived (five minutes by default, ten minutes maximum),
- bound to the installation actor ID and Ed25519 public key,
- protected by a 256-bit random pairing secret,
- signed by the inviter,
- mutually authenticated by signed request/confirmation transcripts,
- bound to the pairing secret with HMAC-SHA256 proofs,
- single-use in the active pairing session,
- invalid after expiry.

Rotating the local identity revokes trusted peers until they are explicitly re-paired.
The app PIN, database key and Recovery Backup passphrase are never pairing secrets.

The encoded invitation is designed to be carried by QR or another direct user-mediated
channel. QR rendering/scanning and the final peer exchange UI remain a platform
integration task.

## Discovery boundary

`SyncDiscoveryAdapter` is the only discovery boundary used by sync orchestration.
The record engine must not depend on Android NSD, Bonjour/mDNS wrappers or socket
details.

### Android 17+ decision

For apps targeting Android 17 / API 37 or higher, prefer the Android system-mediated
NSD service picker where practical rather than requesting broad
`ACCESS_LOCAL_NETWORK` permission.

The native adapter should:

1. use `NsdManager` / DNS-SD,
2. use `DiscoveryRequest.FLAG_SHOW_PICKER` for user selection on supported systems,
3. use `FLAG_USER_APPROVED_ONLY` when rediscovering previously approved services,
4. use SDK-extension capability checks rather than Android version alone where required,
5. track service updates through `ServiceInfoCallback` instead of persisting IP
   addresses,
6. stop discovery when the app is paused/stopped,
7. request no broader permission than the selected implementation actually needs.

Android documentation:
- https://developer.android.com/reference/android/net/nsd/NsdManager
- https://developer.android.com/about/versions/17/behavior-changes-17

For older Android versions, an NSD/mDNS implementation may sit behind the same adapter.
Do not make Bonsoir or another wrapper part of the record-sync domain. If a wrapper is
used, it remains replaceable and must not block the Android 17 system-picker path.

## Secure session boundary

`SyncSecureSessionTransport` requires the network layer to provide an already
authenticated encrypted session.

Do **not** assemble a bespoke socket protocol from raw X25519/Ed25519/AEAD primitives.
The existing `cryptography` dependency is appropriate for identity/pairing primitives,
but the live byte transport must use a reviewed, pinned TLS/Noise-style implementation
whose handshake binds:

- both persistent device identities,
- the pairing transcript/trust decision,
- ephemeral session keys,
- protocol/capability negotiation,
- monotonic message sequence/nonces.

The record engine must receive authenticated plaintext batches only after that layer
has succeeded.

Cryptography package reference:
- https://pub.dev/packages/cryptography

## Foreground lifecycle and retry policy

`SyncForegroundCoordinator` enforces the initial policy:

- discovery/exchange is rejected while backgrounded,
- discovery and transport are stopped/closed on background transition,
- operations have a bounded timeout,
- retry attempts are bounded,
- retry delay uses bounded backoff.

Future UI/lifecycle integration must route all real network work through this
coordinator rather than calling discovery/transport directly.

## Device management

Settings can expose stored peer state without enabling networking:

- display name,
- identity fingerprint,
- trusted/revoked state,
- pending changes,
- last attempt/success,
- last error,
- Forget device.

The visible Sync now control must not pretend to sync while the secure transport is
disabled. It currently reports that transport integration is pending.

## Final Work/device tasks

These remain deliberately deferred until the final Work/device pass:

1. implement and device-test the Android NSD adapter, including Android 17 picker and
   older-device behavior,
2. select/audit/pin and implement the reviewed encrypted session transport,
3. add user-facing QR rendering/scanning or equivalent secure direct pairing exchange,
4. connect real Sync now/app-resume flows to the foreground coordinator,
5. test permission denial, lifecycle interruption, Wi-Fi loss, address changes,
   replay attempts, two physical devices and Android API/SDK-extension variants.

No live same-WiFi transport should ship before these tasks pass security, privacy,
data-loss and lifecycle verification.

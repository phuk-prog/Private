# Money Calendar — Online Features Implementation Contract

Approved: 29 September 2026

This contract records the user-approved behavior for Updates, Connections, same-Wi-Fi sync and read-only banking. It does not mark any audit item verified.

## Global network boundary

- Core Calendar, Recurring, Balance, Debts, Settings, backup/restore and manual data entry remain usable offline.
- Permitted network purposes: signed app update discovery/download, read-only connected banking, and explicit same-Wi-Fi device sync.
- No ads, analytics, telemetry, background tracking or unrelated remote services.
- Add Android network permissions only with the production transport that uses them; CI must keep an allowlist rather than dropping network checks entirely.
- Never commit or embed GitHub tokens, Moneyhub client secrets, bank credentials, database keys, backup passphrases or signing keys.

## Updates

Normal flow:
1. Check selected Stable/Test channel.
2. Show current and candidate version/build plus release notes.
3. Download candidate APK.
4. Verify channel metadata, package id, monotonically newer version/build, pinned signer and APK SHA-256.
5. Create and independently verify the pre-update Safety Backup.
6. Show final Install update action and hand the verified APK to Android.
7. On first launch after update, run post-update health checks before considering the update successful.

Manual **Install downloaded APK** remains under Advanced.

The current repository is private. Automatic download therefore requires a secure release feed/host that does not require a reusable GitHub token inside the APK. Until that endpoint is configured, automatic download must not pretend to be available.

## Connections

Connections is a distinct Settings home for:
- Home Wi-Fi sync;
- paired/trusted devices;
- Sync now/status/errors/Forget device;
- read-only connected banking;
- connected accounts;
- Refresh/status/reconnect/disconnect.

No button should be visible as an enabled action unless it can complete or fail safely with a clear user-visible result.

## Home Wi-Fi sync

- QR code or one-time pairing code.
- Explicit display-name/fingerprint confirmation on both devices.
- Persistent per-device cryptographic identity; never reuse app PIN, database key or backup passphrase.
- Authenticated encrypted session with replay protection.
- Same trusted/local network initially.
- Foreground/open-app sync plus explicit Sync now only.
- Forget/Re-pair and key rotation path.
- Device-aware causal versions, durable idempotent change journal, stable cross-device UIDs, transaction-level atomic groups, conflict review store, per-peer acknowledgements and safe tombstone retention.
- Before incoming financial apply: verified Safety Backup, one atomic/staging apply, integrity/schema/domain checks, then commit.
- Synthetic deterministic two-database simulation must pass before enabling real transport.

## Read-only banking

- Provider-independent registry.
- Moneyhub first provider target.
- Request only read scopes needed for accounts/balances/transactions; never payment/write scopes.
- Provider/bank authorization occurs through the regulated hosted flow.
- Refresh on app open when appropriate and through explicit Refresh.
- No bank password/PIN collection.
- Review-first bank balance reconciliation by default.
- Optional auto-correction requires explicit opt-in and only complete trusted booked balances; every applied correction retains provenance/audit history.
- Reconnect/reconsent and disconnect/revoke flows must be real provider operations, not local-state-only buttons.

## External setup still required

1. A secure signed release feed/download location accessible to the app without embedding a private GitHub token.
2. A registered Moneyhub client/redirect configuration. Any commercial terms, production credentials or recurring provider cost require explicit approval before production connection.

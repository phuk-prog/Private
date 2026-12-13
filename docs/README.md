# Docs

## `MONEY_CALENDAR_AUDIT_STATE.json`

Tracks the approved audit backlog. Each entry in `audit_items` has one of these states:

| State | Meaning |
| --- | --- |
| `open` | Not started |
| `partial` | Partly implemented |
| `uploaded` | Implemented and pushed, not yet verified |
| `verified` | Implemented and verified |

`stage` names the current work phase and `checkpoint` records the last milestone.
Update item states in this file as work lands. `not_yet_implemented` counts items that are `open` or `partial`;
`not_yet_verified` counts every item that is not `verified`. Keep both consistent
with the item states.

## `security/money-calendar-app-signing-certificate.pem`

Public certificate (no private key) for the app's release signing key. CI pins
its SHA-256 fingerprint in `EXPECTED_SIGNER_SHA256` and rejects release APKs
signed by any other key. SHA-256:
`F9:47:89:2A:5A:E8:D0:61:F3:B0:64:F1:5A:F5:C9:DB:58:CE:D0:72:00:A8:2D:FA:D6:25:86:F3:E2:5A:EA:C7`

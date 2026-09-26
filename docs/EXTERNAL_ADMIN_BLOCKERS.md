# Money Calendar — External Administration Blockers

Last checked: 2026-09-26

## GitHub `main` protection

**Status:** blocked by the current GitHub integration's administration permissions.

The approved audit requires `main` to be protected so required CI must pass before merge and destructive history changes cannot bypass review.

Current verification:
- Repository rulesets endpoint returns no rulesets.
- Branch-protection read is denied to the connected GitHub integration with HTTP 403 (`Resource not accessible by integration`).
- The available GitHub connector exposes ruleset/branch-protection reads only and no administration write action.

Required external admin action:
1. Add a branch/ruleset targeting `main`.
2. Require the Money Calendar Android CI check before merge.
3. Block force pushes and branch deletion.
4. Require changes to reach `main` through reviewed/verified merges.
5. Re-check the rule after creation and before the next trusted release.

This blocker does not justify weakening repository CI or release-signing controls in code.

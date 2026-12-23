# CleanStatus 0.3.16 — LOCAL candidate / build input preparation

## Stage and authorization

User approved local preparation of CleanStatus 0.3.16 and the CI build input binding. Candidate is isolated under `/var/minis/shared/CleanStatus-wallpaper-nonblocking-local-20261223/`. No commit, push, CI run, DEB, device write, install, process termination, respring or reboot has occurred.

## Inherited and new scope

0.3.16 carries forward the 0.3.15 source and the nonblocking lazy-bundle observer fix described by the sibling `STATUS.md` and `LOCAL-RESULT.md`. The bundle-load callback filters BatteryUsageUI/BatteryUI/About on its posting thread, returns immediately for unrelated bundles, and dispatches only target hook installation asynchronously to main. Existing hooks, app-active observer and bounded retry schedule remain. No other production behavior changed.

Version synchronized to 0.3.16 in Debian control, preference bundle, Control Center data module, `check.py`, `check_cellular.py` and `verify_deb.py`.

## Build input binding

Parent commit: `6f978f95d54e853d1356e29c15513eea6d1c63cc` from existing branch `cleanstatus-0.3.15-entry-binding-fallback-20261124`. Local candidate branch name: `cleanstatus-0.3.16-wallpaper-nonblocking-20261223`; worktree is at its parent commit and has not been committed. Project input is `debs/CleanStatus`; dedicated workflow `.github/workflows/build-cleanstatus-0316.yml`; fixed iPhoneOS15.5 SDK / arm64e RootHide. Old `.theos`, `packages` and build outputs were excluded.

Exact input manifest is `docs/BUILD-INPUTS-0316.json`; it contains the current 169-file project tree SHA256 and the workflow SHA256 (listed there). The workflow requires the dedicated branch and exact parent, runs the observer regression and named 0.3.16 artifact checks. It has not been pushed or run in CI.

## Local verification

The isolated candidate's complete host suite passed: 485 source invariants, 5,252,881 core checks, 658 CC checks, 6,291 cellular checks, 264,102 binding-path checks + 27 contracts + 4 rejected compiled mutations, 14 expansion contracts, 10 panel routes, 12 observer contracts + 5 filter cases, and 71-file delimiter scan. The nine Apple Foundation fake-UIKit groups explicitly SKIP on Alpine. No Theos/iOS compiler, DEB, CI, device install/load or wallpaper runtime behavior is claimed.

## Next gate

Local source and binding preparation is complete. Stop before push. Push/CI requires separate approval; installation, termination, respring and reboot are not authorized.

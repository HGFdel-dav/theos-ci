# SwapTune 0.6.10 — native migration diagnostic only

This isolated branch intentionally has no parent history, production workflows,
Theos Makefile, package control, device evidence, credentials, or release files.
It must not be merged into the default branch as an installable product.

The five diagnostic inputs are byte-for-byte copies from the locally sealed
0.6.10 candidate. `diagnostic/INPUTS.sha256` records their SHA-256 hashes.
No changes to the migration implementation or assertions are made for this run.
The workflow is restricted to this exact diagnostic branch and has read-only
repository permission and no persisted checkout credential.

One GitHub macOS 15 Intel job runs the original `Tools/check_native.sh` entry:
11 Foundation temporary-directory scenarios, followed (only if they pass) by
actual Darwin exclusive-rename capture tests with `--require-exclusive`.
A missing capability is a failure, not an accepted skip. The final job cannot
report success if the original entry failed. No retry, matrix, installer,
release, artifact upload, package build or device operation is included.

macOS success would establish only host Foundation/filesystem behavior.
It is not an iOS 15.5 SDK compilation, RootHide/APFS device validation, proof of
writer quiescence or power-loss durability, or a completed automatic migration.
Runtime sysctl/kernel/priority writes and product migration remain closed.

The source may create synthetic files only under fresh temporary test roots.
Fixture-only ordinary renames arrange negative cases and are not a fallback
for the product's exclusive-rename operation. Test helpers do not read the
operator's real preferences.

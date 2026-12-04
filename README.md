# SwapTune 0.6.11 — full migration native diagnostic only

This diagnostic branch has isolated diagnostic history and one workflow. It is
not a production build branch and must not be merged as an installable product.
The parent 45d2702354ec3d0c38b806b2c41a23b07f46cfd8 is the previously verified
0.6.10 capture diagnostic; its success is not proof for the new adapter.

The 23 files in `diagnostic/INPUTS.sha256` are byte-for-byte copies from the
locally sealed 0.6.11 candidate: the migration/maintenance implementation,
source headers required for syntax checking, official-source license, the
original path/capture fixtures, and the new end-to-end/ABI fixtures. No test
assertion or production implementation is changed for this diagnostic run.
`PUBLIC-FILES.txt` lists the entire 27-file public tree, including itself.
There is no Theos Makefile, package control, DEB/IPA, device evidence, credential,
configuration value, production workflow, artifact upload or release action.

One macOS 15 Intel job runs the exact sealed `Tools/check_native.sh` once:
1. The existing 11 Foundation path fixtures and actual Darwin exclusive-rename
   capture gate (unsupported is failure, never an accepted skip).
2. Eleven new real-file batch migration cases: commit, cancel, conflict,
   open_fd, resume_captured, resume_published, resume_receipt, resume_archived,
   rollback_after_exit, bad_checkpoint and bad_plan. They use fresh temporary
   directories and synthetic maintenance permission, not device files or proof
   that every real writer has stopped.
3. Syntax-only checks of real main/maintenance sources, followed by native SDK
   structure comparisons and self-process/file-reference queries.

The entry is fail-fast: later cases not reached after an earlier failure are
NOT counted as executed. The final job must fail if the original entry failed,
even if GitHub's continue-on-error step conclusion displays success. There is
no retry, matrix, separate second build, automatic fix or workflow_dispatch.

macOS success is not iPhoneOS15.5/arm64e compilation, RootHide device validation,
proof of writer quiescence or power-loss durability. Product maintenance and
sysctl/kernel/priority mutations remain closed; normal saves do not secretly
migrate old inputs. Existing CFPreferences cache coordination is unresolved.
Fixture cleanup/ordinary rename arrangements are confined to fresh temporary
roots and are not a fallback for product EXCL operations.

No installation, process termination, jailbreak access or device operation is
performed or authorized by this branch.

# Toolchain gate status

This branch is source-only. No macOS CI workflow is included or has been run.

The reviewed candidate route pins Rust nightly `2025-11-01` (`82ae0ee6487e93bd6c05167ccb2ef3485fdbc890`) and iPhoneOS 15.5 SDK source commit `4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff`. The SDK settings and selected `.tbd` files were hash-checked, but a trusted SHA-256 for the complete SDK archive was not found. Those individual-file hashes are not an SDK archive hash.

The earlier toolchain review treats that missing full-archive SHA-256 as a hard stop. Do not start a Rust/C macOS build, add or dispatch a build workflow, or claim the SDK download is verified until this gate is resolved under the approved provenance requirements. The expected full arm64e CPU subtype also remains unset until obtained from a trusted pinned toolchain output. Even a later compile/link pass would not prove PAC behavior on the iPhone; production `build.sh` must retain its existing hard stop.

Current branch state: no workflow, no CI run, no compiler output, no package, no device or network/ASR activity.

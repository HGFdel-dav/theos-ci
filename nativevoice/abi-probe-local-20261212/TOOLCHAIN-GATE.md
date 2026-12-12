# Toolchain gate status

This branch began as source-only; an isolated macOS probe workflow has since been added. It compiles and links only the standalone C/Rust ABI fixture and does not build the NativeVoice plugin package.

The reviewed candidate route pins Rust nightly `2025-11-01` (`82ae0ee6487e93bd6c05167ccb2ef3485fdbc890`) and iPhoneOS 15.5 SDK source commit `4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff`. The full SDK archive SHA-256 remains unknown and is not implied by this workflow. GitHub runner checks out the exact SDK Git commit and complete SDK directory tree object ID (`9ed26fdef09a5185a8d3fb4ebb35c79c749dac6c`), then checks selected file hashes. That pins Git source contents for this experiment; it is not a publisher-signed SDK archive digest. The full arm64e subtype is not preset; CI compares outputs with the C object from the same pinned Xcode invocation and reports only an experimental consistency value, not an approved ABI baseline.

The GitHub build is restricted to an isolated C/Rust probe; it cannot validate PAC runtime behavior on the iPhone. Production `build.sh` must retain its existing hard stop. Before relying on the workflow result, review the exact pinned toolchain and CI logs/artifact; a successful compile/link still does not authorize installation or prove runtime compatibility.

Current branch state: workflow prepared on the branch; CI status and compiler output remain to be checked. No plugin package, device, audio, or network/ASR activity is in scope.

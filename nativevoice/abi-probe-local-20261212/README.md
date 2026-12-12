# NativeVoice arm64e ABI probe — source preparation only

**Current state: sources are prepared; GitHub CI may later compile/link the isolated probe. It has not been run on iOS or the target device.** This directory is separate from `source/`. It contains a tiny C/Rust callback fixture and offline source/Mach-O checks. It has no microphone, audio, transport, URL, credential, or Tencent code. It does not alter the plugin's build entry or remove its hard stop.

## What the fixture is intended to prove later

- C calls an exported Rust function.
- C passes an `extern "C"` callback to Rust; Rust calls C; that C callback re-enters Rust.
- Rust returns an `extern "C"` function pointer; C invokes it.
- A linked iOS test executable has the required **full** arm64e CPU subtype and iOS 15.5 deployment command.

Only execution on the target device can exercise runtime PAC behavior. A successful compile/link or archive inspection is not runtime proof. There is no currently approved Apple/Rust ABI baseline; `BASELINE.json` deliberately leaves the full subtype unset. Do not fill it from the low 24-bit architecture label or a guessed constant.

## Offline checks available now

```sh
PYTHONDONTWRITEBYTECODE=1 python3 verify_sources.py
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tests -v
```

These check source contracts and synthetic Mach-O parser fixtures only. They do not invoke Rust, Clang, Theos, an Apple SDK, a device, audio, or a network. Synthetic headers are not real compiler outputs.

After a separately approved macOS build has produced actual files, the verifier can report/check an archive or linked executable, for example:

```sh
python3 macho_verify.py /path/to/libabi_probe.a --expected-subtype 0xKNOWN_FULL_SUBTYPE
python3 macho_verify.py /path/to/abi_probe --expected-subtype 0xKNOWN_FULL_SUBTYPE --require-ios --minimum-os 15.5.0
```

`0xKNOWN_FULL_SUBTYPE` is explanatory, not a usable value. The expected full subtype must first be established from a trusted, version-pinned Apple/Rust toolchain baseline; `macho_verify.py` intentionally refuses to run without it. The archive parser requires a regular `ar` archive with thin little-endian 64-bit arm64e `MH_OBJECT` members; it rejects wrong/mixed subtypes. Platform/deployment checks on an archive are rejected instead of silently ignored. The executable check requires `MH_EXECUTE`, iOS platform, and exact 15.5.0 minimum. This limited parser is an architecture/deployment gate, not a signature verifier, trust check, relocation audit, or PAC proof.

## CI scope and remaining limits

A branch-scoped GitHub Actions workflow is prepared for a macOS arm64e C/Rust compile/link experiment. It pins the Xcode runner label, SDK Git commit/tree, selected SDK file hashes, and Rust nightly component archive hashes; it does not use Theos, build a plugin package, run on the iPhone, or contact audio/ASR services. The full SDK archive SHA-256 is not claimed: the runner checks out the exact pinned SDK Git tree instead. The observed full Mach-O subtype is treated only as a same-run C-versus-Rust consistency value, not a pre-approved ABI baseline.

The official Rust `arm64e-apple-ios` target is Tier 3. A successful compile/link would still not prove PAC runtime behavior, actual iOS 15.5 loading, Tokio threads, Opus, `ring`, or production dependencies. Do not use ordinary `aarch64-apple-ios` as a substitute, do not remove the production `build.sh` hard stop, and do not infer device readiness from CI. Installation, device changes, recording, and ASR are outside this workflow and require separate authorization.

## Files

- `Cargo.toml`: standalone, dependency-free Rust staticlib fixture manifest; no generated lock yet.
- `probe.rs`, `probe.c`: bidirectional callback/function-pointer fixture.
- `macho_verify.py`: fail-closed full-subtype and deployment metadata parser.
- `ci_verify.py`: fail-closed dynamic dependency and RPATH audit for the linked probe.
- `tests/test_macho_verify.py`: synthetic positive/negative parser fixtures.
- `verify_sources.py`: protected-source baseline and no-network/source contract checks.
- `BASELINE.json`: hashes of the production Makefile, target declaration, hard-stop script and current Cargo manifest at preparation start.


## Repository snapshot

This branch includes four frozen NativeVoice build-control files under `source-baseline/` so the source-contract check is self-contained. They are reference snapshots, not the complete product source. The branch has one path- and branch-scoped GitHub Actions workflow for the standalone Rust/C ABI probe; it does not invoke Theos or build a plugin package. CI artifacts are static build evidence only, not runtime PAC/device proof.

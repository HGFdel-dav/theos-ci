# NativeVoice arm64e ABI probe — source preparation only

**State: not compiled, not linked, not executed on iOS.** This directory is separate from `source/`. It contains a tiny C/Rust callback fixture and offline source/Mach-O checks. It has no microphone, audio, transport, URL, credential, or Tencent code. It does not alter the plugin's build entry or remove its hard stop.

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

## Not ready for a build command

The official Rust `arm64e-apple-ios` target is Tier 3; the current project still lacks a proven iOS 15.5 Rust `std`/Apple Clang/PAC pairing and a resolved Cargo dependency tree. In particular, Opus, `ring`, Tokio threads, archive members, symbol resolution, and C/Rust function-pointer ABI must be checked in the actual toolchain. This preparation does not invent a `rustup target add` recipe or assume the Tier 3 standard library is prebuilt. Do not use the ordinary `aarch64-apple-ios` library as a substitute.

If a future CI build is approved, it must be isolated from the plugin package, pin and record Rust source/toolchain + rust-src, Apple Clang/Xcode and iPhoneOS15.5 SDK, resolve Cargo with a real lock, build all C/Rust objects for the same arm64e target, inspect every archive member, link this harness, and retain the exact logs and hashes. The full SDK download SHA256 gate and other hard-stop conditions in `probe-ci-preparation/toolchain-review.md` must be closed before a build starts. Stop before any ASR/recording. This source preparation does not authorize package build, installation, device modification, or Tencent requests. Those are separate gates.

## Files

- `Cargo.toml`: standalone, dependency-free Rust staticlib fixture manifest; no generated lock yet.
- `probe.rs`, `probe.c`: bidirectional callback/function-pointer fixture.
- `macho_verify.py`: fail-closed full-subtype and deployment metadata parser.
- `tests/test_macho_verify.py`: synthetic positive/negative parser fixtures.
- `verify_sources.py`: protected-source baseline and no-network/source contract checks.
- `BASELINE.json`: hashes of the production Makefile, target declaration, hard-stop script and current Cargo manifest at preparation start.


## Repository snapshot

This branch includes only four frozen NativeVoice build-control files under `source-baseline/` so the offline source-contract check is self-contained. They are reference snapshots, not the complete product source. The check verifies those snapshots against `BASELINE.json`; it does not build or alter the product. This branch intentionally adds no GitHub Actions workflow and no package-project files, so pushing it does not invoke the repository's existing plugin package workflows.

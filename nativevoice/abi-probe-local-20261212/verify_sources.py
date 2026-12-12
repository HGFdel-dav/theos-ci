#!/usr/bin/env python3
"""Offline source contract checks; does not invoke compilers or networking."""
import hashlib
import json
import pathlib
import tomllib

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE / "source-baseline"
base = json.loads((HERE / "BASELINE.json").read_text())
errors = []
for rel, expected in base["source_baseline"].items():
    p = ROOT / rel
    actual = hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else "MISSING"
    if actual != expected:
        errors.append(f"protected source changed: {rel}")

rs = (HERE / "probe.rs").read_text()
c = (HERE / "probe.c").read_text()
for token in ["nvabi_probe_transform", "nvabi_probe_rust_calls_c",
              "nvabi_probe_return_function", 'extern "C"',
              "fn(u64, *mut c_void) -> u64", "fn(u64) -> u64"]:
    if token not in rs:
        errors.append("missing Rust ABI fixture token: " + token)
for token in ["nvabi_probe_transform", "nvabi_probe_rust_calls_c",
              "nvabi_probe_return_function", "nvabi_probe_c_callback",
              "through_returned_pointer", "return 0;",
              "(*nvabi_probe_callback)(uint64_t, void *)",
              "(*nvabi_probe_unary)(uint64_t)"]:
    if token not in c:
        errors.append("missing C ABI fixture token: " + token)
for text in (rs, c):
    for forbidden in ["AVAudio", "nv_transport_", "wss://", "https://", "TcpStream", "WebSocket"]:
        if forbidden in text:
            errors.append("probe must not capture audio or contact a service: " + forbidden)

probe_manifest = tomllib.loads((HERE / "Cargo.toml").read_text())
if not (probe_manifest["package"]["edition"] == "2021" and
        probe_manifest["lib"]["path"] == "probe.rs" and
        probe_manifest["lib"]["crate-type"] == ["staticlib"] and
        not probe_manifest.get("dependencies")):
    errors.append("probe Cargo manifest must remain standalone, dependency-free staticlib")

cargo = tomllib.loads((ROOT / "Transport/Cargo.toml").read_text())
rustls = cargo["dependencies"].get("rustls", {})
if not (rustls.get("version") == "=0.23.45" and
        rustls.get("default-features") is False and
        set(rustls.get("features", [])) == {"std", "ring"}):
    errors.append("candidate TLS provider declaration changed or is incomplete")
mk = (ROOT / "Makefile").read_text()
build = (ROOT / "build.sh").read_text()
if "aarch64-apple-ios/release/libnv_transport.a" not in mk:
    errors.append("probe preparation must not silently alter the production target")
if "BLOCKED:" not in build or "exit 3" not in build:
    errors.append("production build hard-stop was changed")

if errors:
    print("probe_source_errors=" + str(len(errors)))
    for error in errors:
        print("ERROR " + error)
    raise SystemExit(1)
print("probe_source_errors=0")
print("source_baseline_entries=" + str(len(base["source_baseline"])))
print("static_only=PASS; no compiler, device, audio, service, or network invoked")

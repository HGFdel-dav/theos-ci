#!/usr/bin/env python3
"""Prepare everywhere; compile/run only with an explicit Darwin native request."""
import argparse
import json
import platform
from pathlib import Path
import re
import shutil
import subprocess
import sys
sys.dont_write_bytecode = True
import prepare_native as prep


def parse_protocol(stdout, stderr, exit_code, expected):
    lines = stdout.splitlines()
    passed = re.findall(r"^PASS \[([A-Z0-9_]+)\]$", stdout, re.M)
    failed = re.findall(r"^FAIL \[([A-Z0-9_]+)\] .*?$", stdout, re.M)
    summaries = [re.fullmatch(r"NATIVE_RESULT cases=(\d+) passed=(\d+) failed=(\d+) assertions=(\d+)", line) for line in lines]
    summaries = [m for m in summaries if m is not None]
    summary = summaries[0] if len(summaries) == 1 else None
    count = len(expected)
    ok = (exit_code == 0 and passed == list(expected) and not failed and summary is not None
          and lines == ["PASS [" + label + "]" for label in expected] + [summary[0]]
          and list(map(int, summary.groups()[:3])) == [count, count, 0]
          and int(summary[4]) > 0 and "FAIL [" not in stderr)
    return {"ok": ok, "labels_passed": passed, "labels_failed": failed,
            "assertions": int(summary[4]) if summary is not None else 0}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--prepare-only", action="store_true")
    mode.add_argument("--require-native", action="store_true")
    parser.add_argument("--case", help="one exact fixture label; full suite is the default")
    args = parser.parse_args()
    if args.prepare_only:
        manifest = prep.prepare()
        print("PREPARED_NOT_NATIVE_RUN native=0 methods=5 replacement=1 labels=%d" %
              len(manifest["labels"]))
        return 0
    xcrun = shutil.which("xcrun")
    if platform.system() != "Darwin" or xcrun is None:
        print("NATIVE_UNAVAILABLE: Darwin + xcrun required; native=0; no build/run.",
              file=sys.stderr)
        return 2
    for probe in ([xcrun, "--sdk", "macosx", "--find", "clang"],
                  [xcrun, "--sdk", "macosx", "--show-sdk-path"]):
        found = subprocess.run(probe, capture_output=True, text=True, timeout=20)
        if found.returncode != 0 or not found.stdout.strip():
            print("NATIVE_UNAVAILABLE: macOS SDK/clang not available; native=0.",
                  file=sys.stderr)
            return 2
    manifest = prep.prepare()
    if args.case is not None and args.case not in manifest["labels"]:
        raise ValueError("unknown exact native label")
    expected = [args.case] if args.case is not None else manifest["labels"]
    prep.verify()  # Re-read source and assert exact sole replacement before clang.
    result_path = prep.OUT / "NATIVE-RESULT.json"
    result_path.unlink(missing_ok=True)
    binary = prep.OUT / "PeriodicCheckFixture"
    command = [xcrun, "--sdk", "macosx", "clang", "-std=gnu11", "-fobjc-arc",
               "-fblocks", "-Wall", "-Wextra", "-Werror", "-framework", "Foundation",
               str(prep.OUT / "PeriodicCheckFixture.m"), "-o", str(binary)]
    build = subprocess.run(command, capture_output=True, text=True, timeout=120)
    prep.atomic_write(prep.OUT / "build.log", (build.stdout + build.stderr).encode())
    report = {"source_sha256": manifest["source_sha256"],
              "fixture_sha256": manifest["fixture_sha256"],
              "platform": platform.platform(), "compile_command": command,
              "compile_exit": build.returncode, "native_executed": False,
              "native_passed": 0, "status": "BUILD_FAILED"}
    if build.returncode != 0:
        prep.atomic_write(result_path, prep.json_bytes(report))
        print(build.stdout + build.stderr, file=sys.stderr)
        return 1
    prep.verify()  # Do not run a binary against a source changed during the build.
    run = subprocess.run([str(binary)] + ([args.case] if args.case else []), capture_output=True, text=True, timeout=45)
    log = run.stdout + run.stderr
    prep.atomic_write(prep.OUT / "run.log", log.encode())
    protocol = parse_protocol(run.stdout, run.stderr, run.returncode, expected)
    ok = protocol["ok"]
    report.update(native_executed=True, native_exit=run.returncode,
                  native_passed=len(protocol["labels_passed"]), labels_passed=protocol["labels_passed"],
                  labels_failed=protocol["labels_failed"], expected_labels=expected,
                  assertions=protocol["assertions"],
                  status="PASS" if ok else "BEHAVIOR_FAILED")
    prep.atomic_write(result_path, prep.json_bytes(report))
    print(log, end="")
    if not ok:
        print("NATIVE_PROTOCOL_OR_BEHAVIOR_FAILED", file=sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        print("NATIVE_DRIVER_ERROR native_success_not_claimed: " + str(error),
              file=sys.stderr)
        sys.exit(1)

#!/usr/bin/env python3
"""Fail-closed static dependency checks for the arm64e probe executable."""
import json
import pathlib
import subprocess
import sys

if len(sys.argv) != 3:
    raise SystemExit("usage: ci_verify.py EXECUTABLE OUTPUT_JSON")
image = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])

def run(*args):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT).stdout

loads = run("otool", "-L", str(image))
load_commands = run("otool", "-l", str(image))
undefined = run("nm", "-u", str(image))

deps = []
for line in loads.splitlines()[1:]:
    line = line.strip()
    if not line:
        continue
    deps.append(line.split(" (compatibility version", 1)[0])
allowed = {"/usr/lib/libSystem.B.dylib"}
if set(deps) != allowed:
    raise SystemExit("unexpected dynamic dependencies: " + repr(deps))
if "LC_RPATH" in load_commands:
    raise SystemExit("unexpected LC_RPATH in probe executable")
for forbidden in ("MacOSX.sdk", "MacOSX.platform", "/opt/homebrew/", "/usr/local/", "/Users/runner/"):
    if forbidden in loads or forbidden in load_commands:
        raise SystemExit("host path leaked into linked image: " + forbidden)

result = {
    "dynamic_dependencies": deps,
    "rpath_count": 0,
    "undefined_dynamic_symbol_count": sum(1 for x in undefined.splitlines() if x.strip()),
    "undefined_symbols_command": "success",
    "host_paths_rejected": True,
}
out.write_text(json.dumps(result, indent=2) + "\n")
print(json.dumps(result, sort_keys=True))

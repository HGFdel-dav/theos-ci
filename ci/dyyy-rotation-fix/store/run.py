#!/usr/bin/env python3
"""Compile and exercise DYYYTraceStoreStartInHome against real host directories."""
from pathlib import Path
import argparse, datetime, hashlib, json, os, shutil, subprocess, tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
CORE = ROOT / "debs/DYYY/DYYYRotationTraceStore.c"
HEADER_DIR = CORE.parent
HARNESS = HERE / "test_home.c"
CASES = ["ancestor-link", "home-link", "library-link", "leaf-link", "public-leaf", "exclusive", "write-error", "missing-library"]
TIMEOUT_BUILD = 45
TIMEOUT_CASE = 12


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(cmd, timeout):
    entry = {"argv": [str(x) for x in cmd], "timeout_seconds": timeout}
    try:
        p = subprocess.run([str(x) for x in cmd], text=True, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, timeout=timeout)
        entry.update(returncode=p.returncode, output=p.stdout)
    except subprocess.TimeoutExpired as e:
        out = e.stdout or ""
        if isinstance(out, bytes): out = out.decode(errors="replace")
        entry.update(returncode=124, output=out + f"\nTIMEOUT after {timeout}s\n", timed_out=True)
    return entry


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--output", required=True, help="absolute directory for RESULT.json")
    ap.add_argument("--optimization", choices=("O0", "O2", "both"), default="both")
    opt = ap.parse_args()
    outdir = Path(opt.output)
    if not outdir.is_absolute(): ap.error("--output must be an absolute path")
    outdir.mkdir(parents=True, exist_ok=True)
    result = {"schema": 1, "started_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
              "scope": "host POSIX only; no device, Apple runtime, network, or submit claims",
              "sources": {str(CORE): sha(CORE), str(CORE.with_suffix('.h')): sha(CORE.with_suffix('.h')),
                          str(HARNESS): sha(HARNESS)},
              "cases": CASES, "commands": [], "failures": [], "builds": [], "case_results": []}
    levels = ["O0", "O2"] if opt.optimization == "both" else [opt.optimization]
    compilers = [cc for cc in ("gcc", "clang") if shutil.which(cc)]
    if not compilers:
        result["failures"].append("Neither gcc nor clang is installed")
    with tempfile.TemporaryDirectory(prefix="dyyy-home-store-") as td:
        work = Path(td)
        for cc in compilers:
            ver = run([cc, "--version"], 10); result["commands"].append(ver)
            result["compiler_versions"] = result.get("compiler_versions", {})
            result["compiler_versions"][cc] = ver["output"].splitlines()[0] if ver["output"] else "unknown"
            for level in levels:
                binary = work / f"home-{cc}-{level}"
                build_cmd = [cc, "-std=c11", f"-{level}", "-Wall", "-Wextra", "-Werror", "-pedantic", "-pthread",
                             "-DDYYY_TRACE_TESTING", "-I", HEADER_DIR, CORE, HARNESS, "-o", binary]
                b = run(build_cmd, TIMEOUT_BUILD); result["commands"].append(b)
                result["builds"].append({"compiler": cc, "optimization": level,
                                         "returncode": b["returncode"], "output": b["output"]})
                if b["returncode"]:
                    result["failures"].append(f"build {cc}/{level}")
                    continue
                for case in CASES:
                    with tempfile.TemporaryDirectory(prefix=f"home-{case}-") as case_root:
                        command = [binary, case, case_root]
                        r = run(command, TIMEOUT_CASE); result["commands"].append(r)
                        passed = r["returncode"] == 0
                        result["case_results"].append({"compiler": cc, "optimization": level,
                                                       "case": case, "returncode": r["returncode"],
                                                       "passed": passed, "output": r["output"]})
                        if not passed: result["failures"].append(f"{cc}/{level}/{case}: exit {r['returncode']}")
    result["finished_utc"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    result["summary"] = {"compiler_count": len(compilers), "optimization_levels": levels,
                         "case_runs": len(result["case_results"]),
                         "passed": sum(x["passed"] for x in result["case_results"]),
                         "failed": len(result["failures"])}
    target = outdir / "RESULT.json"
    target.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({"result": str(target), **result["summary"], "failures": result["failures"]}, ensure_ascii=False))
    return 1 if result["failures"] else 0

if __name__ == "__main__":
    raise SystemExit(main())

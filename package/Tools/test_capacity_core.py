#!/usr/bin/env python3
"""Host C only; real production header, bounded builds and labeled mutations.
Run: python3 Tools/test_capacity_core.py
Only evidence under ../checks/capacity-core-agent.* is written at runtime.
No device, network, Apple, build system, or existing test-suite invocation.
"""
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
CHECKS = ROOT.parent / "checks"
PREFIX = CHECKS / "capacity-core-agent"
CORE = ROOT / "Sources/STCapacityCore.h"
SOURCE = HERE / "test_capacity_core.c"
INPUTS = [SOURCE, Path(__file__).resolve(), CORE,
          ROOT / "Sources/STSwapIdentityCore.h",
          ROOT / "Sources/STSwapIdentity19F77.h"]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def stage(text):
    print(text, file=sys.stderr, flush=True)


def command(args, timeout, log):
    log.write("$ " + shlex.join(args) + "\n")
    log.flush()
    started = time.monotonic()
    p = subprocess.run(args, text=True, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, timeout=timeout, check=False)
    log.write(p.stdout + p.stderr + f"\nexit={p.returncode}\n")
    log.flush()
    return p, round(time.monotonic() - started, 4)


def compile_one(cc, out, level, log, header=None):
    args = cc + ["-std=c11", "-Wall", "-Wextra", "-Werror", level,
                 "-I", str(ROOT / "Sources")]
    if header is not None:
        args.append('-DST_CAP_TEST_HEADER="' + str(header) + '"')
    args += [str(SOURCE), "-o", str(out)]
    p, elapsed = command(args, 120, log)
    if p.returncode:
        raise RuntimeError(f"compile failed (NOT a mutation detection): {out.name}: {p.stderr[-3000:]}")
    return {"command": args, "seconds": elapsed, "sha256": sha(out)}


def run_one(binary, log, scenario=None):
    args = [str(binary)] + ([scenario] if scenario else [])
    p, elapsed = command(args, 30, log)
    try:
        data = json.loads(p.stdout)
    except (ValueError, TypeError) as exc:
        raise RuntimeError(f"non-JSON test result: {binary.name}: {p.stdout!r}") from exc
    data.update(exit_code=p.returncode, seconds=elapsed)
    return data


def main():
    CHECKS.mkdir(exist_ok=True)
    started = time.monotonic()
    baseline = {str(p.relative_to(ROOT)): sha(p) for p in INPUTS}
    report = {"result": "FAIL", "scenarios": 0, "assertions": 0,
              "positive_runs": [], "mutations": [], "sha256": baseline,
              "scope": "host C only; non-atomic callback boundaries; no kernel rollback",
              "timeouts_seconds": {"compile": 120, "run": 30}}
    cc = shlex.split(os.environ.get("CC", "cc"))
    try:
        if not cc or not shutil.which(cc[0]):
            raise RuntimeError("host C compiler unavailable")
        with PREFIX.with_suffix(".log").open("w") as log:
            with tempfile.TemporaryDirectory(prefix="capacity-core-test-") as temporary:
                work = Path(temporary)
                # All unmodified positive runs must pass before any mutation is built.
                for level in ("-O0", "-O2"):
                    stage(f"positive {level}: compiling production include")
                    binary = work / ("positive" + level)
                    build = compile_one(cc, binary, level, log)
                    stage(f"positive {level}: running all scenarios")
                    outcome = run_one(binary, log)
                    report["positive_runs"].append({"optimization": level, "build": build, **outcome})
                    report["assertions"] += outcome["assertions"]
                    if outcome["exit_code"] != 0 or outcome["result"] != "PASS" or outcome["failures"]:
                        raise RuntimeError(f"production positive failed at {level}; stop, no mutation credit")
                counts = {r["scenarios"] for r in report["positive_runs"]}
                if len(counts) != 1:
                    raise RuntimeError("optimization scenario counts differ")
                report["scenarios"] = counts.pop()
                text = CORE.read_text()
                mutations = [
                    ("remove-decrease-gate",
                     "    if(requested<r.before.configRaw){r.state=STCapDecreaseDeferred;return r;}\n",
                     "", "decrease", "decrease:state"),
                    ("skip-intent-persist",
                     "if(!ops->persist(ops->context,&next)){r.state=STCapIntentFailed;return r;}",
                     "if(false){r.state=STCapIntentFailed;return r;}",
                     "first-increase", "first-increase:sequence"),
                    ("claim-readback-confirmed",
                     "bool verified=dispatch.result==0&&r.hasAfter&&r.after.configRaw==requested&&\n        r.after.configAddress==r.before.configAddress&&r.after.segmentBytes==r.before.segmentBytes;",
                     "bool verified=true;", "readback-loss", "readback-loss:state"),
                    ("replay-prior-unknown",
                     "if(old.phase==STCapPending||old.phase==STCapUnknown){r.state=STCapPriorUnknown;return r;}",
                     "if(false){r.state=STCapPriorUnknown;return r;}",
                     "prior-unknown-current8-request12", "prior-unknown-current8-request12:no-replay"),
                    ("lose-original-before",
                     "old.phase==STCapNone?r.before.configRaw:old.before",
                     "r.before.configRaw", "second-increase", "second-increase:original-before"),
                ]
                for label, original, replacement, scenario, tag in mutations:
                    if text.count(original) != 1:
                        raise RuntimeError(f"mutation anchor is not unique: {label}")
                    mutant = work / (label + ".h")
                    mutant.write_text(text.replace(original, replacement, 1))
                    entry = {"label": label, "scenario": scenario, "expected_failure_tag": tag,
                             "header_sha256": sha(mutant), "runs": []}
                    report["mutations"].append(entry)
                    for level in ("-O0", "-O2"):
                        stage(f"mutation {label} {level}: compile and assert exact label")
                        binary = work / (label + level)
                        build = compile_one(cc, binary, level, log, mutant)
                        outcome = run_one(binary, log, scenario)
                        detected = (outcome["exit_code"] == 1 and outcome["result"] == "FAIL"
                                    and outcome["scenarios"] == 1 and outcome["failures"] > 0
                                    and tag in outcome["failure_tags"])
                        entry["runs"].append({"optimization": level, "build": build,
                                              "detected": detected, **outcome})
                        if not detected:
                            raise RuntimeError(f"mutation not rejected with exact expected tag: {label} {level}")
                report["result"] = "PASS"
                report["mutants_compiled_and_rejected"] = len(mutations)
                report["mutation_executions"] = sum(len(m["runs"]) for m in report["mutations"])
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as exc:
        report["result"] = "FAIL"
        report["error"] = str(exc)
        stage("FAILED: " + str(exc))
    finally:
        after = {str(p.relative_to(ROOT)): sha(p) for p in INPUTS if p.exists()}
        report["inputs_unchanged_during_run"] = after == baseline
        if after != baseline:
            report["result"] = "FAIL"
            report["error"] = "production/test inputs changed during test"
        report["seconds"] = round(time.monotonic() - started, 4)
        report["evidence"] = [str(PREFIX.with_suffix(ext)) for ext in (".json", ".log", ".sha256")]
        PREFIX.with_suffix(".sha256").write_text("".join(f"{digest}  {path}\n" for path, digest in baseline.items()))
        encoded = json.dumps(report, ensure_ascii=False, indent=2)
        PREFIX.with_suffix(".json").write_text(encoded + "\n")
        print(encoded, flush=True)
    return 0 if report["result"] == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())

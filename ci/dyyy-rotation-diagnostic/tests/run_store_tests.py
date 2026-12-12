#!/usr/bin/env python3
"""编译并执行实际纯 C 核心；所有测试使用隔离进程/真实临时目录。"""
from pathlib import Path
import argparse
import datetime
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]
CORE = ROOT / "debs/DYYY/DYYYRotationTraceStore.c"
HEADER = CORE.with_suffix(".h")
TEST = Path(__file__).with_name("test_trace_store.c")
CASES = [
    "normal", "invalid-lines", "full-queue", "lock-busy", "file-limit", "exact-limit",
    "invalid-start", "exclusive", "symlink-directory", "symlink-ancestor", "symlink-file",
    "missing-parent", "regular-directory", "public-directory", "retention", "unknown-shape",
    "nonregular", "hardlink", "enumeration-over", "enumeration-exact", "partial-eintr",
    "write-error", "zero-write", "endless-eintr", "concurrent-stop", "restart", "idle-wait",
]
FLAGS = ["-std=c11", "-O0", "-Wall", "-Wextra", "-Werror", "-pedantic", "-pthread"]
log = []
failures = []
report_path = None

def emit(text):
    print(text, flush=True)
    log.append(text)
    if report_path is not None:
        with report_path.open("a") as report:
            report.write("\n```text\n" + text + "\n```\n")

def run(args, timeout=30):
    try:
        result = subprocess.run([str(x) for x in args], text=True, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=timeout)
        return result.returncode, result.stdout
    except subprocess.TimeoutExpired as error:
        output = error.stdout or b""
        if isinstance(output, bytes):
            output = output.decode(errors="replace")
        return 124, output + f"\nTIMEOUT after {timeout}s\n"

def compile_test(cc, source, binary):
    return run([cc, *FLAGS, "-DDYYY_TRACE_TESTING", "-I", HEADER.parent,
                source, TEST, "-o", binary])

def check_case(binary, case, work, tag):
    code, output = run([binary, case, work / tag / "logs"], timeout=6)
    emit(f"{tag}: exit={code}\n{output.rstrip()}")
    if code:
        failures.append(tag)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path,
                        default=ROOT.parent / "store-review/RESULT.md")
    parser.add_argument("--only-mutants", action="store_true")
    parser.add_argument("--cc", action="append", choices=("gcc", "clang"))
    options = parser.parse_args()
    global report_path
    report_path = options.report
    report_path.parent.mkdir(parents=True, exist_ok=True)
    if not report_path.exists():
        report_path.write_text("# 纯 C 有限异步日志核心验证\n\n仅宿主测试；每轮输出追加保留。\n")
    emit("Run UTC: " + datetime.datetime.now(datetime.timezone.utc).isoformat())
    emit("Baseline requested: db92c41; pure C11/POSIX host tests only")
    compilers = [cc for cc in (options.cc or ("gcc", "clang")) if shutil.which(cc)]
    if not compilers:
        failures.append("no C compiler available")
    actual = 0
    mutant_killed = 0
    with tempfile.TemporaryDirectory(prefix="dyyy-trace-store-") as temporary:
        work = Path(temporary)
        for cc in ([] if options.only_mutants else compilers):
            code, version = run([cc, "--version"])
            emit(version.splitlines()[0] if version else cc)
            binary = work / (cc + "-test")
            code, output = compile_test(cc, CORE, binary)
            emit(f"BUILD {cc}: exit={code}\n{output.rstrip()}")
            if code:
                failures.append(cc + " build")
                continue
            for case in CASES:
                tag = cc + "-" + case
                (work / tag).mkdir()
                check_case(binary, case, work, tag)
                actual += 1
            obj = work / (cc + "-production.o")
            code, output = run([cc, *FLAGS, "-c", CORE, "-o", obj])
            if code:
                failures.append(cc + " production build")
            emit(f"PRODUCTION BUILD {cc}: exit={code}\n{output.rstrip()}")
            if not code:
                # The plain symbol listing works with both Apple nm and GNU nm.
                ncode, symbols = run(["nm", obj])
                exported = [line for line in symbols.splitlines() if re.search(r"\bT\b", line)]
                forbidden = [line for line in exported if re.search(r"apply|hook|restore|alias|ForTests|TestPause|TestLock|TestConfigure", line, re.I)]
                allocators = re.search(r"\bU\s+(?:_?malloc|_?calloc|_?realloc|_?fsync)\b", symbols)
                if ncode or forbidden or allocators:
                    failures.append(cc + " production symbols")
                emit("EXPORTED " + cc + ":\n" + "\n".join(exported))
                emit("STATIC STORE " + cc + ": " + " ".join(line for line in symbols.splitlines() if line.endswith(" store")))
        if compilers:
            original = CORE.read_text()
            mutations = [
                ("blocking-producer", "lock-busy", [
                    ("pthread_mutex_trylock(&store.queue_lock)", "pthread_mutex_lock(&store.queue_lock)")]),
                ("no-file-limit", "file-limit", [
                    ("if (record.length > DYYY_TRACE_FILE_MAX - file_bytes)", "if (false)"),
                    ("if (file_bytes == DYYY_TRACE_FILE_MAX)", "if (false)")]),
                ("delete-unrelated", "retention", [
                    ('if (strncmp(entry->d_name, "rotation-", 9)) continue;',
                     'if (strncmp(entry->d_name, "rotation-", 9)) { (void)unlinkat(directory, entry->d_name, 0); continue; }')]),
                ("accept-newline", "invalid-lines", [
                    ("if (line[i] == '\\0' || line[i] == '\\r' || line[i] == '\\n')", "if (line[i] == '\\0')")]),
            ]
            for name, case, replacements in mutations:
                source = original
                for before, after in replacements:
                    if source.count(before) != 1:
                        raise RuntimeError(f"mutation marker not unique: {name}: {before}")
                    source = source.replace(before, after)
                mutant = work / (name + ".c")
                mutant.write_text(source)
                binary = work / name
                code, output = compile_test(compilers[0], mutant, binary)
                if code:
                    emit(f"MUTANT {name} compile failure (not a kill):\n{output}")
                    failures.append(name + " mutant build")
                    continue
                tag = "mutant-" + name
                (work / tag).mkdir()
                code, output = run([binary, case, work / tag / "logs"], timeout=6)
                emit(f"MUTANT {name}: exit={code}\n{output.rstrip()}")
                if code:
                    mutant_killed += 1
                else:
                    failures.append("surviving mutant: " + name)
    emit(f"RESULT actual_cases={actual} mutants_killed={mutant_killed}/4 failures={len(failures)}")
    if failures:
        emit("FAILURES: " + ", ".join(failures))
    return bool(failures)

if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Independent 0.6.23 diagnostics suite; never counted as 57 old/30 old bad.
--source-only: Python validation and exact-copy input preparation; NO compiler.
Default: above + real host C filesystem suite at O0/O2 and labeled mutants.
--native: Foundation compilation/execution ONLY on Darwin + GITHUB_ACTIONS=true.
No product source rewrites, iOS code, network, CI dispatch or device operations.
"""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import platform
import re
import subprocess
import sys
import tempfile
import time

S = Path(__file__).resolve().parents[1]
TOOLS = ("test_diagnostics_native.m", "test_diagnostic_paths.c", "test_diagnostics.py")
INC = "STDiagnostics.inc"

def native_mutations():
    # name, exact production old/new, fixture target, required failing label
    return [
        ("default-on", 'BOOL detailed=controlValid&&control&&[control[@"detailed"] boolValue];',
         'BOOL detailed=controlValid&&(!control||[control[@"detailed"] boolValue]);', "basics", "default-detailed-false"),
        ("ring-65", '#define STD_MAX_EVENTS 64u', '#define STD_MAX_EVENTS 65u', "recording", "runtime-ring-64"),
        ("forget-failure", 'event:old[@"lastFailure"]?:@{}', 'event:@{}', "recording", "last-failure-survives-eviction"),
        ("quiet-writes", 'if(!code){lastQuietFailure=nil;return;}', 'if(!code){lastQuietFailure=nil;}', "quiet", "quiet-stable-zero-writes"),
        ("ignore-dry", 'if(!persist||![STDOps() containsObject:operation])', 'if(![STDOps() containsObject:operation])', "quiet", "dry-zero-io"),
        ("allow-unknown-phase", 'if(!session[@"id"]||![STDStages() containsObject:stage])return;', 'if(!session[@"id"])return;', "redteam", "unknown-phase-refused"),
        ("accept-numeric-bool", '&&STPathsStrictBoolean(x[@"detailed"]);', '&&[x[@"detailed"] isKindOfClass:NSNumber.class];', "corrupt", "nonbool-control-refused"),
        ("repeat-input-failure", 'if([key isEqual:lastInputsFailure])return;', 'if(NO&&[key isEqual:lastInputsFailure])return;', "dedup", "same-input-failure-notification-once"),
        ("overwrite-corrupt-log", 'if(old&&!STDLog(old))return nil;', 'if(NO&&old&&!STDLog(old))return nil;', "redteam", "invalid-log-not-overwritten"),
        ("consume-quiet-before-save", 'if(STDAppend(STD_RUNTIME,STDRow(session,@"end",code)))lastQuietFailure=fingerprint;',
         'lastQuietFailure=fingerprint;STDAppend(STD_RUNTIME,STDRow(session,@"end",code));', "retry", "quiet-store-failure-retried-after-recovery"),
        ("consume-input-before-save", 'if(STDFixedEvent(STD_RUNTIME,@"watch",stage,code))lastInputsFailure=key;',
         'lastInputsFailure=key;STDFixedEvent(STD_RUNTIME,@"watch",stage,code);', "retry", "input-store-failure-retried-after-recovery"),
        ("clobber-errno", '@finally {errno=saved;}\n}\nvoid STDiagnosticsStep', '@finally {(void)saved;}\n}\nvoid STDiagnosticsStep', "recording", "begin-preserves-errno"),
    ]

def paths_mutations():
    return [
        ("ordinary-widened", 'for (size_t i = 0; i < 4; ++i) if (!strcmp(leaf, names[i])) return true;\n    return false;',
         'for (size_t i = 0; i < 4; ++i) if (!strcmp(leaf, names[i])) return true;\n    return !strcmp(leaf,"dev.pear.swaptune.diagnostics-runtime.plist");', None, "ordinary-diagnostic-rejected"),
        ("control-overbudget", 'if (!strcmp(leaf,"dev.pear.swaptune.diagnostics-control.plist")) return 1024;',
         'if (!strcmp(leaf,"dev.pear.swaptune.diagnostics-control.plist")) return 65536;', None, "control-cap-1024"),
        ("runtime-overbudget", '!strcmp(leaf,"dev.pear.swaptune.diagnostics-ui.plist")) return 65536;',
         '!strcmp(leaf,"dev.pear.swaptune.diagnostics-ui.plist")) return 65537;', None, "runtime-cap-65536"),
        ("read-off-by-one", '(uint64_t)before.st_size > limit', '(uint64_t)before.st_size > limit+1', None, "bounded-read-rejected"),
        ("allow-hardlink", 's.st_nlink == 1 &&', 's.st_nlink >= 1 &&', None, "hardlink-lock-refused"),
        ("deny-diagnostic-write", '(!STPathsCLeaf(leaf) && !diagnosticLimit)', '(!STPathsCLeaf(leaf))', None, "atomic-diagnostic-write"),
        ("ignore-diagnostic-write-limit", 'length > (diagnosticLimit?:ST_PATHS_MAX_BYTES)', 'length > ST_PATHS_MAX_BYTES', None, "oversize-write-rejected"),
        ("lose-rollback", 'if (!renameat(dir, rollback, dir, leaf)) rollbackExists = false;',
         'if (false && !renameat(dir, rollback, dir, leaf)) rollbackExists = false;', None, "fault-after-rename-old-preserved"),
    ]

def sha(data):
    return hashlib.sha256(data).hexdigest()

def expect(condition, message):
    if not condition:
        raise AssertionError(message)

def snapshot():
    result = {}
    pending = [INC, "STPaths.h", "STDiagnostics.h"]
    while pending:
        name = pending.pop()
        expect(Path(name).name == name, ("unexpected-relative-include", name))
        if name in result:
            continue
        data = (S / "Sources" / name).read_bytes()
        result[name] = data
        for dependency in re.findall(r'^\s*#\s*(?:import|include)\s+"([^"]+)"', data.decode(), re.M):
            pending.append(dependency)
    return result, {name: (S / "Tools" / name).read_bytes() for name in TOOLS}

def altered(data, variant):
    name, old, new, _, _ = variant
    before, after = old.encode(), new.encode()
    expect(before != after and data.count(before) == 1, (name, "production-anchor-must-match-once"))
    return data.replace(before, after, 1)

def materialize(folder, sources, fixtures, change=None, native=False):
    folder.mkdir(parents=True)
    for name, data in sources.items():
        if change and name == (INC if native else "STPaths.h"):
            data = altered(data, change)
        (folder / name).write_bytes(data)
        expect((folder / name).read_bytes() == data, (name, "copy-byte-mismatch"))
    fixture = "test_diagnostics_native.m" if native else "test_diagnostic_paths.c"
    primary = folder / fixture
    primary.write_bytes(fixtures[fixture])
    return primary

def dedup_source_contract(inc):
    # Source-order only. Foundation cases below are the behavioral authority.
    expect('if(STDAppend(STD_RUNTIME,STDRow(session,@"end",code)))lastQuietFailure=fingerprint;' in inc,
           'quiet-dedup-requires-confirmed-storage')
    expect('if(STDFixedEvent(STD_RUNTIME,@"watch",stage,code))lastInputsFailure=key;' in inc,
           'input-dedup-requires-confirmed-storage')
    expect(inc.count('lastQuietFailure=fingerprint;') == 1 and inc.count('lastInputsFailure=key;') == 1,
           'no-earlier-consumption-of-dedup-key')
    expect('static BOOL STDFixedEvent(' in inc and 'return STDAppend(leaf,STDRow(s,@"event",code));' in inc,
           'fixed-event-propagates-confirmed-storage')

def prepared(sources, fixtures):
    inc, paths = sources[INC].decode(), sources["STPaths.h"].decode()
    dedup_source_contract(inc)
    for change in native_mutations():
        if change[0] not in ('consume-quiet-before-save', 'consume-input-before-save'):
            continue
        try:
            dedup_source_contract(altered(sources[INC], change).decode())
        except AssertionError as error:
            wanted = 'quiet' if 'quiet' in change[0] else 'input'
            expect(str(error) == wanted+'-dedup-requires-confirmed-storage', 'wrong-dedup-source-rejection')
        else:
            raise AssertionError('dedup-source-bad-variant-escaped')
    fixture = fixtures["test_diagnostics_native.m"].decode()
    expect(fixture.count('#include "STDiagnostics.inc"') == 1, "must-include-real-production-body-once")
    expect("ST_PATHS_IMPLEMENTATION" not in fixture, "native-fixture-must-not-touch-real-preferences")
    expect("#define ST_PATHS_C_TEST_ONLY 1" in fixtures["test_diagnostic_paths.c"].decode(), "real-paths-C-mode-required")
    strict = re.search(r'BOOL STPathsStrictBoolean\(id _Nullable value\) \{[^}]+\}', paths)
    expect(strict is not None and strict.group() in fixture, "strict-bool-must-match-production-bytes")
    expect("#define STDiagnostics" not in fixture and "#define STD" not in fixture, "no-diagnostic-body-overrides")
    exports = re.findall(r'^FOUNDATION_EXPORT\s+.*?\b(STDiagnostics\w+)\(', sources["STDiagnostics.h"].decode(), re.M)
    expect(set(exports) == {"STDiagnosticsBegin", "STDiagnosticsStep", "STDiagnosticsEnd", "STDiagnosticsRuntimeEvent", "STDiagnosticsUIEvent", "STDiagnosticsReadSummary", "STDiagnosticsSetDetailed"}, "unexpected-diagnostics-interface")
    expect(all(inc.count(name+"(") >= 1 for name in exports), "production-interface-not-implemented")
    rows = []
    for native, changes, body in [(True, native_mutations(), sources[INC]), (False, paths_mutations(), sources["STPaths.h"])]:
        source_fixture = fixture if native else fixtures["test_diagnostic_paths.c"].decode()
        for change in changes:
            expect('"'+change[4]+'"' in source_fixture, (change[0], "missing-specific-failure-label"))
            changed = altered(body, change)
            rows.append({"name": change[0], "suite": "foundation" if native else "paths", "label": change[4], "mutant_sha256": sha(changed)})
    # Preparation is deliberately real file assembly, not a behavioral emulator.
    with tempfile.TemporaryDirectory(prefix="st-diag-prepare-") as tmp:
        root = Path(tmp)
        materialize(root/"good-native", sources, fixtures, native=True)
        materialize(root/"good-paths", sources, fixtures)
        for native, changes in [(True, native_mutations()), (False, paths_mutations())]:
            for change in changes:
                materialize(root/change[0], sources, fixtures, change, native)
    return {"prepared_exact_copy": True, "native_executed": False, "native_mutants_prepared": len(native_mutations()), "paths_mutants_prepared": len(paths_mutations()), "mutations": rows}

def execute(argv, timeout, env=None):
    started = time.monotonic()
    try:
        result = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, env=env)
    except subprocess.TimeoutExpired as exc:
        raise AssertionError(("timeout-not-success", timeout, argv[0])) from exc
    return {"returncode": result.returncode, "stdout": result.stdout, "stderr": result.stderr,
            "seconds": round(time.monotonic()-started, 4)}

def run_suite(sources, fixtures, native):
    changes = native_mutations() if native else paths_mutations()
    results = []
    prefix = "DIAGNOSTICS_NATIVE" if native else "DIAGNOSTIC_PATHS"
    variants = [("good-O0", "-O0", None), ("good-O2", "-O2", None)]
    variants += [(change[0], "-O2", change) for change in changes]
    with tempfile.TemporaryDirectory(prefix="st-diag-native-" if native else "st-diag-host-") as tmp:
        for name, opt, change in variants:
            folder = Path(tmp) / name
            primary = materialize(folder, sources, fixtures, change, native)
            exe = folder / "fixture"
            if native:
                cmd = ["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-fblocks", "-Wall",
                       "-Werror=implicit-function-declaration", "-Werror=incompatible-pointer-types", opt,
                       "-I"+str(folder), str(primary), "-framework", "Foundation", "-framework", "CoreFoundation", "-o", str(exe)]
            else:
                cmd = ["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", opt,
                       "-I"+str(folder), str(primary), "-o", str(exe)]
            print(prefix+"_BUILD "+name, flush=True)
            built = execute(cmd, 120)
            expect(built["returncode"] == 0, (name, "BUILD_FAILURE_NOT_MUTANT_SUCCESS", built))
            target = change[3] if change else None
            run = execute([str(exe)] + ([target] if target else []), 30)
            if change:
                expect(run["returncode"] == 73 and run["stdout"] == "", (name, "mutant-must-fail-at-assertion", run))
                failed = prefix+"_FAIL "+change[4]
                if native:
                    lines = run["stderr"].splitlines()
                    expect(lines.count(failed) == 1 and all(line == failed or re.fullmatch(r'SWAPTUNE_DIAGNOSTIC_STORAGE_UNCONFIRMED code=-?\d+', line) for line in lines), (name, "wrong-mutant-label", run))
                else:
                    expect(run["stderr"] == failed+"\n", (name, "wrong-mutant-label", run))
            else:
                expect(run["returncode"] == 0, (name, "real-good-must-succeed", run))
                suffix = "REAL_STDIAGNOSTICS_INC_MEMORY_IO_NOT_DEVICE" if native else "REAL_STPATHS_HOST_FS_NOT_DEVICE"
                expect(re.fullmatch(prefix+r'_PASS \d+ checks; '+suffix+r'\n', run["stdout"]) is not None, (name, "good-pass-marker-missing", run))
                if native:
                    expect(all(re.fullmatch(r'SWAPTUNE_DIAGNOSTIC_STORAGE_UNCONFIRMED code=-?\d+', line) for line in run["stderr"].splitlines()), (name, "unexpected-native-stderr", run))
                else:
                    expect(not run["stderr"], (name, "unexpected-host-stderr", run))
            row = {"name": name, "compile_returncode": built["returncode"], "compile_stderr": built["stderr"],
                   "compile_seconds": built["seconds"], "expected_label": change[4] if change else None, "target": target, **run}
            results.append(row)
            print(prefix+"_RESULT "+json.dumps(row, ensure_ascii=False, sort_keys=True), flush=True)
    return {"good_runs": 2, "mutants_rejected_at_label": len(changes), "results": results}

def project_input_hashes(seeds, generated=()):
    # Fixed project inputs, including every literal quoted include in each seed.
    # System frameworks are deliberately not claimed as project source bytes.
    pending = list(seeds); result = {}; generated = set(generated)
    while pending:
        path = Path(pending.pop()).resolve()
        name = path.relative_to(S).as_posix()
        if name in result:
            continue
        data = path.read_bytes(); result[name] = sha(data)
        for dependency in re.findall(rb'^\s*#\s*(?:import|include)\s+"([^"]+)"', data, re.M):
            dependency = dependency.decode()
            if dependency in generated:
                continue
            choices = [path.parent/dependency, S/'Sources'/dependency, S/'Tools'/dependency]
            found = next((p for p in choices if p.is_file()), None)
            expect(found is not None, ('missing-local-include', name, dependency))
            pending.append(found)
    return result

def hashes(sources, fixtures):
    return {**{"Sources/"+name: sha(data) for name, data in sources.items()},
            **{"Tools/"+name: sha(data) for name, data in fixtures.items()}}

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--source-only", action="store_true")
    mode.add_argument("--native", action="store_true")
    args = parser.parse_args()
    # Explicit refusal is not a skipped/passing native result.
    if args.native and (platform.system() != "Darwin" or os.environ.get("GITHUB_ACTIONS") != "true"):
        print("DIAGNOSTICS_NATIVE_NOT_RUN: Darwin + GITHUB_ACTIONS=true required; Apple=0 device=0")
        return 2
    sources, fixtures = snapshot()
    start_hashes = hashes(sources, fixtures)
    result = {"suite": "diagnostics-0623-independent", "mode": "native" if args.native else ("source-only" if args.source_only else "source-and-host-C"),
              "Apple": 0, "iOS": 0, "device": 0, "old_57_and_old_30": "not-run-not-recounted-not-modified",
              "prepared": prepared(sources, fixtures), "tested_input_sha256": start_hashes}
    if not args.source_only:
        result["foundation" if args.native else "host_C"] = run_suite(sources, fixtures, args.native)
        if args.native:
            result["Apple"] = 1
            result["prepared"]["native_executed"] = True
    # Parent may still edit the implementation. Always pin and report both views.
    result["observed_at_end_utc"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    result["observed_end_sha256"] = {name: sha((S/name).read_bytes()) for name in start_hashes}
    result["changed_while_running"] = [name for name in start_hashes if result["observed_end_sha256"][name] != start_hashes[name]]
    result["stable_release_claim"] = False
    print("DIAGNOSTICS_RESULT "+json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2))
    expect(not result["changed_while_running"], "SOURCE_CHANGED_RECHECK_REQUIRED")
    return 0

if __name__ == "__main__":
    try:
        sys.exit(main())
    except (AssertionError, OSError) as error:
        print("DIAGNOSTICS_SUITE_FAIL "+str(error), file=sys.stderr)
        sys.exit(1)

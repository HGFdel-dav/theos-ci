#!/usr/bin/env python3
"""Exercise the pinned dm.pl serialization with synthetic files only."""
from pathlib import Path
import hashlib, io, json, os, shutil, subprocess, sys, tarfile, tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from prepare_dm import prepare
import verify_package

def make_stage(root):
    stage = root / "stage"
    (stage / "DEBIAN").mkdir(parents=True)
    (stage / "DEBIAN" / "control").write_text(
        "Package: owner-fixture\nVersion: 1.0\nArchitecture: iphoneos-arm64e\nDescription: synthetic owner test\n",
        encoding="utf-8")
    payload = stage / "Library" / "PreferenceBundles" / "Fixture.bundle"
    payload.mkdir(parents=True)
    (payload / "fixture.txt").write_text("synthetic only\n", encoding="utf-8")
    return stage

def run_dm(script, stage, output, preexec_fn=None):
    result = subprocess.run(["perl", str(script), "-Zgzip", "-z9", "-b", str(stage), str(output)],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30,
                            preexec_fn=preexec_fn)
    if result.returncode:
        raise RuntimeError("dm.pl failed: " + result.stdout[-2000:])
    if not output.is_file() or output.stat().st_size == 0:
        raise RuntimeError("dm.pl did not create synthetic package")

def inspect(deb):
    members = verify_package._ar_members(deb.read_bytes())
    found = {}
    for archive, label in (("control.tar.gz", "control"), ("data.tar.gz", "data")):
        raw = verify_package._decompress(members[archive]["bytes"],
                                         verify_package.MAX_CONTROL_TAR if label == "control" else verify_package.MAX_DATA_TAR,
                                         archive)
        parsed = verify_package._tar_members(raw, label)
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as tar:
            entries = tar.getmembers()
            if any(m.uid != 0 or m.gid != 0 for m in entries):
                raise AssertionError(archive + " contains non-root numeric owner")
            if any(m.uname != "root" or m.gname != "wheel" for m in entries):
                raise AssertionError(archive + " has unexpected owner names")
        if any(item["uid"] != 0 or item["gid"] != 0 for item in parsed.values()):
            raise AssertionError(archive + " parser observed non-root numeric owner")
        if label == "data":
            file = parsed.get("Library/PreferenceBundles/Fixture.bundle/fixture.txt")
            if not file or file["bytes"] != b"synthetic only\n" or file["mode"] != 0o644:
                raise AssertionError("owner normalization changed fixture payload or mode")
        found[archive] = len(parsed)
    return found

def archive_payload(deb):
    """Compare everything but archive ownership and container timestamps."""
    archives = verify_package._ar_members(deb.read_bytes())
    result = {}
    for name in ("control.tar.gz", "data.tar.gz"):
        raw = verify_package._decompress(archives[name]["bytes"], verify_package.MAX_DATA_TAR, name)
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as tar:
            result[name] = [(m.name, m.mode, m.type, m.size, m.linkname,
                             tar.extractfile(m).read() if m.isfile() else b"")
                            for m in tar.getmembers()]
    return result


def main(source, output, deb_output=None):
    perl = shutil.which("perl")
    if not perl:
        raise RuntimeError("Perl is required for the pinned dm.pl integration test")
    with tempfile.TemporaryDirectory(prefix="keyboard-dm-owner-") as td:
        root = Path(td)
        stage = make_stage(root)
        preexec = None
        if os.geteuid() == 0:
            if not hasattr(os, "setuid") or not hasattr(os, "setgid"):
                raise RuntimeError("cannot emulate the non-root runner on this host")
            run_uid = run_gid = 65534
            for item in [root, *root.rglob("*")]:
                os.chown(item, run_uid, run_gid)
            os.chmod(root, 0o700)
            def drop_privileges():
                os.setgid(run_gid)
                os.setuid(run_uid)
            preexec = drop_privileges
        baseline = root / "baseline.deb"
        run_dm(source, stage, baseline, preexec)
        raw_members = verify_package._ar_members(baseline.read_bytes())
        baseline_errors = {}
        baseline_data = b""
        for archive, label in (("control.tar.gz", "control"), ("data.tar.gz", "data")):
            raw_tar = verify_package._decompress(
                raw_members[archive]["bytes"],
                verify_package.MAX_CONTROL_TAR if label == "control" else verify_package.MAX_DATA_TAR,
                archive)
            if label == "data":
                baseline_data = raw_tar
            try:
                verify_package._tar_members(raw_tar, label)
            except ValueError as exc:
                if not str(exc).startswith("non-root tar owner is forbidden"):
                    raise AssertionError("baseline failed for an unrelated reason: " + str(exc)) from exc
                baseline_errors[archive] = str(exc)
            else:
                raise AssertionError(archive + " baseline unexpectedly passed strict owner verification")
        with tarfile.open(fileobj=io.BytesIO(baseline_data), mode="r:") as tar:
            baseline_owners = sorted({(m.uid, m.gid) for m in tar.getmembers() if m.name not in (".", "./")})
        if not baseline_owners or all(uid == 0 and gid == 0 for uid, gid in baseline_owners):
            raise AssertionError("unpatched dm.pl did not reproduce the non-root owner case")
        fixed = root / "dm-root-owner.pl"
        patch = prepare(source, fixed)
        changed = root / "changed-source.pl"
        changed.write_bytes(source.read_bytes() + b"\n# changed fixture\n")
        rejected_output = root / "must-not-exist.pl"
        try:
            prepare(changed, rejected_output)
        except ValueError as exc:
            if str(exc) != "pinned dm.pl SHA-256 mismatch" or rejected_output.exists():
                raise AssertionError("source mismatch did not fail before write") from exc
        else:
            raise AssertionError("unrecognized dm.pl source was accepted")
        package = root / "fixed.deb"
        run_dm(fixed, stage, package, preexec)
        checked = inspect(package)
        if archive_payload(baseline) != archive_payload(package):
            raise AssertionError("owner patch changed payload/path/type/mode")
        result = {"status": "PASS", "source_sha256": patch["input_sha256"],
                  "prepared_sha256": patch["output_sha256"], "baseline_data_owners": baseline_owners,
                  "baseline_owner_rejections": baseline_errors,
                  "fixed_archive_members": checked, "policy": "uid=0,gid=0,uname=root,gname=wheel",
                  "fixture": "synthetic files only", "install": False}
        if deb_output:
            target = Path(deb_output)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(package, target)
            result["synthetic_deb"] = {"path": str(target), "bytes": target.stat().st_size,
                                       "sha256": hashlib.sha256(target.read_bytes()).hexdigest()}
        Path(output).parent.mkdir(parents=True, exist_ok=True)
        Path(output).write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(json.dumps(result, sort_keys=True))

if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        raise SystemExit("usage: test_dm_owner.py PINNED_DM.PL REPORT.json [SYNTHETIC_DEB_OUTPUT]")
    main(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]) if len(sys.argv) == 4 else None)

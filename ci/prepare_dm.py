#!/usr/bin/env python3
"""Prepare the pinned dm.pl with explicit numeric Debian root ownership."""
from pathlib import Path
import hashlib, json, sys

DM_SHA256 = "a750fda6e9a2306b6c2b8b099e21aeca56b314179c0cd3b73c7c8636b32f5d41"
OUTPUT_SHA256 = "d6ca57f007b348f206510ff3329ed4fda6182c6f6c5d204c9cc046975f387690"
OLD = b'''\t\t\t\tif ($< == 0) {\n\n\t\t\t\t\t# Runing under fake or real root\n\t\t\t\t\t$tf->chown($stat[4], $stat[5]);\n\t\t\t\t}\n\t\t\t\telse {\n\t\t\t\t\t$tf->chown("root", "wheel");\n\t\t\t\t}\n'''
NEW = b'''\t\t\t\t# Debian package members use numeric root ownership.\n\t\t\t\t# Archive::Tar::File::chown only sets uname and gname.\n\t\t\t\t$tf->chown("root", "wheel");\n\t\t\t\t$tf->uid(0);\n\t\t\t\t$tf->gid(0);\n'''

def prepare(source, destination, report=None):
    source, destination = Path(source), Path(destination)
    raw = source.read_bytes()
    before = hashlib.sha256(raw).hexdigest()
    if before != DM_SHA256:
        raise ValueError("pinned dm.pl SHA-256 mismatch")
    if raw.count(OLD) != 1:
        raise ValueError("pinned dm.pl owner block not unique")
    fixed = raw.replace(OLD, NEW)
    if hashlib.sha256(fixed).hexdigest() != OUTPUT_SHA256:
        raise ValueError("prepared dm.pl SHA-256 mismatch")
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(fixed)
    destination.chmod(0o755)
    result = {"input_sha256": before, "output_sha256": hashlib.sha256(fixed).hexdigest(),
              "owner_policy": "all control/data USTAR members uid=0 gid=0, uname=root gname=wheel",
              "changed_blocks": 1, "output_bytes": len(fixed)}
    if report:
        Path(report).write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return result

if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        raise SystemExit("usage: prepare_dm.py PINNED_DM.PL OUTPUT.PL [REPORT.json]")
    print(json.dumps(prepare(*sys.argv[1:]), sort_keys=True))

#!/usr/bin/env python3
"""Fail-closed extraction; no Objective-C compiler is invoked here."""
import hashlib
import json
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SOURCE = ROOT / "source/DYYYFloatClearButton.xm"
OUT = HERE / "generated"
SELECTORS = (
    "dyyyShouldRunPeriodicCheck",
    "updatePeriodicCheckForApplicationActive:",
    "stopPeriodicCheck",
    "startPeriodicCheck",
    "stopTimers",
)
OLD = "[NSTimer scheduledTimerWithTimeInterval:"
NEW = "[FakeTimer scheduledTimerWithTimeInterval:"
MARKER = "/*__PRODUCTION_METHODS__*/"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def mask(text):
    """Preserve offsets/newlines, hide comments and quoted literals."""
    result = list(text)
    i = 0
    while i < len(text):
        start = i
        if text.startswith("//", i):
            end = text.find("\n", i + 2)
            i = len(text) if end < 0 else end
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            if end < 0:
                raise ValueError("unterminated comment")
            i = end + 2
        elif text[i] in "\"'":
            quote = text[i]
            i += 1
            while i < len(text):
                if text[i] == "\\":
                    i += 2
                elif text[i] == quote:
                    i += 1
                    break
                else:
                    i += 1
            else:
                raise ValueError("unterminated literal")
        else:
            i += 1
            continue
        for j in range(start, min(i, len(text))):
            if text[j] not in "\r\n":
                result[j] = " "
    return "".join(result)


def extract(text):
    code = mask(text)
    implementations = list(re.finditer(
        r"(?m)^@implementation[ \t]+HideUIButton[ \t]*$", code))
    if len(implementations) != 1:
        raise ValueError("expected one plain HideUIButton implementation")
    begin = implementations[0].end()
    end_match = re.search(r"(?m)^@end\b", code[begin:])
    if end_match is None:
        raise ValueError("missing @end")
    end = begin + end_match.start()
    found = {}
    pattern = r"(?m)^[ \t]*([-+])\s*\([^)]*\)\s*([A-Za-z_]\w*)"
    for match in re.finditer(pattern, code[begin:end]):
        start = begin + match.start()
        tail = begin + match.end()
        prefix = code[begin:start]
        if prefix.count("{") != prefix.count("}"):
            continue
        opening = code.find("{", tail, end)
        if opening < 0:
            continue
        header = code[start:opening]
        parts = re.findall(r"\b([A-Za-z_]\w*)\s*:", header)
        selector = "".join(p + ":" for p in parts) if parts else match[2]
        if selector not in SELECTORS:
            continue
        if match[1] != "-" or ";" in header or selector in found:
            raise ValueError("duplicate/non-instance method: " + selector)
        depth, close = 1, opening + 1
        while close < end and depth:
            depth += (code[close] == "{") - (code[close] == "}")
            close += 1
        if depth:
            raise ValueError("unbalanced body: " + selector)
        raw = text[start:close]
        found[selector] = {
            "text": raw,
            "line_start": text.count("\n", 0, start) + 1,
            "line_end": text.count("\n", 0, close) + 1,
        }
    if set(found) != set(SELECTORS):
        raise ValueError("missing methods: " + repr(set(SELECTORS) - set(found)))
    return found


def adapt(methods):
    raw = "\n\n".join(methods[name]["text"] for name in SELECTORS)
    if raw.count(OLD) != 1 or mask(raw).count(OLD) != 1:
        raise ValueError("factory replacement must occur exactly once")
    if methods["startPeriodicCheck"]["text"].count(OLD) != 1 or NEW in raw:
        raise ValueError("factory replacement outside startPeriodicCheck")
    adapted = raw.replace(OLD, NEW, 1)
    if adapted.replace(NEW, OLD, 1) != raw:
        raise ValueError("non-allowlisted production edit")
    return raw, adapted


def atomic_write(path, data):
    """All individual writes are at most 6 KiB."""
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + ".tmp")
    with temp.open("wb") as stream:
        for start in range(0, len(data), 6144):
            stream.write(data[start:start + 6144])
    temp.replace(path)


def json_bytes(value):
    return (json.dumps(value, indent=2, ensure_ascii=True) + "\n").encode()


def assemble():
    source_bytes = SOURCE.read_bytes()
    methods = extract(source_bytes.decode("utf-8"))
    raw, adapted = adapt(methods)
    template_bytes = (HERE / "harness.m.in").read_bytes()
    template = template_bytes.decode("utf-8")
    if template.count(MARKER) != 1:
        raise ValueError("template marker must be unique")
    labels = re.findall(r'^    \{"([A-Z0-9_]+)", \w+\},$', template, re.M)
    if len(labels) != 23 or len(set(labels)) != 23:
        raise ValueError("expected 23 unique native labels")
    generated = template.replace(MARKER, adapted).encode("utf-8")
    reproduced = extract(generated.decode("utf-8"))
    for name in SELECTORS:
        expected = methods[name]["text"].replace(OLD, NEW)
        if reproduced[name]["text"] != expected:
            raise ValueError("generated implementation differs: " + name)
    if generated.count(NEW.encode()) != 1 or OLD.encode() in generated:
        raise ValueError("generated file bypasses sole fake factory")
    inputs = {"source/DYYYFloatClearButton.xm": sha(source_bytes)}
    for filename in ("DYYYFloatClearButton.h", "DYYYFloatingButtonCoordinator.m"):
        inputs["source/" + filename] = sha((SOURCE.parent / filename).read_bytes())
    metadata = []
    for name in SELECTORS:
        method = methods[name]
        metadata.append({
            "selector": name, "line_start": method["line_start"],
            "line_end": method["line_end"],
            "raw_sha256": sha(method["text"].encode()),
            "adapted_sha256": sha(method["text"].replace(OLD, NEW).encode()),
        })
    manifest = {
        "schema": 1, "status": "PREPARED_NOT_NATIVE_RUN",
        "native_executed": False, "native_passed": 0,
        "source_sha256": inputs, "template_sha256": sha(template_bytes),
        "fixture_sha256": sha(generated),
        "methods": metadata, "raw_methods_sha256": sha(raw.encode()),
        "replacement": {"old": OLD, "new": NEW, "count": 1,
                        "selector": "startPeriodicCheck", "other_text_unchanged": True},
        "labels": labels,
        "boundaries": [
            "Only five extracted production methods run; NSObject Host is not UIKit.",
            "hideUIElements only counts; product hideUI/reset/coordinator wiring NOT run.",
            "Default mode is factory contract, not real NSTimer scheduling or 5Hz proof.",
            "Weak owner case excludes product dealloc; fade is a sentinel, not resetFadeTimer.",
            "Off-main checks use real dispatch/NSRunLoop but remain NOT RUN at preparation.",
        ],
    }
    if SOURCE.read_bytes() != source_bytes:
        raise ValueError("source changed during extraction")
    return generated, manifest


def prepare():
    generated, manifest = assemble()
    atomic_write(OUT / "PeriodicCheckFixture.m", generated)
    atomic_write(OUT / "PREPARED.json", json_bytes(manifest))
    verify()
    return manifest


def verify():
    generated, manifest = assemble()
    if (OUT / "PeriodicCheckFixture.m").read_bytes() != generated:
        raise ValueError("stale/tampered generated Objective-C")
    if (OUT / "PREPARED.json").read_bytes() != json_bytes(manifest):
        raise ValueError("stale/tampered preparation manifest")
    return manifest


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--prepare-only", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    result = verify() if args.check else prepare()
    print("PREPARED_ONLY native=0 selectors=5 replacement=1 labels=%d" %
          len(result["labels"]))

#!/usr/bin/env python3
"""Fail-closed Mach-O/archive architecture reporter for the isolated ABI probe."""
import argparse
import json
import struct
import sys

CPU_TYPE_ARM64 = 0x0100000C
CPU_SUBTYPE_ARM64E_BASE = 2
MH_OBJECT = 1
LC_BUILD_VERSION = 0x32
LC_VERSION_MIN_IPHONEOS = 0x25
PLATFORM_IOS = 2
AR_MAGIC = b"!<arch>\n"


class VerifyError(ValueError):
    pass


def require(ok, message):
    if not ok:
        raise VerifyError(message)


def version(v):
    return (v >> 16, (v >> 8) & 0xFF, v & 0xFF)


def version_text(v):
    return ".".join(map(str, version(v)))


def parse_thin(data, name):
    require(len(data) >= 32 and data[:4] == b"\xcf\xfa\xed\xfe",
            f"{name}: expected little-endian 64-bit thin Mach-O")
    magic, cpu, subtype, filetype, ncmds, command_bytes, flags, reserved = struct.unpack_from("<IiiIIIII", data)
    require(magic == 0xFEEDFACF, f"{name}: invalid Mach-O magic")
    require(cpu & 0xFFFFFFFF == CPU_TYPE_ARM64, f"{name}: wrong CPU type 0x{cpu & 0xFFFFFFFF:08x}")
    require((subtype & 0xFFFFFFFF) & 0x00FFFFFF == CPU_SUBTYPE_ARM64E_BASE,
            f"{name}: not the arm64e base subtype")
    end = 32 + command_bytes
    require(ncmds <= 10000 and end <= len(data), f"{name}: load-command bounds")
    at = 32
    build, legacy = None, None
    for _ in range(ncmds):
        require(at + 8 <= end, f"{name}: truncated load command")
        cmd, size = struct.unpack_from("<II", data, at)
        require(size >= 8 and size % 4 == 0 and at + size <= end,
                f"{name}: invalid load-command size")
        if cmd == LC_BUILD_VERSION:
            require(size >= 24 and build is None, f"{name}: bad/duplicate LC_BUILD_VERSION")
            platform, minimum, sdk, tools = struct.unpack_from("<4I", data, at + 8)
            require(24 + tools * 8 <= size, f"{name}: truncated build tools")
            build = {"platform": platform, "minimum_os": version_text(minimum),
                     "sdk": version_text(sdk)}
        elif cmd == LC_VERSION_MIN_IPHONEOS:
            require(size >= 16 and legacy is None, f"{name}: bad/duplicate LC_VERSION_MIN_IPHONEOS")
            minimum, sdk = struct.unpack_from("<II", data, at + 8)
            legacy = {"platform": PLATFORM_IOS, "minimum_os": version_text(minimum),
                      "sdk": version_text(sdk), "legacy_command": True}
        at += size
    require(at == end, f"{name}: load-command byte count mismatch")
    return {"name": name, "cpu_type": f"0x{cpu & 0xFFFFFFFF:08x}",
            "cpu_subtype_full": f"0x{subtype & 0xFFFFFFFF:08x}",
            "cpu_subtype_low24": f"0x{(subtype & 0xFFFFFFFF) & 0x00FFFFFF:06x}",
            "filetype": filetype, "build": build or legacy}


def archive_members(data):
    require(data.startswith(AR_MAGIC), "not a regular ar archive")
    at, members = len(AR_MAGIC), []
    while at < len(data):
        require(at + 60 <= len(data), "truncated ar header")
        header = data[at:at + 60]
        require(header[58:60] == b"`\n", "bad ar member trailer")
        raw_name = header[:16].decode("ascii", "strict").strip()
        size_text = header[48:58].decode("ascii", "strict").strip()
        require(size_text.isdigit(), "invalid ar member size")
        size = int(size_text)
        lo, hi = at + 60, at + 60 + size
        require(hi <= len(data), "ar member exceeds archive")
        payload = data[lo:hi]
        at = hi + (size & 1)
        require(at <= len(data), "missing ar alignment byte")
        normalized_name = raw_name.rstrip("/")
        if raw_name in ("/", "//", "/SYM64/") or normalized_name.startswith("__.SYMDEF"):
            continue
        if raw_name.startswith("#1/"):
            nlen = int(raw_name[3:])
            require(nlen <= len(payload), "bad BSD extended ar name")
            name = payload[:nlen].decode("utf-8", "replace").rstrip("\0")
            payload = payload[nlen:]
            if name.startswith("__.SYMDEF"):
                continue
        else:
            name = normalized_name
        require(payload, f"empty ar member {name}")
        members.append((name, payload))
    require(members, "archive contains no object members")
    return members


def parse_file(data, path, expected_subtype, require_platform, min_os):
    if data.startswith(AR_MAGIC):
        require(not require_platform and min_os is None,
                "platform/minimum-os checks apply to the linked executable, not an archive")
        rows = []
        for name, payload in archive_members(data):
            row = parse_thin(payload, f"{path}({name})")
            require(row["filetype"] == MH_OBJECT, f"{path}({name}): archive member is not MH_OBJECT")
            require(int(row["cpu_subtype_full"], 16) == expected_subtype,
                    f"{path}({name}): full subtype differs from supplied known-good value")
            rows.append(row)
        return {"kind": "static_archive", "members": rows}
    row = parse_thin(data, path)
    require(int(row["cpu_subtype_full"], 16) == expected_subtype,
            f"{path}: full subtype differs from supplied known-good value")
    require(row["filetype"] == 2, f"{path}: expected MH_EXECUTE linked test binary")
    build = row["build"]
    if require_platform or min_os is not None:
        require(build is not None, f"{path}: missing iOS build-version command")
    if require_platform:
        require(build["platform"] == PLATFORM_IOS, f"{path}: platform is not iOS")
    if min_os is not None:
        require(build["minimum_os"] == min_os,
                f"{path}: deployment minimum {build['minimum_os']} != requested {min_os}")
    return {"kind": "linked_macho", **row}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("path")
    ap.add_argument("--expected-subtype", required=True, type=lambda s: int(s, 0),
                    help="full 32-bit cpusubtype from an independently approved baseline")
    ap.add_argument("--require-ios", action="store_true")
    ap.add_argument("--minimum-os", help="exact expected deployment, e.g. 15.5.0")
    args = ap.parse_args()
    try:
        with open(args.path, "rb") as f:
            data = f.read()
        result = parse_file(data, args.path, args.expected_subtype,
                            args.require_ios, args.minimum_os)
        print(json.dumps(result, indent=2, sort_keys=True))
    except (OSError, UnicodeError, ValueError, struct.error) as exc:
        print("ABI_PROBE_VERIFY_FAIL: " + str(exc), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

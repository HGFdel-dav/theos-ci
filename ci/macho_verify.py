#!/usr/bin/env python3
"""Bounded static arm64e Mach-O and embedded code-page signature verifier.

This checks structure and hashes only; it does not establish Apple trust, AMFI
acceptance, device compatibility, or runtime behavior.
"""
import hashlib
import json
import math
import plistlib
import struct

MAX_IMAGE = 512 * 1024 * 1024
CPU_TYPE_ARM64 = 0x0100000C
MH_DYLIB = 6
PLATFORM_IOS = 2
LC_LOAD_DYLIB = 0x0C
LC_ID_DYLIB = 0x0D
LC_CODE_SIGNATURE = 0x1D
LC_SYMTAB = 0x02
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32
LC_RPATH = 0x8000001C
DYLIB_LOAD_COMMANDS = {0x0C, 0x80000018, 0x8000001F, 0x20, 0x80000023}
HASHES = {1: ("sha1", 20), 2: ("sha256", 32), 3: ("sha256", 20), 4: ("sha384", 48)}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def _version(value):
    return "%d.%d.%d" % ((value >> 16) & 0xFFFF, (value >> 8) & 0xFF, value & 0xFF)


def _safe_dependency(name):
    require(name and not any(x in name for x in ("/Users/", "/tmp/", "/var/jb", "..", "\\")),
            "unsafe dependency path: " + repr(name))
    if name.startswith(("/usr/lib/", "/System/Library/")):
        return
    prefix = "@loader_path/.jbroot/usr/lib/"
    if name.startswith(prefix):
        tail = name[len(prefix):]
        require("/" not in tail and tail in ("libroothide.dylib", "libsubstrate.dylib"),
                "unapproved RootHide dependency: " + name)
        return
    raise ValueError("dependency outside approved system/RootHide locations: " + name)


def _read_c_string(data, start, end, label):
    require(0 <= start < end <= len(data), label + " bounds")
    stop = data.find(b"\0", start, end)
    require(stop >= 0, label + " is not terminated")
    try:
        value = data[start:stop].decode("utf-8", "strict")
    except UnicodeDecodeError as exc:
        raise ValueError(label + " is not UTF-8") from exc
    require(value != "", label + " is empty")
    return value


def _directory_header_length(version):
    if version >= 0x20500:
        return 96
    if version >= 0x20400:
        return 88
    if version >= 0x20300:
        return 64
    if version >= 0x20200:
        return 52
    if version >= 0x20100:
        return 48
    return 44


def _verify_superblob(data, sig_offset, sig_size):
    require(sig_size >= 20 and sig_offset + sig_size == len(data),
            "code signature must be bounded and end exactly at file end")
    blob = data[sig_offset:]
    magic, length, count = struct.unpack_from(">III", blob, 0)
    require(magic == 0xFADE0CC0 and 12 <= length <= len(blob) and not any(blob[length:]),
            "bad SuperBlob or nonzero signature alignment padding")
    require(0 < count <= 128 and 12 + count * 8 <= length, "SuperBlob index bounds")
    entries, occupied = {}, [(0, 12 + count * 8)]
    for index in range(count):
        slot, offset = struct.unpack_from(">II", blob, 12 + index * 8)
        require(slot not in entries, "duplicate SuperBlob slot")
        require(offset >= 12 + count * 8 and offset + 8 <= length, "SuperBlob child offset")
        child_magic, child_length = struct.unpack_from(">II", blob, offset)
        require(child_length >= 8 and offset + child_length <= length, "SuperBlob child length")
        end = offset + child_length
        require(all(end <= lo or offset >= hi for lo, hi in occupied), "overlapping SuperBlob children")
        occupied.append((offset, end))
        entries[slot] = (child_magic, blob[offset:end])

    directories, entitlements, page_receipts = [], [], []
    code_directory_slots = set()
    for slot, (child_magic, child) in entries.items():
        if child_magic == 0xFADE7171:  # CSMAGIC_EMBEDDED_ENTITLEMENTS
            require(slot == 5, "entitlements blob in unexpected slot")
            try:
                entitlement = plistlib.loads(child[8:])
            except Exception as exc:
                raise ValueError("malformed XML entitlements") from exc
            require(isinstance(entitlement, dict) and not entitlement,
                    "non-empty/unexpected entitlements")
            entitlements.append({})
        if slot == 7:
            raise ValueError("DER entitlements are not accepted")
        if child_magic != 0xFADE0C02:  # CSMAGIC_CODEDIRECTORY
            continue
        require(slot == 0 or 0x1000 <= slot <= 0x1005,
                "CodeDirectory in unsupported slot")
        require(slot not in code_directory_slots, "duplicate CodeDirectory slot")
        code_directory_slots.add(slot)
        require(len(child) >= 44, "short CodeDirectory")
        version = struct.unpack_from(">I", child, 8)[0]
        header_length = _directory_header_length(version)
        require(version <= 0x20500 and len(child) >= header_length, "unsupported/short CodeDirectory version")
        flags, hash_offset, ident_offset, n_special, n_code, code_limit = struct.unpack_from(">6I", child, 12)
        hash_size, hash_type, cd_platform, page_bits = struct.unpack_from(">4B", child, 36)
        require(hash_type in HASHES and hash_size == HASHES[hash_type][1], "unsupported CodeDirectory hash")
        require(page_bits == 0 or 12 <= page_bits <= 16, "unsupported CodeDirectory page size")
        if version >= 0x20300:
            limit64 = struct.unpack_from(">Q", child, 56)[0]
            if code_limit == 0xFFFFFFFF:
                require(limit64 > 0, "missing CodeDirectory 64-bit code limit")
                code_limit = limit64
            else:
                require(limit64 == 0, "conflicting CodeDirectory code limits")
        require(code_limit == sig_offset and code_limit > 0,
                "CodeDirectory must cover every pre-signature byte")
        page_size = (1 << page_bits) if page_bits else code_limit
        expected_slots = math.ceil(code_limit / page_size)
        require(n_code == expected_slots and n_code > 0, "CodeDirectory code-slot count")
        require(n_special <= 64 and hash_offset >= n_special * hash_size,
                "CodeDirectory special hash table bounds")
        special_start = hash_offset - n_special * hash_size
        require(header_length <= special_start and hash_offset + n_code * hash_size <= len(child),
                "CodeDirectory hash table bounds")
        identifier = _read_c_string(child, ident_offset, len(child), "CodeDirectory identifier")
        require(ident_offset >= header_length and ident_offset < special_start,
                "CodeDirectory identifier overlaps hash table")
        algorithm, _ = HASHES[hash_type]
        hasher = getattr(hashlib, algorithm)
        for page_index in range(n_code):
            start = page_index * page_size
            end = min(start + page_size, code_limit)
            actual = hasher(data[start:end]).digest()[:hash_size]
            at = hash_offset + page_index * hash_size
            stored = child[at:at + hash_size]
            require(actual == stored, "code-page hash mismatch at page %d" % page_index)
            page_receipts.append({"directory_slot": slot, "page": page_index, "start": start,
                                  "end_exclusive": end, "algorithm": algorithm,
                                  "digest_hex": stored.hex()})
        # Verify special-slot hashes whenever the slot or its blob is represented.
        for special_slot in range(1, n_special + 1):
            at = hash_offset - special_slot * hash_size
            stored = child[at:at + hash_size]
            target = entries.get(special_slot)
            if target is None:
                require(stored == bytes(hash_size), "unmatched CodeDirectory special-slot hash")
            else:
                require(stored == hasher(target[1]).digest()[:hash_size],
                        "CodeDirectory special-slot hash mismatch")
        directories.append({"slot": slot, "identifier": identifier, "version": hex(version),
                            "flags": flags, "hash_type": hash_type, "hash_algorithm": algorithm,
                            "hash_size": hash_size, "code_limit": code_limit,
                            "page_size": page_size, "code_pages": n_code,
                            "special_slots": n_special, "platform": cd_platform})
    require(0 in code_directory_slots, "missing primary CodeDirectory")
    require(any(item["hash_type"] in (2, 3, 4) for item in directories),
            "no SHA-256/SHA-384 CodeDirectory")
    return {"code_directories": directories, "page_receipts": page_receipts,
            "entitlements": entitlements,
            "scope": "embedded hashes only; no Apple trust, AMFI, resources, or runtime certification"}


def verify_macho(data, filename="<memory>"):
    """Verify one thin iOS arm64e MH_DYLIB without loading or executing it."""
    require(isinstance(data, bytes) and 64 <= len(data) <= MAX_IMAGE, "invalid Mach-O size")
    require(data[:4] == b"\xcf\xfa\xed\xfe", "must be thin little-endian Mach-O64")
    magic, cpu, subtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<8I", data)
    require(cpu == CPU_TYPE_ARM64 and subtype == 0x80000002, "arm64e CPU/subtype required")
    require(filetype == MH_DYLIB, "Mach-O filetype must be MH_DYLIB")
    require(ncmds <= 4096 and 32 + sizeofcmds <= len(data), "Mach-O load-command bounds")
    command_end, pos = 32 + sizeofcmds, 32
    signature, symtab = None, None
    platform_versions, dependencies, rpaths, install_name = [], [], [], None
    for _ in range(ncmds):
        require(pos + 8 <= command_end, "truncated Mach-O load command")
        command, size = struct.unpack_from("<II", data, pos)
        require(size >= 8 and size % 4 == 0 and pos + size <= command_end,
                "invalid Mach-O load-command size")
        if command == LC_BUILD_VERSION:
            require(size >= 24, "short LC_BUILD_VERSION")
            platform, minimum, sdk, tools = struct.unpack_from("<4I", data, pos + 8)
            ntools = struct.unpack_from("<I", data, pos + 20)[0]
            require(24 + ntools * 8 <= size, "LC_BUILD_VERSION tool bounds")
            platform_versions.append((platform, minimum, sdk))
        elif command == LC_VERSION_MIN_IPHONEOS:
            require(size >= 16, "short LC_VERSION_MIN_IPHONEOS")
            minimum, sdk = struct.unpack_from("<II", data, pos + 8)
            platform_versions.append((PLATFORM_IOS, minimum, sdk))
        elif command in DYLIB_LOAD_COMMANDS or command == LC_ID_DYLIB:
            require(size >= 24, "short Mach-O dylib command")
            name_offset = struct.unpack_from("<I", data, pos + 8)[0]
            require(24 <= name_offset < size, "dylib name offset bounds")
            name = _read_c_string(data, pos + name_offset, pos + size, "dylib name")
            if command == LC_ID_DYLIB:
                require(install_name is None, "duplicate LC_ID_DYLIB")
                install_name = name
            else:
                _safe_dependency(name)
                dependencies.append(name)
        elif command == LC_RPATH:
            require(size >= 12, "short LC_RPATH")
            path_offset = struct.unpack_from("<I", data, pos + 8)[0]
            require(12 <= path_offset < size, "LC_RPATH string offset bounds")
            path = _read_c_string(data, pos + path_offset, pos + size, "LC_RPATH")
            require(path.startswith(("/usr/lib/", "/System/Library/", "@loader_path/.jbroot/"))
                    and not any(x in path for x in ("/Users/", "/tmp/", "/var/jb", "..", "\\")),
                    "unapproved LC_RPATH: " + path)
            rpaths.append(path)
        elif command == LC_CODE_SIGNATURE:
            require(size == 16 and signature is None, "invalid/duplicate LC_CODE_SIGNATURE")
            signature = struct.unpack_from("<II", data, pos + 8)
        elif command == LC_SYMTAB:
            require(size == 24 and symtab is None, "invalid/duplicate LC_SYMTAB")
            symtab = struct.unpack_from("<4I", data, pos + 8)
        elif command == 0x19:  # LC_SEGMENT_64: bound each mapped file range.
            require(size >= 72, "short LC_SEGMENT_64")
            file_offset, file_size = struct.unpack_from("<QQ", data, pos + 40)
            nsects = struct.unpack_from("<I", data, pos + 64)[0]
            require(72 + nsects * 80 == size, "LC_SEGMENT_64 section bounds")
            require(file_offset <= len(data) and file_size <= len(data) - file_offset,
                    "LC_SEGMENT_64 file range")
        pos += size
    require(pos == command_end and signature is not None, "load-command count/size or signature missing")
    require(len(platform_versions) == 1, "exactly one iOS platform-version command required")
    platform, minimum, sdk = platform_versions[0]
    require(platform == PLATFORM_IOS and minimum == 0x000F0000 and sdk == 0x000F0500,
            "expected iOS minimum 15.0 and SDK 15.5")
    sig_offset, sig_size = signature
    require(sig_offset >= command_end and sig_offset + sig_size <= len(data), "signature range bounds")
    signature_report = _verify_superblob(data, sig_offset, sig_size)
    imports = []
    if symtab:
        symoff, nsyms, stroff, strsize = symtab
        require(nsyms <= 2_000_000 and strsize <= len(data), "Mach-O symbol-table limits")
        require(symoff <= len(data) and nsyms * 16 <= len(data) - symoff
                and stroff <= len(data) and strsize <= len(data) - stroff,
                "Mach-O symbol-table bounds")
        strings = data[stroff:stroff + strsize]
        for index in range(nsyms):
            string_index, n_type, n_sect, desc, value = struct.unpack_from("<IBBHQ", data, symoff + index * 16)
            if n_type & 0xE0 or not (n_type & 1) or (n_type & 0x0E) != 0:
                continue
            imports.append(_read_c_string(strings, string_index, len(strings), "import symbol"))
    for name in imports:
        require(not any(x in name for x in ("/Users/", "/tmp/", "/var/jb")),
                "unsafe import symbol: " + name)
    return {"file": filename, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(),
            "architecture": "arm64e", "cpu_type": hex(cpu), "cpu_subtype": hex(subtype),
            "filetype": filetype, "platform": "iOS", "minimum_ios": _version(minimum),
            "sdk": _version(sdk), "dependencies": dependencies, "rpaths": rpaths,
            "install_name": install_name, "import_count": len(imports),
            "signature": signature_report}


def main(argv=None):
    import argparse
    from pathlib import Path
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("macho", help="thin Mach-O file to inspect (never executed)")
    args = parser.parse_args(argv)
    try:
        path = Path(args.macho)
        result = verify_macho(path.read_bytes(), path.name)
    except (OSError, ValueError, struct.error) as exc:
        parser.exit(1, "MACHO_VERIFY_FAIL: %s\n" % exc)
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

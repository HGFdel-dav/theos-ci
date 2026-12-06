#!/usr/bin/env python3
"""Reuse verified SwapTune code-page parser; DYYY adds strict dual-fat bounds. No trust claim."""
import hashlib, math, struct
ORIGIN_SHA256 = "111f05399a93d605550e25a057246cf91220208ae3c5906f539160efe371b6db"

def require(ok, message):
    if not ok:
        raise ValueError(message)

def plist(data):
    import plistlib
    return plistlib.loads(data)

def signature(data, offset, size):
    """Verify every embedded CodeDirectory's code pages, not Apple trust."""
    require(0 <= offset and offset + size <= len(data) and size >= 12, "signature range")
    blob = data[offset:offset + size]
    magic, length, count = struct.unpack_from(">III", blob)
    require(magic == 0xfade0cc0 and 12 + count * 8 <= length <= size, "signature SuperBlob")
    directories, entitlements = [], None
    for i in range(count):
        slot, at = struct.unpack_from(">II", blob, 12 + i * 8)
        require(12 + count * 8 <= at and at + 8 <= length, "signature child range")
        cmagic, clen = struct.unpack_from(">II", blob, at)
        require(clen >= 8 and at + clen <= length, "signature child length")
        child = blob[at:at + clen]
        if cmagic == 0xfade0c02:
            require(clen >= 44, "short CodeDirectory")
            fields = struct.unpack_from(">9I4B", child)
            _, _, version, flags, hoff, ident, special, slots, limit, hsize, htype, _, bits = fields
            if version >= 0x20300 and clen >= 64:
                wide = struct.unpack_from(">Q", child, 56)[0]
                limit = wide or limit
            algos = {1: ("sha1", 20), 2: ("sha256", 32), 3: ("sha256", 20), 4: ("sha384", 48)}
            require(htype in algos and hsize == algos[htype][1], "unsupported signature hash")
            require(bits <= 16 and 32 <= limit == offset, "CodeDirectory must cover the complete pre-signature region")
            page = (1 << bits) if bits else limit
            require(slots == math.ceil(limit / page) and slots > 0, "CodeDirectory slot count")
            require(hoff >= 44 + special * hsize and hoff + slots * hsize <= clen,
                    "CodeDirectory hash table bounds")
            require(44 <= ident < clen and b"\0" in child[ident:], "CodeDirectory identifier")
            for index in range(slots):
                actual = hashlib.new(algos[htype][0], data[index * page:min((index + 1) * page, limit)]).digest()[:hsize]
                stored = child[hoff + index * hsize:hoff + (index + 1) * hsize]
                require(actual == stored, "code-page hash mismatch at page " + str(index))
            directories.append({"slot": slot, "hash_type": htype, "code_pages": slots,
                                "code_limit": limit, "flags": flags})
        elif slot == 5:
            require(cmagic == 0xfade7171, "wrong XML entitlements blob")
            entitlements = plist(child[8:])
    require(directories, "no embedded CodeDirectory")
    return {"code_directories": directories, "xml_entitlements": entitlements,
            "scope": "code pages only; no Apple trust or resource/special-slot certification"}

def images(data):
    if data[:4] in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
        count = struct.unpack_from(">I", data, 4)[0]
        wide = data[:4] == b"\xca\xfe\xba\xbf"
        step = 32 if wide else 20
        require(0 < count <= 8 and 8 + step * count <= len(data), "invalid fat Mach-O")
        result = []
        for i in range(count):
            fields = struct.unpack_from(">IIQQII" if wide else ">5I", data, 8 + step * i)
            cpu, sub, offset, size = fields[:4]
            require(offset >= 8 + step * count and size >= 32 and offset + size <= len(data), "fat slice range")
            slice_images = images(data[offset:offset + size])
            require(len(slice_images) == 1 and slice_images[0]["cpu"] == cpu
                    and slice_images[0]["subtype"] == sub, "fat slice architecture mismatch")
            result.extend(slice_images)
        return result
    require(len(data) >= 32 and data[:4] == b"\xcf\xfa\xed\xfe", "not 64-bit little-endian Mach-O")
    _, cpu, subtype, filetype, count, command_size, flags, _ = struct.unpack_from("<8I", data)
    require(count <= 10000 and 32 + command_size <= len(data), "Mach-O load-command bounds")
    arch = "arm64e" if cpu == 0x100000c and subtype & 0xffffff == 2 else (
        "arm64" if cpu == 0x100000c and subtype & 0xffffff == 0 else "unsupported")
    d = {"cpu": cpu, "subtype": subtype, "arch": arch, "filetype": filetype,
         "flags": flags, "minimum_os": None, "sdk": None, "platform": None,
         "load_targets": [], "install_name": None, "imports": [], "public_own_symbols": []}
    sig, symtab, at = None, None, 32
    version_string = lambda v: f"{v >> 16}.{(v >> 8) & 255}.{v & 255}"
    for _ in range(count):
        require(at + 8 <= 32 + command_size, "truncated load command")
        cmd, size = struct.unpack_from("<II", data, at)
        require(size >= 8 and size % 4 == 0 and at + size <= 32 + command_size, "bad load command size")
        if cmd == 0x32:
            require(size >= 24, "short LC_BUILD_VERSION")
            platform, minimum, sdk, _ = struct.unpack_from("<4I", data, at + 8)
            d.update(platform=platform, minimum_os=version_string(minimum), sdk=version_string(sdk))
        elif cmd == 0x25:
            require(size >= 16, "short LC_VERSION_MIN_IPHONEOS")
            minimum, sdk = struct.unpack_from("<II", data, at + 8)
            d.update(platform=2, minimum_os=version_string(minimum), sdk=version_string(sdk))
        elif cmd in (0xc, 0xd, 0x80000018, 0x8000001f, 0x80000023):
            require(size >= 24, "short dylib command")
            name_at = struct.unpack_from("<I", data, at + 8)[0]
            require(24 <= name_at < size and b"\0" in data[at + name_at:at + size], "bad dylib name")
            name = data[at + name_at:at + size].split(b"\0", 1)[0].decode()
            if cmd == 0xd:
                d["install_name"] = name
            else:
                d["load_targets"].append(name)
        elif cmd == 0x1d:
            require(size == 16 and sig is None, "bad/duplicate LC_CODE_SIGNATURE")
            sig = struct.unpack_from("<II", data, at + 8)
        elif cmd == 2:
            require(size == 24 and symtab is None, "bad/duplicate LC_SYMTAB")
            symtab = struct.unpack_from("<4I", data, at + 8)
        at += size
    require(at == 32 + command_size and sig is not None and sig[0] >= at, "missing/overlapping signature")
    d["signature"] = signature(data, *sig)
    if symtab:
        symoff, nsyms, stroff, strsize = symtab
        require(symoff + nsyms * 16 <= len(data) and stroff + strsize <= len(data), "symbol table bounds")
        strings = data[stroff:stroff + strsize]
        for i in range(nsyms):
            index, kind, section, _, _ = struct.unpack_from("<IBBHQ", data, symoff + i * 16)
            require(index < strsize and b"\0" in strings[index:], "bad symbol string")
            name = strings[index:].split(b"\0", 1)[0].decode(errors="replace")
            if not kind & 0xe0 and kind & 1:
                if kind & 0x0e == 0:
                    d["imports"].append(name)
                elif not kind & 0x10 and (name.startswith("_ST") or "$_ST" in name):
                    d["public_own_symbols"].append(name)
    return [d]


def verify_dual(data):
    require(64 <= len(data) <= 32 * 1024 * 1024, "invalid DYYY image size")
    require(data[:4] in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"), "DYYY must be dual-slice fat Mach-O")
    wide = data[:4] == b"\xca\xfe\xba\xbf"
    count = struct.unpack_from(">I", data, 4)[0]
    step = 32 if wide else 20
    require(count == 2 and 8 + step * count <= len(data), "DYYY requires exactly two architectures")
    ranges, result = [], []
    for index in range(count):
        fields = struct.unpack_from(">IIQQII" if wide else ">5I", data, 8 + step * index)
        cpu, sub, offset, size, alignment = fields[:5]
        require(cpu == 0x100000c and sub & 0xffffff in (0, 2), "unsupported fat architecture")
        require(alignment <= 20 and offset % (1 << alignment) == 0, "fat alignment")
        require(offset >= 8 + step * count and size >= 32 and offset + size <= len(data), "fat slice bounds")
        require(all(offset + size <= a or offset >= b for a, b in ranges), "overlapping fat slices")
        ranges.append((offset, offset + size))
        thin = data[offset:offset + size]
        require(thin[:4] == b"\xcf\xfa\xed\xfe", "nested/non-arm64 Mach-O")
        d = images(thin)[0]
        require(d["cpu"] == cpu and d["subtype"] == sub, "fat/thin architecture disagreement")
        require(d["filetype"] == 6 and d["platform"] == 2 and d["sdk"] == "15.5.0", "wrong DYYY product/platform/SDK")
        minimum = tuple(int(x) for x in d["minimum_os"].split("."))
        require((14, 0, 0) <= minimum <= (15, 5, 0), "incompatible deployment minimum")
        pos = 32
        uuid = None
        for _ in range(struct.unpack_from("<I", thin, 16)[0]):
            command, n = struct.unpack_from("<2I", thin, pos)
            if command == 0x1b:
                require(uuid is None and n == 24, "bad/duplicate Mach-O UUID")
                uuid = thin[pos + 8:pos + 24].hex()
            pos += n
        require(uuid is not None, "missing DYYY UUID")
        result.append({"arch":d["arch"],"cpu":cpu,"subtype":sub,"slice_offset":offset,"slice_size":size,"uuid":uuid,"minimum_os":d["minimum_os"],"sdk":d["sdk"],"platform":d["platform"],"install_name":d["install_name"],"load_targets":d["load_targets"],"import_count":len(d["imports"]),"signature":d["signature"]})
    require({x["arch"] for x in result} == {"arm64", "arm64e"}, "required architectures missing/duplicated")
    return {"sha256":hashlib.sha256(data).hexdigest(),"bytes":len(data),"slices":result,"signature_scope":"embedded code pages only; Apple trust, resources and special slots not certified"}


if __name__ == "__main__":
    import json, pathlib, sys
    try:
        print(json.dumps(verify_dual(pathlib.Path(sys.argv[1]).read_bytes()), indent=2))
    except ValueError as error:
        print("IMAGE_VERIFY_FAIL: " + str(error), file=sys.stderr)
        raise SystemExit(1)

#!/usr/bin/env python3
"""Strict alpha504 signature-only adaptation. No trust/runtime claim or generic signer."""
import hashlib
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]
REL = 'Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib'
SOURCE = ROOT / 'vendor/alpha504' / REL
SOURCE_SHA = '2c323ddc0f4de900775b74859e25e5ed5ced92e387389fd8294d74f9d3061307'
IDENTIFIER = b'ParallelX.dylib.804c181c.unsigned\0'
REQUIREMENTS_SHA = 'a225b9969a6d74fa5725891a9d1f74ae987680398de0e4a3fe20489c4e126090'
# Closed inventory derived from the exact user-supplied alpha504 DEB.
IMAGES = {
    'main': {'rel': REL, 'sha256': SOURCE_SHA, 'commands': (42, 6176),
             'signature_offset': 742384, 'pages': 182, 'exec_limit': 606208,
             'identifier': IDENTIFIER, 'requirements_bytes': 152,
             'requirements_sha256': REQUIREMENTS_SHA},
    'prefs': {'rel': 'Library/PreferenceBundles/ParallelXPrefs.bundle/ParallelXPrefs',
              'sha256': '08dbff76a99fe9459ad1cc464640c4c76ea7b72819d718f2aaa34d4129ba9ebf',
              'commands': (53, 6904), 'signature_offset': 532592, 'pages': 131,
              'exec_limit': 376832, 'identifier': b'ParallelXPrefs.804c181c.unsigned\0',
              'requirements_bytes': 148,
              'requirements_sha256': '71e681bda76faf3b4a7063d8763102cd4a86ed66dd684a7e6f3dd66184903b87'}
}

def profile(image):
    require(image in IMAGES, 'unexpected vendor image')
    return IMAGES[image]

def require(ok, message):
    if not ok:
        raise ValueError(message)

def sha(data):
    return hashlib.sha256(data).hexdigest()

def structure(raw, image="main"):
    cfg = profile(image)
    require(32 + cfg["commands"][1] <= len(raw) <= 850000, 'image size')
    require(struct.unpack_from('<3I', raw) == (0xfeedfacf, 0x100000c, 0x80000002), 'arm64e header')
    count, size = struct.unpack_from('<II', raw, 16)
    require((count, size) == cfg["commands"], 'load command inventory')
    pos = 32
    sig = link = None
    for _ in range(count):
        cmd, n = struct.unpack_from('<II', raw, pos)
        require(n >= 8 and n % 8 == 0 and pos+n <= 32+size, 'load command bounds')
        if cmd == 0x1d:
            require(sig is None and n == 16 and pos+n == 32+size, 'signature command')
            sig = (pos, *struct.unpack_from('<II', raw, pos+8))
        if cmd == 0x19 and raw[pos+8:pos+24].rstrip(b'\0') == b'__LINKEDIT':
            require(link is None and n == 72, 'linkedit command')
            link = (pos, *struct.unpack_from('<4Q', raw, pos+24))
        pos += n
    require(pos == 32+size and sig is not None and link is not None, 'missing load commands')
    so, sn = sig[1:]
    require(so == cfg["signature_offset"] and 12 <= sn <= 65536 and so+sn <= len(raw), 'signature file bounds')
    require(len(raw)-(so+sn) < 16 and not any(raw[so+sn:]), 'trailing non-signature bytes')
    return sig, link

def directories(raw, allow_original=False, image="main"):
    cfg = profile(image)
    sig, _ = structure(raw, image)
    so, sn = sig[1:]
    s = raw[so:so+sn]
    magic, length, count = struct.unpack_from('>3I', s)
    require(magic == 0xfade0cc0 and count == 3 and 36 <= length <= sn, 'superblob header')
    require(not any(s[length:]), 'signature trailing padding')
    blobs, intervals = {}, []
    expected = {0:0xfade0c02, 2:0xfade0c01, 4096:0xfade0c02}
    for i in range(count):
        slot, off = struct.unpack_from('>II', s, 12+8*i)
        require(slot in expected and slot not in blobs and 36 <= off <= length-8, 'blob slot or offset')
        kind, n = struct.unpack_from('>II', s, off)
        require(kind == expected[slot] and 8 <= n <= length-off, 'blob type or length')
        require(all(off+n <= a or off >= b for a,b in intervals), 'overlapping blobs')
        intervals.append((off,off+n)); blobs[slot] = s[off:off+n]
    require(set(blobs) == set(expected), 'missing signature directory')
    require(len(blobs[2]) == cfg["requirements_bytes"] and sha(blobs[2]) == cfg["requirements_sha256"], 'requirements changed')
    end = 36
    for a,b in sorted(intervals):
        require(not any(s[end:a]), 'unaccounted signature bytes'); end = b
    require(not any(s[end:length]), 'unaccounted signature tail')
    result = []
    for slot, ht, hs in ((0,1,20),(4096,2,32)):
        cd = blobs[slot]
        require(len(cd) >= 88, 'short directory')
        ver, flags, ho, ident, ns, nc, limit = struct.unpack_from('>7I', cd, 8)
        require((ver,flags,ident,ns,nc,limit)==(0x20400,0,88,2,cfg["pages"],so), 'directory identity or limits')
        require(struct.unpack_from('4B', cd, 36)==(hs,ht,0,12), 'directory algorithm')
        require(cd[40:64] == bytes(24), 'scatter/team/alternate limit')
        require(struct.unpack_from('>3Q', cd, 64)==(0,cfg["exec_limit"],0), 'executable segment flags')
        require(ho == 88+len(cfg["identifier"])+ns*hs and len(cd) == ho+nc*hs, 'hash table bounds')
        require(cd[88:ho-ns*hs] == cfg["identifier"], 'identifier changed')
        digest = hashlib.sha1 if ht==1 else hashlib.sha256
        require(cd[ho-hs:ho] == bytes(hs), 'unexpected external special slot')
        require(cd[ho-2*hs:ho-hs] == digest(blobs[2]).digest(), 'requirements special hash')
        bad = []
        for page in range(nc):
            data = raw[page*4096:min((page+1)*4096,limit)]
            if cd[ho+page*hs:ho+(page+1)*hs] != digest(data).digest():
                bad.append(page)
        expected_bad = []  # alpha504's original pages are all hash-valid.

        require(bad == expected_bad, 'invalid code pages: '+str((slot,bad)))
        result.append({'slot':slot,'hash_type':ht,'pages':nc,'bad_pages':bad})
    return result, blobs[2]

def original(raw, image="main"):
    require(sha(raw) == profile(image)["sha256"], 'not exact alpha504 input')
    return directories(raw, allow_original=True, image=image)

def verify(source, staged, image="main"):
    """Only precise ldid header-size fields and signature may differ; all else exact."""
    original(source, image)
    s_sig, s_link = structure(source, image)
    sig, link = structure(staged, image)
    require(sig[0:2] == s_sig[0:2] and link[0] == s_link[0], 'signature/layout moved')
    require(len(staged) == ((sig[1]+sig[2]+15)&~15), 'ldid output alignment')
    lp, vm, vs, fo, fs = link
    require(fs == sig[1]+sig[2]-fo and vs == ((fs+16383)&~16383), 'linkedit size equations')
    a,b = bytearray(source[:s_sig[1]]), bytearray(staged[:sig[1]])
    # __LINKEDIT vmsize/filesize, LC_CODE_SIGNATURE datasize ONLY.
    for o,n in ((lp+32,8),(lp+48,8),(sig[0]+12,4)):
        a[o:o+n] = b'\0'*n; b[o:o+n] = b'\0'*n
    require(a == b, 'non-signature bytes changed')
    pages, _ = directories(staged, image=image)
    return {'image':image,'source_sha256':sha(source),'staged_sha256':sha(staged),
            'signature_only':True,'no_entitlements_or_cms':True,'directories':pages,
            'runtime_verified':False}

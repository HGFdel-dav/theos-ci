"""Offline thin arm64e integrity checks; no CMS, certificate or origin verdict."""
import hashlib
from struct import unpack_from


def _check(ok, reason):
    if not ok:
        raise ValueError(reason)


_DIAG_RUNTIME_MARKERS=(b'com.wkk.copylogx.diag',b'event=diag_target_loaded',
                       b'event=darwin_received name=',b'os_log_create',b'os_log_with_type')

def _verify_diag_runtime_markers(data):
    # Hidden internal C symbol names are intentionally stripped from release dylibs.
    # Verify retained runtime strings and imported logging APIs instead of implementation names.
    for item in _DIAG_RUNTIME_MARKERS:
        _check(item in data,'missing diagnostic runtime marker '+str(item))


def _read(fmt, data, at=0):
    from struct import calcsize
    _check(0 <= at <= len(data) - calcsize(fmt), 'truncated structure')
    return unpack_from(fmt, data, at)


def _commands(data):
    _check(type(data) is bytes, 'immutable bytes required')
    magic, cpu, sub, kind, count, size, _, reserved = _read('<8I', data)
    _check((magic, cpu) == (0xfeedfacf, 0x100000c) and sub in (2, 0x80000002),
           'expected thin arm64e')
    p, end = 32, 32 + size
    _check(not reserved and 0 < count <= size // 8 and end <= len(data), 'header')
    for _ in range(count):
        cmd, n = _read('<II', data, p)
        _check(n >= 8 and not n % 8 and p + n <= end, 'load command bounds')
        yield cmd, data[p:p+n]
        p += n
    _check(p == end, 'load command count')


def _name(field):
    name = field.rstrip(b'\0')
    _check(name and b'\0' not in name, 'invalid segment/section name')
    return name


def _segments(data, commands, limit):
    end = 32 + sum(len(c) for _, c in commands)
    segments, sections = {}, {}
    last_file = last_vm = 0
    for cmd, c in commands:
        if cmd != 0x19:
            continue
        raw, vm, vs, off, size, _, prot, count, _ = _read('<16s4Q4I', c, 8)
        seg = _name(raw)
        _check(len(c) == 72 + 80 * count and seg not in segments, 'segment layout')
        _check(last_file <= off <= off + size <= len(data) and size <= vs
               and last_vm <= vm <= vm + vs < 2**64, 'segment bounds')
        last_file, last_vm = off + size, vm + vs
        segments[seg] = (off, last_file)
        if seg == b'__LINKEDIT':
            _check(not count and off <= limit and last_file == len(data), 'linkedit')
        else:
            _check(last_file <= limit, 'segment overlaps signature')
        if seg == b'__TEXT':
            _check(off == 0 and size >= end and prot == 5, 'text mapping')
        cursor = vm
        for i in range(count):
            raw, owner, addr, n, pos, align, _, _, flags = _read('<16s16sQQ5I', c, 72+80*i)
            key = (seg, _name(raw))
            _check(owner == c[8:24] and key not in sections and align <= 31
                   and cursor <= addr <= addr + n <= last_vm, 'section layout')
            cursor = addr + n
            ty = flags & 255
            if ty not in (1, 12, 18):  # not zero-fill
                _check(pos == off + addr - vm and end <= pos and pos+n <= last_file,
                       'section file mapping')
            sections[key] = (ty, pos, n)
    _check({b'__TEXT', b'__LINKEDIT'} <= segments.keys(), 'missing segments')
    return sections


def _blobs(sig):
    magic, length, count = _read('>III', sig)
    cursor = 12 + 8 * count
    _check(magic == 0xfade0cc0 and 1 <= count <= 10 and cursor <= length <= len(sig)
           and not any(sig[length:]), 'SuperBlob bounds/padding')
    special = {2: 0xfade0c01, 5: 0xfade7171, 7: 0xfade7172, 0x10000: 0xfade0b01}
    blobs = {}
    for pos, slot in sorted((_read('>II', sig, 12+8*i)[::-1]) for i in range(count)):
        _check(pos == cursor and slot not in blobs, 'signature index overlap/gap/duplicate')
        tag, n = _read('>II', sig, pos)
        cursor = pos + n
        cd = slot == 0 or 0x1000 <= slot < 0x1005
        _check(8 <= n and cursor <= length and tag == (0xfade0c02 if cd else special.get(slot)),
               'signature slot type/length')
        blobs[slot] = sig[pos:cursor]
    _check(cursor == length and 0 in blobs, 'missing primary or unindexed bytes')
    return blobs


_HASH = {1: ('sha1', 20), 2: ('sha256', 32), 3: ('sha256', 20), 4: ('sha384', 48)}
_HEADER = {0x20001: 44, 0x20100: 48, 0x20200: 52, 0x20300: 64, 0x20400: 88, 0x20500: 96}


def _directory(data, limit, blobs, slot):
    cd = blobs[slot]
    ver, _, hashes, ident, special, pages, covered, width, typ, _, shift, spare = _read(
        '>7I4BI', cd, 8)
    _check(ver in _HEADER and _HEADER[ver] <= len(cd) and not spare, 'CodeDirectory header')
    _check(typ in _HASH and width == _HASH[typ][1], 'hash type/width')
    _check(shift in (12, 14) and covered == limit, 'page size or code limit')
    page = 1 << shift
    _check(pages == (limit+page-1)//page and hashes + pages*width == len(cd), 'page coverage')
    start = hashes - special * width
    _check(_HEADER[ver] <= ident < start and 0 <= special <= 11, 'special slot bounds')
    _check(ver < 0x20100 or not any(cd[44:48]), 'scatter unsupported')
    _check(ver < 0x20300 or not any(cd[52:64]), 'unexpected 64-bit limit/spare')
    _check(ver < 0x20500 or not any(cd[92:96]), 'pre-encryption unsupported')
    team = _read('>I', cd, 48)[0] if ver >= 0x20200 else 0
    _check(not team or ident < team < start < len(cd) and cd.find(b'\0', team, start) > team,
           'team offset')
    stop = cd.find(b'\0', ident, team or start)
    _check(stop > ident, 'identifier')
    if ver >= 0x20400:
        base, span = _read('>QQ', cd, 64)
        _check(base + span <= limit, 'executable range')
    name = _HASH[typ][0]
    for k in (2, 5, 7):
        p = hashes - k * width
        if k in blobs:
            _check(k <= special and hashlib.new(name, blobs[k]).digest()[:width] == cd[p:p+width],
                   f'CD {slot:#x} special slot {k}')
        elif k <= special:
            _check(not any(cd[p:p+width]), 'missing embedded special slot')
    view = memoryview(data)
    for i in range(pages):
        chunk = view[i*page:min(limit, (i+1)*page)]
        p = hashes + width * i
        _check(hashlib.new(name, chunk).digest()[:width] == cd[p:p+width],
               f'CD {slot:#x} page {i} mismatch')
    return dict(slot=slot, identifier=cd[ident:stop].decode(), hash_type=typ, algorithm=name,
                hash_size=width, page_size=page, pages=pages, code_limit=limit,
                directory_sha256=hashlib.sha256(cd).hexdigest())


def verify_pages(data: bytes) -> dict:
    """Verify all indexed code pages, including the final partial page."""
    commands = list(_commands(data))
    signatures = [c for cmd, c in commands if cmd == 0x1d]
    _check(len(signatures) == 1 and len(signatures[0]) == 16, 'LC_CODE_SIGNATURE')
    limit, size = _read('<II', signatures[0], 8)
    _check(limit % 16 == 0 and limit + size == len(data), 'signature extent')
    _segments(data, commands, limit)
    blobs = _blobs(data[limit:])
    cds = [_directory(data, limit, blobs, k) for k in sorted(blobs) if k == 0 or 0x1000 <= k < 0x1005]
    _check(len({cd['identifier'] for cd in cds}) == 1, 'inconsistent identifiers')
    return dict(arch='arm64e', thin=True, sha256=hashlib.sha256(data).hexdigest(),
                signature_offset=limit, signature_size=size, code_directories=cds)


_REQUIRED = {'/System/Library/Frameworks/UIKit.framework/UIKit',
             '/System/Library/Frameworks/Foundation.framework/Foundation'}
_PREFS = '/System/Library/PrivateFrameworks/Preferences.framework/Preferences'
_ALLOWED = _REQUIRED | {_PREFS} | {'/usr/lib/libobjc.A.dylib', '/usr/lib/libSystem.B.dylib',
                        '@loader_path/.jbroot/usr/lib/libsubstrate.dylib',
                        '@loader_path/.jbroot/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate',
                        '@loader_path/.jbroot/usr/lib/libellekit.dylib',
                        '@loader_path/.jbroot/usr/lib/libhooker.dylib',
                        '@loader_path/.jbroot/usr/lib/libroothide.dylib'} | {
    f'/System/Library/Frameworks/{f}.framework/{f}'
    for f in ('CoreFoundation', 'UniformTypeIdentifiers', 'CoreGraphics', 'Security')}
_CLASSES = ('CLXIExportCopy', 'CLXIBackupController')
_FIXED = {2: 24, 11: 80, 0x1b: 24, 0x1d: 16, 0x80000022: 48, 0x26: 16,
          0x29: 16, 0x2a: 16, 0x2c: 24, 0x80000033: 16, 0x80000034: 16}


def _policy(commands, require_preferences=True, extra_allowed=()):
    allowed = set(_ALLOWED) | set(extra_allowed)
    deps, seen = set(), set()
    for cmd, c in commands:
        if cmd == 0x19:
            continue
        _check(cmd == 12 or cmd not in seen, 'duplicate load command')
        seen.add(cmd)
        if cmd == 0x32:
            platform, minimum, sdk, n = _read('<4I', c, 8)
            _check(len(c) == 24 + 8*n and (platform, minimum, sdk) == (2, 0xf0000, 0xf0500),
                   'expected iOS minos 15.0 and SDK 15.5')
        elif cmd in (12, 13):
            end = c.find(b'\0', 24)
            _check(_read('<I', c, 8)[0] == 24 and end > 24 and not any(c[end:]), 'dylib name')
            path = c[24:end].decode('ascii')
            if cmd == 12:
                _check(path in allowed and path not in deps, 'unexpected dependency: ' + path)
                deps.add(path)
        else:
            # No weak, lazy, re-export, upward, rpath, dyld environment or unknown commands.
            _check(_FIXED.get(cmd) == len(c), f'unexpected command/size {cmd:#x}')
            if cmd == 0x2c:
                _check(not any(c[16:]), 'encrypted image')
    required=_REQUIRED | ({_PREFS} if require_preferences else set())
    _check(0x32 in seen and required <= deps, 'missing build version or framework')
    return sorted(deps)


def _classes(data, sections):
    key = (b'__TEXT', b'__objc_classname')
    _check(key in sections and sum(k[1] == key[1] for k in sections) == 1, 'class section')
    ty, pos, n = sections[key]
    raw = data[pos:pos+n]
    _check(ty == 2 and raw.endswith(b'\0'), 'class string layout')
    entries = raw.split(b'\0')
    _check(all(entries.count(name.encode()) == 1 for name in _CLASSES), 'controller names')
    return list(_CLASSES)


def verify_addon(data: bytes) -> dict:
    result = verify_pages(data)
    commands = list(_commands(data))
    _check(_read('<I', data, 12)[0]==6, 'settings dylib required')
    _check(any(cd['hash_type'] in (2,4) for cd in result['code_directories']), 'strong CD required')
    deps = _policy(commands)
    for item in (b'clxiExport:',b'clxiImport:',b'clxiApplyConfirmed:',b'_CFPreferencesSetMultiple',
                 b'_OBJC_CLASS_$_PSListController',b'com.wkk.copylogx.preferences.plist',
                 b'initForOpeningContentTypes:asCopy:',b'initForExportingURLs:asCopy:'):
        _check(item in data,'missing binding: '+str(item))
    for item in (b'CLXIEntryController',b'_class_addMethod',b'_method_exchangeImplementations',b'_MSHookMessageEx',
                 b'_CCCrypt',b'setUserInteractionEnabled:',b'integrity-state',b'clxbackup',b'CLXIService'):
        _check(item not in data,'unexpected binding: '+str(item))
    sections=_segments(data,commands,result['signature_offset'])
    result.update(platform='iOS',minos='15.0',sdk='15.5',dependencies=deps,classes=_classes(data,sections))
    return result


def verify_diag(data: bytes, target: str) -> dict:
    if target not in {'CLXDiagPrefs.dylib','CLXDiagSpringBoard.dylib','CLXDiagUIKit.dylib','CLXDiagPaste.dylib'}:
        raise ValueError('unknown diagnostic target')
    result=verify_pages(data); commands=list(_commands(data))
    _check(_read('<I',data,12)[0]==6,'diagnostic dylib required')
    _check(any(cd['hash_type'] in (2,4) for cd in result['code_directories']),'strong CD required')
    # Apple handoff for the Preferences probe records this direct system dependency.
    # Keep it scoped to this one dylib; other targets remain on the default allowlist.
    cxx_allowed={'/usr/lib/libc++.1.dylib'} if target=='CLXDiagPrefs.dylib' else set()
    deps=_policy(commands,target=='CLXDiagPrefs.dylib',cxx_allowed)
    _verify_diag_runtime_markers(data)
    if target=='CLXDiagPrefs.dylib':
        for item in (b'marker_magic=',b'marker_version=',b'marker_state=',b'marker_errno=',b'marker_read10='):
            _check(item in data,'missing preferences marker binding '+str(item))

    if target!='CLXDiagPaste.dylib': _check(b'_MSHookMessageEx' in data,'missing narrow runtime hook')
    if target=='CLXDiagPrefs.dylib': _check(b'setUserInteractionEnabled:' in data,'missing root table state probe')
    else: _check(b'setUserInteractionEnabled:' not in data,'unexpected broad table hook')

    for item in (b'CFPreferencesSetMultiple',b'CFPreferencesSetAppValue',b'_method_exchangeImplementations',b'_CCCrypt',b'sqlite3_'):
        _check(item not in data,'diagnostic writes or broad hook '+str(item))
    _segments(data,commands,result['signature_offset'])
    result.update(platform='iOS',minos='15.0',sdk='15.5',dependencies=deps,classes=[])
    return result

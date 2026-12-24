#!/usr/bin/env python3
"""Exact RootHide substrate dependency policy positives and negatives."""
from pathlib import Path
import struct
import macho

SUBSTRATE='@loader_path/.jbroot/usr/lib/libsubstrate.dylib'
LIBCXX='/usr/lib/libc++.1.dylib'
REQUIRED=[
 '/System/Library/PrivateFrameworks/Preferences.framework/Preferences',
 '/System/Library/Frameworks/UIKit.framework/UIKit',
 '/System/Library/Frameworks/Foundation.framework/Foundation',
]

def dylib(path):
    name=path.encode('ascii')+b'\0'
    size=(24+len(name)+7)&~7
    return 12,struct.pack('<IIIIII',12,size,24,0,0,0)+name+bytes(size-24-len(name))

platform=(0x32,struct.pack('<II4I',0x32,24,2,0xf0000,0xf0500,0))
base=[platform]+[dylib(p) for p in REQUIRED]

runtime_required=macho._REQUIRED & {'/System/Library/Frameworks/Foundation.framework/Foundation'}
runtime_ok=macho._policy(base+[dylib(SUBSTRATE)], runtime_required)
assert SUBSTRATE in runtime_ok
for bad in (LIBCXX,
            '@loader_path/.jbroot/usr/lib/libsubstrate.dylib/extra',
            '@loader_path/.jbroot/usr/lib/libsubstrate_debug.dylib'):
    try:
        macho._policy(base+[dylib(SUBSTRATE),dylib(bad)])
    except ValueError:
        pass
    else:
        raise SystemExit('unexpected dependency accepted: '+bad)
for required in (b'_MSHookMessageEx', b'_CFPreferencesSetMultiple'):
    assert required in macho._REQUIRED_BINDINGS
for forbidden in (b'_class_addMethod',b'_method_exchangeImplementations',b'_CCCrypt',
                 b'integrity-state',b'CLXIEntryController',b'CLXIService'):
    assert forbidden in macho._FORBIDDEN_BINDINGS
assert b'_MSHookMessageEx' not in macho._FORBIDDEN_BINDINGS
assert b'_method_exchangeImplementations' not in macho._REQUIRED_BINDINGS
compat=Path('source/CLXRuntimeCompat.x').read_text()
for marker in ('/var/lib/dpkg/status','X-CopylogX-Local: CopylogX-local-backup','Version: 1.2-6+local.2','Maintainer: wkk','Author: wkk'):
    assert marker in compat
assert 'writeToFile:' not in compat
print('Exact Logos runtime binding required; other swizzle/crypto markers remain forbidden.')

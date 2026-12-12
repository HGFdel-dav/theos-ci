#!/usr/bin/env python3
"""Exact seven-file inverse for unchanged legacy gates; never a UIKit proof."""
import hashlib, json, os, pathlib, shutil
BASE = 'ded0a3d79e86c20b9390b13524e73c97169496bc'
NAMES = frozenset(('DYYY.xm', 'DYYYConstants.h', 'DYYYFullscreenCoordinator.h',
                   'DYYYFullscreenCoordinator.m', 'DYYYFullscreenGeometry.h',
                   'DYYYFullscreenGeometry.m', 'control'))
REGISTRY = pathlib.Path(__file__).with_name('rotation_projection.json')
def sha(data):
    return hashlib.sha256(data).hexdigest()
def require(ok, message):
    if not ok:
        raise AssertionError('rotation projection refused: ' + message)
def registry():
    m = json.loads(REGISTRY.read_bytes())
    require(m['baseline'] == BASE and m['version'] == '41.1.20', 'wrong lineage/version')
    require(set(m['files']) == NAMES, 'seven registered files required')
    return m

def inverse(data, row, name):
    require(len(data) == row['candidate_bytes'] and sha(data) == row['candidate_sha256'], name + ' candidate bytes')
    last = 0
    for h in row['hunks']:
        old, new = h['old'].encode('utf-8'), h['new'].encode('utf-8')
        start = h['candidate_offset']
        require(start >= last and len(new) > 0 and len(old) > 0, name + ' hunk order/context')
        require(sha(old) == h['old_sha256'] and sha(new) == h['new_sha256'], name + ' hunk digest')
        require(data[start:start + len(new)] == new and data.count(new) == 1, name + ' exact unique hunk')
        last = start + len(new)
    projected = data
    for h in reversed(row['hunks']):
        new, old = h['new'].encode('utf-8'), h['old'].encode('utf-8')
        start = h['candidate_offset']
        projected = projected[:start] + old + projected[start + len(new):]
    require(len(projected) == row['before_bytes'] and sha(projected) == row['before_sha256'], name + ' full baseline bytes')
    # Verify the reverse mapping at its exact baseline offsets as well.
    last = 0
    for h in row['hunks']:
        old = h['old'].encode('utf-8'); start = h['before_offset']
        require(start >= last and projected[start:start + len(old)] == old and projected.count(old) == 1, name + ' baseline hunk')
        last = start + len(old)
    forward = projected
    for h in reversed(row['hunks']):
        old, new = h['old'].encode('utf-8'), h['new'].encode('utf-8'); start = h['before_offset']
        forward = forward[:start] + new + forward[start + len(old):]
    require(forward == data, name + ' forward roundtrip')
    return projected

def project_products(source, destination):
    source, destination = pathlib.Path(source), pathlib.Path(destination)
    require(not destination.exists(), 'destination must be new')
    m = registry(); projected = {}
    for name, row in m['files'].items():
        p = source / name
        require(p.is_file() and not p.is_symlink(), name + ' unsafe product')
        require(p.stat().st_mode & 511 == row['mode'], name + ' mode')
        projected[name] = inverse(p.read_bytes(), row, name)
    require(len(list(source.iterdir())) == 83, '83 product entries required')
    for p in source.iterdir():
        require(p.is_file() and not p.is_symlink(), 'unsafe product entry')
    shutil.copytree(source, destination)
    for name, data in projected.items():
        (destination / name).write_bytes(data)
        os.chmod(destination / name, m['files'][name]['mode'])
    return {'status': 'EXACT_ROTATION_INVERSE_PASS', 'baseline': BASE,
            'registry_sha256': sha(REGISTRY.read_bytes()), 'files': sorted(projected),
            'not_verified': 'UIKit/ARC/PAC/device/display behavior'}

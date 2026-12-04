#!/usr/bin/env python3
"""Archive a pinned Git project tree, then verify every file; never build/install.
Adapts the exact-blob/mode reconstruction used for the 0.6.13 local delivery.
"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import stat
import subprocess
import tempfile
import zipfile
from st_package import VERSION, require

GENERATED = {'.git', '.theos', 'packages', 'ci-out', '__pycache__'}
FORBIDDEN_SUFFIXES = ('.deb', '.ipa', '.pyc', '.p12', '.key', '.pem')
PREFIX = 'SwapTune-' + VERSION + '/'


def git(cwd, *args, data=None):
    p = subprocess.run(['git', '-C', str(cwd), *args], input=data,
                       capture_output=True, timeout=90)
    require(p.returncode == 0, 'Git failed: ' + ' '.join(args[:2]))
    return p.stdout


def safe_name(name):
    parts = name.split('/')
    require(name and not name.startswith('/') and '\\' not in name
            and all(x not in ('', '.', '..') for x in parts)
            and not any(ord(c) < 32 for c in name), 'unsafe source path')
    require(not set(parts) & GENERATED and not name.lower().endswith(FORBIDDEN_SUFFIXES)
            and not any(x.lower() in {'.env', '.git-credentials', 'credentials.json'}
                        or x.lower().startswith('.env.') for x in parts),
            'generated/credential path in tracked source')


def snapshot(project):
    project = Path(project).resolve()
    root = Path(os.fsdecode(git(project, 'rev-parse', '--show-toplevel')).strip()).resolve()
    commit = git(root, 'rev-parse', '--verify', 'HEAD^{commit}').decode().strip()
    relative = project.relative_to(root).as_posix()
    spec = commit + ('^{tree}' if relative == '.' else ':' + relative)
    tree = git(root, 'rev-parse', '--verify', spec).decode().strip()
    require(git(root, 'cat-file', '-t', tree).strip() == b'tree', 'project is not a Git tree')
    entries = {}
    for row in git(root, 'ls-tree', '-r', '-z', '--full-tree', tree).split(b'\0'):
        if not row:
            continue
        meta, name = row.split(b'\t', 1)
        mode, kind, oid = meta.decode().split()
        name = name.decode('utf-8'); safe_name(name)
        require(kind == 'blob' and mode in ('100644', '100755'),
                'source symlink/submodule/special mode refused')
        require(name not in entries, 'duplicate Git source path')
        entries[name] = dict(mode=mode, oid=oid)
    require(entries and {'Makefile', 'control', 'Sources/STPaths.h'} <= entries.keys(),
            'empty/incomplete source tree')
    batch = git(root, 'cat-file', '--batch', data=''.join(e['oid']+'\n' for e in entries.values()).encode())
    stream = io.BytesIO(batch)
    for entry in entries.values():
        oid, kind, length = stream.readline().decode().split()
        require(oid == entry['oid'] and kind == 'blob', 'wrong Git batch object')
        entry['data'] = stream.read(int(length))
        require(len(entry['data']) == int(length) and stream.read(1) == b'\n', 'truncated Git blob')
    require(stream.read() == b'', 'extra Git batch output')
    require(('Version: '+VERSION) in entries['control']['data'].decode().splitlines(),
            'committed source version mismatch')
    result = dict(project=project, root=root, commit=commit, tree=tree, entries=entries)
    check_checkout(result)
    return result


def check_checkout(snap):
    project = snap['project']
    require(git(project, 'rev-parse', 'HEAD').decode().strip() == snap['commit'],
            'HEAD changed during source archive')
    git(project, 'diff', '--no-ext-diff', '--exit-code', snap['commit'], '--', '.')
    git(project, 'diff', '--no-ext-diff', '--cached', '--exit-code', snap['commit'], '--', '.')
    for raw in git(project, 'ls-files', '--others', '--exclude-standard', '-z').split(b'\0'):
        if raw:
            require(raw.decode('utf-8').split('/')[0] in GENERATED, 'untracked project source refused')
    for name, entry in snap['entries'].items():
        path = project / name
        for parent in path.parents:
            if parent == project:
                break
            require(not parent.is_symlink(), 'symlink source parent refused')
        mode = path.lstat().st_mode
        require(stat.S_ISREG(mode) and stat.S_IMODE(mode) == int(entry['mode'][-3:], 8)
                and path.read_bytes() == entry['data'], 'checkout differs from pinned source: '+name)


def verify_archive(archive, snap, strict_modes=True):
    entries = snap['entries']
    require(entries, 'empty expected source list')
    allowed_dirs = {PREFIX}
    for name in entries:
        allowed_dirs.update(PREFIX + p.as_posix() + '/' for p in PurePosixPath(name).parents
                            if p.as_posix() != '.')
    seen, files = set(), set()
    with zipfile.ZipFile(archive) as z:
        for item in z.infolist():
            name = item.filename
            require(name not in seen and item.orig_filename == name, 'duplicate/invalid ZIP entry')
            seen.add(name)
            if item.is_dir():
                require(name in allowed_dirs, 'unexpected ZIP directory')
                continue
            require(name.startswith(PREFIX), 'wrong source archive prefix')
            rel = name[len(PREFIX):]; safe_name(rel)
            require(rel in entries, 'extra source archive file')
            entry = entries[rel]; mode = item.external_attr >> 16
            want = stat.S_IFREG | int(entry['mode'][-3:], 8)
            # Native git ZIP can omit Unix metadata for 0644. Only that specific
            # omission is tolerated before reconstruction, never in the final ZIP.
            require(mode == want or (not strict_modes and mode == 0 and entry['mode'] == '100644'),
                    'source archive mode mismatch')
            require(item.file_size == len(entry['data']) and z.read(item) == entry['data'],
                    'source archive content mismatch')
            files.add(rel)
        require(files and files == set(entries), 'empty/missing source archive files')
        require(z.testzip() is None, 'source archive CRC failure')
    return len(files)


def create_archive(project, output):
    snap = snapshot(project)
    output = Path(output).absolute()
    require(not output.exists() and not output.is_symlink(), 'refusing existing archive output')
    require(output.parent.is_dir(), 'archive output parent missing')
    with tempfile.TemporaryDirectory(prefix='.st-source-', dir=output.parent) as temp:
        raw, ready = Path(temp)/'raw.zip', Path(temp)/'ready.zip'
        # The repository root is essential: a subtree plus a subtree cwd caused
        # the previous zero-file archive. Use the already-pinned tree object.
        git(snap['root'], 'archive', '--format=zip', '--prefix='+PREFIX,
            '--output='+str(raw), snap['tree'])
        verify_archive(raw, snap, strict_modes=False)
        with zipfile.ZipFile(raw) as src, zipfile.ZipFile(ready, 'w', compression=zipfile.ZIP_DEFLATED,
                                                       compresslevel=9) as dst:
            for name, entry in sorted(snap['entries'].items()):
                item = zipfile.ZipInfo(PREFIX+name, src.getinfo(PREFIX+name).date_time)
                item.create_system = 3
                item.external_attr = (stat.S_IFREG | int(entry['mode'][-3:], 8)) << 16
                item.compress_type = zipfile.ZIP_DEFLATED
                dst.writestr(item, entry['data'])
        count = verify_archive(ready, snap)
        check_checkout(snap)
        digest = hashlib.sha256(ready.read_bytes()).hexdigest()
        require(not output.exists() and not output.is_symlink(), 'archive output appeared during check')
        os.replace(ready, output)
    return dict(status='SOURCE_ARCHIVE_EXACT_COMMIT_VERIFIED',version=VERSION,
                commit=snap['commit'],tree=snap['tree'],files=count,archive_sha256=digest,
                entries=[dict(path=name,git_blob=e['oid'],mode=e['mode'],bytes=len(e['data']),
                              sha256=hashlib.sha256(e['data']).hexdigest())
                         for name,e in sorted(snap['entries'].items())])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(create_archive(args.project,args.output),indent=2))

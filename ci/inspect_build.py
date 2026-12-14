#!/usr/bin/env python3
"""Bind Apple-stage images to the DEB. Never run the iOS images."""
import hashlib, json, os, re, shutil, subprocess, sys
from pathlib import Path
from verify_package import BINARY_PATHS, require


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def tool(*args):
    return subprocess.check_output([str(a) for a in args], text=True)


def uuid(p):
    rows = tool('xcrun', 'dwarfdump', '--uuid', p).splitlines()
    require(len(rows) == 1 and '(arm64e)' in rows[0], 'expected exactly one arm64e UUID: ' + str(p))
    return rows[0].split()[1]


def live_symbols(link_map):
    # Ignore unused symbols listed in the dead-stripped tail.
    body = link_map.split('# Dead Stripped Symbols:', 1)[0]
    return {match.group(1) for match in re.finditer(
        r'(?m)^\s*0x[0-9a-fA-F]+\s+0x[0-9a-fA-F]+\s+\[\s*\d+\]\s+(_\w+)\s*$', body)}


def inspect(deb):
    require(sys.platform == 'darwin' and os.environ.get('GITHUB_ACTIONS') == 'true', 'Apple CI only')
    out = Path('ci-out')
    report = json.loads((out/'package/VERIFICATION.json').read_text())
    require(sha(deb) == report['package']['sha256'], 'DEB changed after verification')
    symbols = live_symbols((out/'tweak.map').read_text())
    wanted = {'_local_systemkeyboardunifier_' + suffix for suffix in (
        'installKeyboardHooks', 'installAppearance', 'installViewAppearance', 'installTraitAppearance',
        'releaseEnd', 'releaseTake', 'step', 'sendAction')}
    require(wanted <= symbols, 'missing live runtime symbols: ' + str(sorted(wanted - symbols)))
    stage = Path('plugin/.theos/_')
    products = []
    for i, name in enumerate(BINARY_PATHS):
        image = stage/name
        entry = report['binaries'][i]
        require(entry['file'] == name and sha(image) == entry['sha256'], 'stage and DEB differ: ' + name)
        require(tool('lipo', '-archs', image).strip() == 'arm64e', 'unexpected architecture')
        text = tool('otool', '-l', image)
        (out/(image.name+'.metadata.txt')).write_text(text)
        extracted = tool(Path(os.environ['KEYBOARD_TOOLS'])/'bin/ldid', '-e', image)
        require(not extracted.strip(), 'unexpected entitlements')
        imports = tool('nm', '-u', image)
        (out/(image.name+'.imports.txt')).write_text(imports)
        if i == 0:
            require('_MSHookMessageEx' in imports and ('__init_offsets' in text or '__mod_init_func' in text),
                    'no host initializer or substrate import')
            for key in [b'UIKeyboardLayoutStar', b'touchUp:executionContext:', b'createKeyEventForStringAction:forKey:inputFlags:', b'com.apple.mobilenotes']:
                require(key in image.read_bytes(), 'missing runtime marker: ' + key.decode())
        else:
            require(b'LocalSystemKeyboardUnifierRootListController' in image.read_bytes(), 'panel controller absent')
        ident = uuid(image)
        # Theos can name the pre-strip bundle *.unsigned.dSYM. Select it by
        # the actual UUID, including the PreferenceBundle's separate obj tree.
        obj = Path('plugin/.theos/obj') if i == 0 else Path('plugin/LocalSystemKeyboardUnifierPrefs/.theos/obj')
        candidates = [p for p in obj.rglob('*.dSYM') if p.name.startswith(image.name + '.') and uuid(p) == ident]
        require(len(candidates) == 1, 'missing/ambiguous UUID-matching dSYM: ' + image.name)
        (out/'symbols').mkdir(parents=True,exist_ok=True)
        shutil.copytree(candidates[0], out/'symbols'/(image.name + '.dSYM'))
        products.append(dict(file=name, uuid=ident, sha256=sha(image)))
    result = dict(commit=os.environ['GITHUB_SHA'], sha256=sha(deb), images=products,
                  live_symbols=sorted(wanted), map_sha256=sha(out/'tweak.map'), runtime_compiled=True,
                  user_default_enabled=False, device_tested=False, host='com.apple.mobilenotes')
    (out/'BUILD.json').write_text(json.dumps(result, indent=2)+'\n')
    print('PASS DEB, signed stage, dSYMs, live linker symbols and runtime references; no device claim')


if __name__ == '__main__':
    inspect(Path(sys.argv[1]))

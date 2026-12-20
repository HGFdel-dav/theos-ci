#!/usr/bin/env python3
"""Syntax-only coverage of the REAL enabled helper; never execute iOS code."""
import argparse
import hashlib
import json
import os
import pathlib
import platform
import plistlib
import re
import subprocess
import sys

if sys.flags.optimize:
    raise SystemExit('optimized Python is not supported')
ANCHOR = b'\n@protocol DYYYLiveMediaAccess\n'
RUNTIME = b'#import <objc/runtime.h>\n'
GATE = b'#if defined(DYYY_LIVE_PREVIEW_DIAGNOSTICS) && DYYY_LIVE_PREVIEW_DIAGNOSTICS\n'
FUNCTIONS = ('Kind', 'Value', 'Fields', 'Save', 'Begin', 'End', 'Mark')
SYMBOLS = ('object_getClass', 'class_getSuperclass', 'class_getName')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def units(data):
    if data.count(ANCHOR) != 1:
        raise ValueError('helper boundary missing or ambiguous')
    prefix = data.split(ANCHOR)[0] + b'\n'
    if prefix.count(GATE) != 1 or prefix.count(RUNTIME) != 1:
        raise ValueError('one real enabled helper and one runtime import required')
    if not prefix.startswith(RUNTIME):
        raise ValueError('runtime header must precede all project imports and helper')
    names = re.findall(rb'^static [^\n{;]*\bDYYYLP40(\w+)\([^\n;]*\)\s*\{', prefix, re.M)
    if names != [n.encode() for n in FUNCTIONS]:
        raise ValueError('complete real helper functions missing/duplicated/reordered')
    for name in SYMBOLS:
        if len(re.findall(rb'\b' + name.encode() + rb'\s*\(', prefix)) != 1:
            raise ValueError('real runtime calls missing or duplicated: ' + name)
    tail = (b'#else\n#define DYYYLP40Begin(update) do {} while (0)\n'
            b'#define DYYYLP40End() do {} while (0)\n'
            b'#define DYYYLP40Mark(...) do {} while (0)\n#endif\n\n')
    if prefix.count(tail) != 1 or b'live-preview-40-diagnostic-1' not in prefix:
        raise ValueError('real diagnostic branch truncated or not the expected helper')
    without = prefix.replace(RUNTIME, b'', 1)
    pivot = b'#import <math.h>\n'
    if without.count(pivot) != 1:
        raise ValueError('old late-import boundary missing or ambiguous')
    late = without.replace(pivot, RUNTIME + pivot, 1)
    # All bytes from the product prefix are used; no fake UIKit, declarations,
    # helper rewrites, no-op macro replacements or injected runtime declarations.
    return {'fixed': prefix, 'late-import': late, 'missing-import': without}


def context():
    if platform.system() != 'Darwin':
        raise RuntimeError('Darwin Apple compiler and pinned iOS15.5 SDK required')
    theos = os.environ.get('THEOS')
    if not theos:
        raise RuntimeError('THEOS is required; no SDK fallback')
    sdk = (pathlib.Path(theos) / 'sdks/iPhoneOS15.5.sdk').resolve(strict=True)
    if sdk.name != 'iPhoneOS15.5.sdk':
        raise RuntimeError('wrong SDK path')
    settings = sdk / 'SDKSettings.plist'
    if settings.is_file():
        info = plistlib.loads(settings.read_bytes())
    else:
        info = json.loads((sdk / 'SDKSettings.json').read_bytes())
    if str(info.get('Version')) != '15.5' or info.get('CanonicalName') != 'iphoneos15.5':
        raise RuntimeError('SDK metadata is not iPhoneOS15.5')
    for relative in ('usr/include/objc/runtime.h', 'System/Library/Frameworks/UIKit.framework/Headers/UIKit.h'):
        if not (sdk / relative).is_file():
            raise RuntimeError('SDK required header missing: ' + relative)
    clang = pathlib.Path(subprocess.check_output(
        ['/usr/bin/xcrun', '--sdk', 'iphoneos', '--find', 'clang'], text=True, timeout=30).strip()).resolve(strict=True)
    version = subprocess.check_output([str(clang), '--version'], text=True, timeout=30)
    if not version.startswith('Apple clang version '):
        raise RuntimeError('not Apple clang')
    return {'sdk': str(sdk), 'compiler': str(clang), 'compiler_version': version,
            'sdk_settings': info, 'theos': str(pathlib.Path(theos).resolve())}


def command(ctx, source, unit, cache, arch):
    return [ctx['compiler'], '-fsyntax-only', '-x', 'objective-c',
            '-target', arch + '-apple-ios14.0', '-isysroot', ctx['sdk'],
            '-fobjc-arc', '-fblocks', '-fmodules', '-fmodules-cache-path=' + str(cache),
            '-fno-color-diagnostics', '-ferror-limit=0',
            '-Werror=implicit-function-declaration', '-Wno-unused-function',
            '-DDYYY_LIVE_PREVIEW_DIAGNOSTICS=1', '-DDYYY_STRIP_LOGS=1',
            '-DDYYY_DISABLE_DIAGNOSTICS=1', '-fvisibility=hidden',
            '-include', str(source / 'DYYYRelease.h'), '-I', str(source),
            '-I', str(pathlib.Path(ctx['theos']) / 'include'),
            '-I', str(pathlib.Path(ctx['theos']) / 'vendor/include'), str(unit)]


def classify(name, rc, log):
    # The saved real compiler fixture has ANSI colors; the new probe disables them.
    text = re.sub(r'\x1b\[[0-?]*[ -/]*[@-~]', '', log)
    if name not in ('fixed', 'late-import', 'missing-import'):
        return False
    if re.search(r'PLEASE (?:submit|attach)|Stack dump:|LLVM ERROR:|'
                 r'Segmentation fault|Bus error|Abort trap|std::bad_alloc|'
                 r'out of memory|internal compiler error|frontend command failed|'
                 r'unable to execute command|(?:Assertion|ASSERT).*failed|'
                 r'killed by signal|crash recovery', text, re.I):
        return False
    errors = [line for line in text.splitlines() if re.search(r'\berror:', line)]
    if name == 'fixed':
        return rc == 0 and not errors
    # Clang's normal diagnostic failure is 1, not an arbitrary positive exit.
    if rc != 1 or not errors:
        return False
    symbol = '(' + '|'.join(re.escape(s) for s in SYMBOLS) + ')'
    undeclared = (r"call to undeclared function '" + symbol + r"'"
                  r'(?:; ISO C99 and later do not support implicit function declarations)?'
                  r'(?: \[(?:-Werror,)?-Wimplicit-function-declaration\])?')
    invisible = (r"declaration of '" + symbol + r"' must be imported from module "
                 r"'ObjectiveC\.runtime' before it is required")
    conflict = r"conflicting types for '" + symbol + r"'"
    primary = set()
    for line in errors:
        # Location and message are parsed separately: a symbol in a header path
        # cannot authorize an unrelated SDK error or a similarly named function.
        diagnostic = re.fullmatch(r'.+?:\d+(?::\d+)?: (error|fatal error): (.+)', line)
        if diagnostic is None or diagnostic.group(1) != 'error':
            return False
        body = diagnostic.group(2)
        root = re.fullmatch(undeclared, body) or re.fullmatch(invisible, body)
        if root:
            primary.add(root.group(1))
            continue
        derived = re.fullmatch(conflict, body)
        if derived is None or derived.group(1) not in primary:
            return False
    return primary == set(SYMBOLS)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source', required=True, help='explicit product debs/DYYY directory')
    ap.add_argument('--output', required=True)
    args = ap.parse_args(argv)
    out = pathlib.Path(args.output).resolve()
    out.mkdir(parents=True, exist_ok=False)
    source = pathlib.Path(args.source).resolve()
    target = source / 'DYYYFullscreenCoordinator.m'
    report = {'status': 'FAILED', 'apple_compiler_executed': False,
              'syntax_only': True, 'helper_runtime_executed': False,
              'ios_plugin_built': False, 'rows': []}
    before = None
    rc = 1
    try:
        before = target.read_bytes()
        variants = units(before)
        report.update(source=str(target), source_sha256=sha(before),
                      prefix_sha256=sha(variants['fixed']),
                      continuous_product_prefix=True,
                      real_helper_functions=list(FUNCTIONS))
        paths = {}
        for name, data in variants.items():
            path = out / (name + '.m')
            path.write_bytes(data)
            paths[name] = path
        ctx = context()
        report['context'] = ctx
        env = dict(os.environ)
        for key in ('CPATH', 'C_INCLUDE_PATH', 'CPLUS_INCLUDE_PATH', 'OBJC_INCLUDE_PATH',
                    'SDKROOT', 'CCC_OVERRIDE_OPTIONS'):
            env.pop(key, None)
        for arch in ('arm64', 'arm64e'):
            for name, unit in paths.items():
                logpath = out / (arch + '-' + name + '.log')
                cache = out / ('modules-' + arch + '-' + name)
                cmd = command(ctx, source, unit, cache, arch)
                with logpath.open('wb') as log:
                    try:
                        result = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT,
                                                timeout=180, env=env)
                        report['apple_compiler_executed'] = True
                    except subprocess.TimeoutExpired:
                        report['apple_compiler_executed'] = True
                        raise
                text = logpath.read_text(errors='replace')
                row = {'arch': arch, 'variant': name, 'exit': result.returncode,
                       'command': cmd, 'unit_sha256': sha(unit.read_bytes()),
                       'log_sha256': sha(logpath.read_bytes()),
                       'expected_result_observed': classify(name, result.returncode, text)}
                report['rows'].append(row)
        if len(report['rows']) != 6 or not all(r['expected_result_observed'] for r in report['rows']):
            raise ValueError('real helper compile or declaration negative did not meet expectations')
        report['status'] = 'APPLE_REAL_HELPER_SYNTAX_AND_DECLARATION_NEGATIVES_PASS'
        rc = 0
    except RuntimeError as exc:
        report['status'] = 'BLOCKED_NATIVE_ENVIRONMENT_NOTRUN'
        report['reason'] = str(exc)
        rc = 3
    except Exception as exc:
        report['reason'] = type(exc).__name__ + ': ' + str(exc)
    finally:
        try:
            report['source_before_after_exact'] = before is not None and target.read_bytes() == before
        except OSError:
            report['source_before_after_exact'] = False
        if not report['source_before_after_exact']:
            report['status'] = 'FAILED_SOURCE_CHANGED_OR_MISSING'
            rc = 1
        (out / 'RESULT.json').write_text(json.dumps(report, indent=2, sort_keys=True) + '\n')
    print(report['status'])
    return rc


if __name__ == '__main__':
    raise SystemExit(main())

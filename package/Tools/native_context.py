#!/usr/bin/env python3
"""Preserve source-file nullability context in the two Foundation test harnesses.
Headers remain included headers; .m bodies remain in the primary .m file.
No compiler invocation, warning suppression, production rewrite or fake decoder.
"""
from pathlib import Path
import hashlib
import re

_CONTEXT = re.compile(r'^\s*(?:NS_ASSUME_NONNULL_(BEGIN|END)\b|#pragma\s+clang\s+assume_nonnull\s+(begin|end)\b)', re.M)


def _scope(text):
    depth = 0
    for match in _CONTEXT.finditer(text):
        token = (match[1] or match[2]).lower()
        depth += 1 if token == 'begin' else -1
        if depth not in (0, 1):
            raise AssertionError('unbalanced/nested nullability context')
    return depth


def pieces(root, specs):
    out = []
    for name, start, end in specs:
        if Path(name).name != name or Path(name).suffix not in ('.h', '.m'):
            raise AssertionError(('unexpected source name', name))
        text = (Path(root) / 'Sources' / name).read_text()
        if text.count(start) != 1 or (end is not None and text.count(end) != 1):
            raise AssertionError(('extraction boundary changed', name, start, end))
        lo = text.index(start)
        hi = text.index(end, lo + len(start)) if end is not None else len(text)
        body = text[lo:hi]
        active = _scope(text[:lo])
        if _CONTEXT.search(body) or _scope(text[:hi]) != active:
            raise AssertionError(('extraction crosses nullability context', name))
        if re.search(r'^\s*#\s*(?:include|import)\b', body, re.M):
            raise AssertionError(('fragment contains unreviewed includes', name))
        out.append({'source': name, 'start': start, 'end': end, 'body': body,
                    'source_line': text[:lo].count('\n') + 1,
                    'assume_nonnull': bool(active),
                    'sha256': hashlib.sha256(body.encode()).hexdigest()})
    return out


def extract(root, specs):
    rows = pieces(root, specs)
    text = '\n'.join('// Verbatim extracted from Sources/' + r['source'] + '\n' + r['body'] for r in rows)
    return text, [{k: v for k, v in r.items() if k != 'body'} for r in rows]


def render(root, fixture, marker, specs, mutation=None):
    """Pure assembly. Optional mutation replaces exactly one original test anchor."""
    fixture = Path(fixture)
    original = fixture.read_text()
    if original.count(marker) != 1 or _scope(original[:original.index(marker)]) != 0:
        raise AssertionError('fixture marker missing/duplicated or inside assumed nonnull')
    rows = pieces(root, specs)
    if mutation is not None:
        old, new = mutation
        if not old or old == new or sum(r['body'].count(old) for r in rows) != 1:
            raise AssertionError('mutation must match one production fragment')
        for r in rows:
            if old in r['body']:
                r['body'] = r['body'].replace(old, new, 1)
    files = {}; insertion = []
    for index, r in enumerate(rows):
        body = r['body']
        content = '#line ' + str(r['source_line']) + ' "Sources/' + r['source'] + '"\n' + body
        if not content.endswith('\n'):content += '\n'
        if r['assume_nonnull']:
            content = 'NS_ASSUME_NONNULL_BEGIN\n' + content + 'NS_ASSUME_NONNULL_END\n'
        if r['source'].endswith('.h'):
            name = 'SourceContext-' + str(index) + '.inc'
            files[name] = content
            insertion.append('#include "' + name + '"\n')
        else:
            insertion.append(content)
    following_line = original[:original.index(marker)].count('\n') + 2
    replacement = ''.join(insertion) + '#line ' + str(following_line) + ' "Tools/' + fixture.name + '"'
    main_name = fixture.stem + '-assembled.m'
    files[main_name] = original.replace(marker, replacement, 1)
    # No unreviewed blanket scope or missing include: the renderer is checked by
    # Python regressions, and the real compiler still decides the native result.
    if marker in files[main_name]:raise AssertionError('unexpanded fixture marker')
    return main_name, files


def materialize(root, fixture, marker, specs, folder, mutation=None):
    main, files = render(root, fixture, marker, specs, mutation)
    folder = Path(folder);folder.mkdir()
    for name, text in files.items():(folder / name).write_text(text)
    return folder / main

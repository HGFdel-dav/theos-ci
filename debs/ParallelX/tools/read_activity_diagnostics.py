#!/usr/bin/env python3
"""Offline only: consume complete lines of an already-exported probe text file.
Never replay a request or infer page/window/account identity. Never echo raw lines.
Exit 0: complete rows; 2: no usable data/input error; 3: some lines rejected.
"""
import json
import re
import sys
from pathlib import Path

BUILD = 'clone0.156'
LIMIT = 2 * 1024 * 1024
GROUPS = ('unknown', 'qidian', 'hello_bike', 'qq', 'other')
BEGIN = b'VISIBLE_ACTIVITY'
TIME = rb'((?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]\.[0-9]{3}) '
LINE = re.compile(TIME + BEGIN + b' build=' + re.escape(BUILD.encode('ascii')) +
                  rb' group=([0-4]) native=0 supplement=([01]) reason=([0-8])'
                  rb' input=([0-3]) ident=([0-2]) proc=([0-4]) reverse=([013456]) end=1\r?\n')
OLD = re.compile(TIME + BEGIN + rb' native=0 supplement=[01] reason=[0-8]'
                 rb'(?: input=[0-3] ident=[0-2] proc=[0-4] reverse=[013456])?\r?\n')
SETUP = re.compile(TIME + BEGIN + rb' install=[01] original=[01]\r?\n')


def consistent(group, supplement, reason, entry, ident, proc, reverse):
    # Unknown is also possible if classification of a valid string failed.
    if group and ident != 1:
        return False
    if supplement and reason != 0:
        return False
    if reason == 1:
        if entry in (2, 3):
            return (ident, proc, reverse) == (0, 0, 0)
        if entry != 1 or not proc:
            return False  # non-main entry cannot produce this summary
        if ident == 2:
            return reverse == 0  # PID was read before the identifier was validated
        if ident != 1:
            return False
        if proc != 1:
            return reverse == 0
        return reverse in (3, 4, 5, 6)
    if reason == 8:
        # The outer exception can interrupt observation. Do not infer a branch.
        return entry == 1 and ((ident == 0 and reverse == 0) or
                               (ident == proc == 1 and reverse in (1, 3)))
    # A second lock check can deny the supplement even when reason is zero.
    return (entry, ident, proc, reverse) == (1, 1, 1, 1)


def parse(data):
    if len(data) > LIMIT:
        raise ValueError('input too large')
    out = dict(build=BUILD, rows=[], legacy=0, setup=0, rejected=0)
    # LF is required, even on the final line. No grouping by nearest timestamp.
    parts = data.split(b'\n')
    for index, part in enumerate(parts):
        if BEGIN not in part:
            continue
        line = part + (b'\n' if index + 1 < len(parts) else b'')
        if OLD.fullmatch(line):
            out['legacy'] += 1
            continue
        if SETUP.fullmatch(line):
            out['setup'] += 1
            continue
        m = LINE.fullmatch(line)
        if not m or not consistent(*map(int, m.groups()[1:])):
            out['rejected'] += 1
            continue
        group, ok, reason, entry, ident, proc, reverse = map(int, m.groups()[1:])
        out['rows'].append(dict(time=m[1].decode('ascii'), group=group, checked=GROUPS[group],
                                native=0, supplement=ok, reason=reason, input=entry,
                                ident=ident, proc=proc, reverse=reverse))
    return out


def main(args):
    if len(args) != 1:
        print('Usage: read_activity_diagnostics.py EXPORTED_PROBE_TEXT', file=sys.stderr)
        return 2
    try:
        path = Path(args[0])
        if not path.is_file():
            raise ValueError('regular file required')
        with path.open('rb') as source:
            report = parse(source.read(LIMIT + 1))
    except (OSError, ValueError):
        print('Cannot read bounded local export.', file=sys.stderr)
        return 2
    print(json.dumps(report, separators=(',', ':')))
    if not report['rows']:
        return 2
    return 3 if report['rejected'] else 0


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))

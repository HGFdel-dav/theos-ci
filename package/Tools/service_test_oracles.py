#!/usr/bin/env python3
"""Exact native result checks shared by the service driver and offline tests.
Parses real stdout/returncode only; does not simulate production or run Apple code.
"""
import hashlib
import json
import re
import signal


def markers(result):
    out, err = result.stdout, result.stderr
    return {
        'begin': re.findall(r'^SERVICE_RUNTIME_CASE_BEGIN (.+)$', out, re.M),
        'passed': re.findall(r'^SERVICE_RUNTIME_CASE_PASS (.+)$', out, re.M),
        'events': re.findall(r'^SERVICE_RUNTIME_CASE_(BEGIN|PASS) (.+)$', out, re.M),
        'protocol': [line for line in out.splitlines() if line.startswith('SERVICE_RUNTIME')],
        'failures': re.findall(r'^SERVICE_RUNTIME_FAIL (.+)$', err, re.M),
        'totals': re.findall(r'^SERVICE_RUNTIME_PASS (.+)$', out, re.M),
        'unexpected': [line for text, pattern in (
            (out, r'SERVICE_RUNTIME_CASE_(?:BEGIN|PASS) [a-z][a-z0-9-]*|SERVICE_RUNTIME_PASS [0-9]+ scenarios [0-9]+ assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO'),
            (err, r'SERVICE_RUNTIME_FAIL [a-z][a-z0-9-]*'))
            for line in text.splitlines() if line.startswith('SERVICE_RUNTIME') and not re.fullmatch(pattern, line)],
    }


def _summary(m):
    return {key: {'count': len(value), 'sample': [str(x)[:160] for x in value[:8]]}
            for key, value in m.items()}


def require_good(result, cases):
    m = markers(result)
    expected = [(kind, case) for case in cases for kind in ('BEGIN', 'PASS')]
    total = re.fullmatch(r'(\d+) scenarios (\d+) assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO', m['totals'][0]) if len(m['totals']) == 1 else None
    protocol = ['SERVICE_RUNTIME_CASE_%s %s' % event for event in expected]
    if total:
        protocol.append('SERVICE_RUNTIME_PASS ' + m['totals'][0])
    if (result.returncode != 0 or not cases or m['unexpected'] or m['failures'] or m['events'] != expected or
        m['protocol'] != protocol or not total or int(total[1]) != len(cases) or int(total[2]) <= 0):
        raise AssertionError(('service-good-result', result.returncode, _summary(m)))
    return int(total[2])


def require_mutant(result, case, label):
    m = markers(result)
    if (result.returncode != -signal.SIGABRT or m['begin'] != [case] or m['passed'] or
        m['totals'] or m['unexpected'] or m['failures'] != [label]):
        raise AssertionError(('service-mutant-result', case, label, result.returncode, _summary(m)))


def report_result(name, role, case, result):
    """Bounded diagnostics, always before validation; no swallowed exception."""
    def brief(value, limit):
        return {'bytes': len(value.encode()), 'sha256': hashlib.sha256(value.encode()).hexdigest(),
                'tail': value[-limit:], 'truncated': len(value) > limit}
    m = markers(result)
    record = {'name': name, 'role': role, 'case': case, 'returncode': result.returncode,
              'signal': -result.returncode if result.returncode < 0 else None,
              'begin': [x[:160] for x in m['begin'][:64]], 'passed': [x[:160] for x in m['passed'][:64]],
              'failures': [x[:160] for x in m['failures'][:16]],
              'stdout': brief(result.stdout, 4096), 'stderr': brief(result.stderr, 8192)}
    print('SERVICE_RUNTIME_RESULT ' + json.dumps(record, ensure_ascii=True), flush=True)

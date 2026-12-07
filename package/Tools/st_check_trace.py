#!/usr/bin/env python3
"""Bounded, fixture-only host receipts; no device, network or retry support."""
from contextlib import contextmanager
import json
import locale
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time

STAGES = frozenset({
    'keyboard.check', 'keyboard.case', 'keyboard.compile', 'keyboard.run',
    'service.check', 'service.case', 'service.syntax', 'service.run',
})
STREAM_BYTES = 1024
STREAM_CHARS = 1024
CALL_BYTES = 4096
CALL_LINES = 16
MAX_RECORD_BYTES = 8192
PREFIX = 'HOST_CHECK '
# Only fixed fixture words survive. Unknown text, paths, addresses and secrets
# are NOT passed through a best-effort denylist. Original assertion input stays
# untouched; these limits/redactions apply only to the diagnostic copy.
WORDS = frozenset(('KEYBOARD_CORE_PASS KEYBOARD_CORE_FAIL assertions host-only '
    'identity-required application-required shared-capacity ordered-enable invalid-path '
    'SwapTune service registered existing opt-in may now apply Registration is not a '
    'feature receipt cannot inspect exit stopped here stop confirmed for restoration '
    'unresolved Journal retained removal refused recorded changes handled Settings '
    'historical scheduler rollback upgrade records NOT restored '
    'error warning fatal compilation terminated AssertionError SyntaxError Traceback').split())
CALL_WORDS = frozenset(('launchctl swaptune print bootout enable bootstrap system '
    'service resume restore --confirm-service-change').split())


def _tail(file, limit):
    file.seek(0, os.SEEK_END)
    size = file.tell()
    file.seek(max(0, size - limit))
    return file.read(limit), size > limit


def _stream(data, truncated=False):
    truncated = truncated or len(data) > STREAM_BYTES
    text = data[-STREAM_BYTES:].decode('utf-8', errors='replace')
    def word(match):
        value = match.group()
        return value if value.strip('.,:;()') in WORDS else '<redacted>'
    text = re.sub(r'[^\s]+', word, text)
    text = re.sub(r'[^\x20-\x7e\n\t]', '?', text)
    return {'tail': text[-STREAM_CHARS:],
            'truncated': truncated or len(text) > STREAM_CHARS}


def _calls(path):
    if path is None:
        return {'state': 'not_applicable', 'truncated': False, 'tail': []}
    try:
        with Path(path).open('rb') as file:
            data, truncated = _tail(file, CALL_BYTES)
    except FileNotFoundError:
        return {'state': 'missing', 'truncated': False, 'tail': []}
    except OSError:
        return {'state': 'unavailable', 'truncated': False, 'tail': []}
    # A byte-tail may begin inside a line; do not interpret its fragment.
    lines = data.splitlines()
    if truncated and lines:
        lines = lines[1:]
    truncated = truncated or len(lines) > CALL_LINES
    result = []
    for line in lines[-CALL_LINES:]:
        try:
            value = json.loads(line.decode('utf-8'))
            if not isinstance(value, list) or not 1 <= len(value) <= 6:
                raise ValueError('shape')
            if not all(isinstance(x, str) for x in value):
                raise ValueError('shape')
            result.append([x if x in CALL_WORDS else '<redacted>' for x in value])
        except (ValueError, RecursionError):
            result.append(['<malformed>'])
    return {'state': 'read', 'truncated': truncated, 'tail': result}


class CheckTerminated(SystemExit):
    def __init__(self):
        super().__init__(128 + signal.SIGTERM)


def _status(error):
    if isinstance(error, subprocess.TimeoutExpired):
        return 'timeout'
    if isinstance(error, (KeyboardInterrupt, CheckTerminated)):
        return 'canceled'
    return 'failed' if error is not None else 'ok'


class CheckTrace:
    """One keyboard/service invocation, one first-failure snapshot on stderr."""
    def __init__(self, suite, calls=None):
        if suite not in ('keyboard', 'service'):
            raise ValueError('unknown host check')
        self.suite = suite
        self.calls = calls
        self.index = None
        self.last = None
        self.retained = False
        self.handlers = {}
        self.started = time.monotonic()

    def _emit(self, stage, event, **fields):
        if stage not in STAGES or event not in ('start', 'end', 'evidence'):
            raise ValueError('unknown host stage/event')
        row = dict(stage=stage, event=event, case=self.index,
                   elapsed_ms=int((time.monotonic() - self.started) * 1000), **fields)
        line = PREFIX + json.dumps(row, ensure_ascii=True, separators=(',', ':'))
        if len(line.encode()) > MAX_RECORD_BYTES:
            line = PREFIX + json.dumps(dict(stage=stage, event=event,
                case=self.index, evidence='unavailable_record_limit'))
        try:
            print(line, file=sys.stderr, flush=True)
        except (OSError, ValueError):
            # A closed receipt sink must not replace the original test failure.
            pass

    def _retain(self, stage, error):
        if self.retained:
            return
        self.retained = True
        self._emit(stage, 'evidence', status=_status(error),
                   calls=_calls(self.calls), child=self.last)

    def _cancel(self, signum, frame):
        # One cancellation only: finish collecting owned children before cleanup.
        for number in self.handlers:
            signal.signal(number, signal.SIG_IGN)
        if signum == signal.SIGINT:
            raise KeyboardInterrupt
        raise CheckTerminated()

    def __enter__(self):
        for number in (signal.SIGINT, signal.SIGTERM):
            self.handlers[number] = signal.signal(number, self._cancel)
        self._emit(self.suite + '.check', 'start')
        return self

    def __exit__(self, kind, error, tb):
        try:
            if error is not None:
                self._retain(self.suite + '.check', error)
            self._emit(self.suite + '.check', 'end', status=_status(error))
        finally:
            for number, handler in self.handlers.items():
                signal.signal(number, handler)
        return False

    @contextmanager
    def case(self, index):
        if not isinstance(index, int) or not 0 <= index < 64:
            raise ValueError('invalid fixture case')
        self.index = index
        self.last = None
        stage = self.suite + '.case'
        self._emit(stage, 'start')
        try:
            yield
        except BaseException as error:
            self._retain(stage, error)
            self._emit(stage, 'end', status=_status(error))
            raise
        else:
            self._emit(stage, 'end', status='ok')
        finally:
            self.index = None

    def run(self, stage, command, *, timeout, check=False, env=None):
        if stage not in (self.suite + '.compile', self.suite + '.run',
                         self.suite + '.syntax') or stage not in STAGES:
            raise ValueError('invalid subprocess stage')
        self.last = None
        self._emit(stage, 'start', timeout_s=timeout)
        proc = None
        # Regular temporary files avoid pipe backpressure and inherited-pipe
        # hangs on cancellation. Full text is used ONLY for the old assertions;
        # only bounded, allowlisted tails are retained in the JSON receipt.
        try:
            with tempfile.TemporaryFile() as stdout, tempfile.TemporaryFile() as stderr:
                def remember():
                    out, out_cut = _tail(stdout, STREAM_BYTES)
                    err, err_cut = _tail(stderr, STREAM_BYTES)
                    self.last = dict(returncode=proc.returncode if proc else None,
                        stdout=_stream(out, out_cut), stderr=_stream(err, err_cut))
                def read(file):
                    file.seek(0)
                    return file.read()
                proc = subprocess.Popen(command, stdout=stdout, stderr=stderr,
                                        env=env, start_new_session=True)
                try:
                    proc.wait(timeout=timeout)
                except BaseException as error:
                    # This group was created by this Popen, never a shared or
                    # parent group; include its compiler/stub descendants.
                    try:
                        os.killpg(proc.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    proc.wait()
                    remember()
                    if isinstance(error, subprocess.TimeoutExpired):
                        error.output, error.stderr = read(stdout), read(stderr)
                    raise
                remember()
                # Match subprocess text=True: strict locale decoding and
                # universal newlines, not replacement decoding for assertions.
                def text(file):
                    return read(file).decode(locale.getencoding()).replace('\r\n', '\n').replace('\r', '\n')
                result = subprocess.CompletedProcess(command, proc.returncode,
                                                     text(stdout), text(stderr))
                if check:
                    result.check_returncode()
        except BaseException as error:
            self._retain(stage, error)
            self._emit(stage, 'end', status=_status(error),
                       returncode=proc.returncode if proc else None)
            raise
        self._emit(stage, 'end', status='exited', returncode=result.returncode)
        return result

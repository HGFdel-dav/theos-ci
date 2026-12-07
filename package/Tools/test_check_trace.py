#!/usr/bin/env python3
"""Offline trace-only regressions. Real short children, no Apple/device/network."""
from contextlib import redirect_stderr
import ast
import io
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest

from st_check_trace import (CALL_LINES, MAX_RECORD_BYTES, PREFIX, STAGES,
                            STREAM_CHARS, CheckTrace)
TOOLS = Path(__file__).resolve().parent


def records(text):
    return [json.loads(line[len(PREFIX):]) for line in text.splitlines()
            if line.startswith(PREFIX)]


def child(code):
    return [sys.executable, '-B', '-c', code]


class Sink(io.StringIO):
    def __init__(self, scene=None):
        super().__init__()
        self.flushes = 0
        self.scene = scene
        self.evidence_existed = []

    def flush(self):
        self.flushes += 1
        if self.scene:
            rows = records(self.getvalue())
            if rows and rows[-1]['event'] == 'evidence':
                self.evidence_existed.append(self.scene.exists())


class TraceTests(unittest.TestCase):
    def evidence(self, sink):
        rows = records(sink.getvalue())
        evidence = [r for r in rows if r['event'] == 'evidence']
        self.assertEqual(len(evidence), 1)
        self.assertTrue(all(r['stage'] in STAGES for r in rows))
        self.assertTrue(all(len(line.encode()) <= MAX_RECORD_BYTES
                            for line in sink.getvalue().splitlines()))
        self.assertGreaterEqual(sink.flushes, len(rows))
        return evidence[0]

    def test_normal_flushed_stages_and_exact_assertion_input(self):
        sink = Sink()
        with redirect_stderr(sink), CheckTrace('keyboard') as trace:
            with trace.case(0):
                compiled = trace.run('keyboard.compile', child('pass'), check=True, timeout=90)
                result = trace.run('keyboard.run', child(
                    "import os;os.write(1,b'KEYBOARD_CORE_PASS 68 assertions; host-only\\r\\n');"
                    "os.write(2,b'original stderr /private/fixture\\n')"), timeout=20)
        self.assertEqual(compiled.returncode, 0)
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout, 'KEYBOARD_CORE_PASS 68 assertions; host-only\n')
        self.assertEqual(result.stderr, 'original stderr /private/fixture\n')
        rows = records(sink.getvalue())
        self.assertEqual([(r['stage'], r['event']) for r in rows], [
            ('keyboard.check', 'start'), ('keyboard.case', 'start'),
            ('keyboard.compile', 'start'), ('keyboard.compile', 'end'),
            ('keyboard.run', 'start'), ('keyboard.run', 'end'),
            ('keyboard.case', 'end'), ('keyboard.check', 'end')])
        self.assertEqual([r['timeout_s'] for r in rows if 'timeout_s' in r], [90, 20])
        self.assertEqual(sink.flushes, len(rows))
        self.assertEqual(rows[-1]['status'], 'ok')

    def test_expected_nonzero_and_child_signal_codes_unchanged(self):
        sink = Sink()
        with redirect_stderr(sink), CheckTrace('keyboard') as trace:
            for i, code in enumerate((1, 17, -signal.SIGTERM)):
                with trace.case(i):
                    program = ('import os,signal;os.kill(os.getpid(),signal.SIGTERM)'
                               if code < 0 else 'raise SystemExit(%d)' % code)
                    result = trace.run('keyboard.run', child(program), timeout=20)
                    self.assertEqual(result.returncode, code)
        self.assertFalse(any(r['event'] == 'evidence' for r in records(sink.getvalue())))

    def test_nonzero_first_failure_retained_before_cleanup_no_retry(self):
        sink = Sink()
        with self.assertRaises(subprocess.CalledProcessError) as error:
            with tempfile.TemporaryDirectory() as tmp:
                scene = Path(tmp)
                sink.scene = scene
                calls = scene / 'calls.jsonl'
                with redirect_stderr(sink), CheckTrace('service', calls) as trace:
                    with trace.case(0):
                        trace.run('service.run', child(
                            "from pathlib import Path;import sys;"
                            "Path(sys.argv[1]).write_text('[\"launchctl\",\"print\",\"system\"]\\n');"
                            "print('SwapTune: cannot inspect SECRET /private/fixture',flush=True);"
                            "print('error TOKEN',file=sys.stderr,flush=True);raise SystemExit(7)"
                        ) + [str(calls)], timeout=15, check=True)
                    self.fail('first failure continued to another case')
        self.assertFalse(scene.exists())
        self.assertEqual(error.exception.returncode, 7)
        self.assertIn('SECRET', error.exception.stdout)  # never change original input
        evidence = self.evidence(sink)
        self.assertEqual(evidence['status'], 'failed')
        self.assertEqual(evidence['calls']['tail'], [['launchctl', 'print', 'system']])
        self.assertEqual(evidence['child']['returncode'], 7)
        self.assertEqual(sink.evidence_existed, [True])
        self.assertNotIn('SECRET', sink.getvalue())
        self.assertNotIn('/private/fixture', sink.getvalue())
        self.assertNotIn('TOKEN', sink.getvalue())
        self.assertEqual(sum(r['stage'] == 'service.run' and r['event'] == 'start'
                             for r in records(sink.getvalue())), 1)

    def test_assertion_failure_keeps_raw_result_but_redacts_receipt(self):
        sink = Sink()
        with self.assertRaises(AssertionError):
            with redirect_stderr(sink), CheckTrace('keyboard') as trace:
                with trace.case(0):
                    result = trace.run('keyboard.run', child("print('KEYBOARD_CORE_FAIL identity-required')"), timeout=20)
                    self.assertEqual(result.stdout, 'KEYBOARD_CORE_FAIL identity-required\n')
                    raise AssertionError('original failed oracle')
        evidence = self.evidence(sink)
        self.assertEqual(evidence['child']['stdout']['tail'], 'KEYBOARD_CORE_FAIL identity-required\n')
        self.assertEqual(evidence['child']['returncode'], 0)

    def test_real_15_second_timeout_keeps_partial_scene_then_cleans(self):
        sink = Sink()
        started = time.monotonic()
        with self.assertRaises(subprocess.TimeoutExpired) as error:
            with tempfile.TemporaryDirectory() as tmp:
                scene = Path(tmp)
                sink.scene = scene
                calls = scene / 'calls.jsonl'
                with redirect_stderr(sink), CheckTrace('service', calls) as trace:
                    with trace.case(0):
                        trace.run('service.run', child(
                            "from pathlib import Path;import sys,time;"
                            "Path(sys.argv[1]).write_text('[\"swaptune\",\"service\",\"restore\"]\\n');"
                            "print('SwapTune: service stopped',flush=True);"
                            "print('error fixture-token',file=sys.stderr,flush=True);time.sleep(60)"
                        ) + [str(calls)], timeout=15)
        self.assertEqual(error.exception.timeout, 15)
        self.assertGreaterEqual(time.monotonic() - started, 14)
        self.assertIn(b'SwapTune: service stopped', error.exception.output)
        self.assertIn(b'error fixture-token', error.exception.stderr)
        self.assertFalse(scene.exists())
        evidence = self.evidence(sink)
        self.assertEqual(evidence['status'], 'timeout')
        self.assertEqual(evidence['calls']['tail'], [['swaptune', 'service', 'restore']])
        self.assertEqual(evidence['child']['returncode'], -signal.SIGKILL)
        self.assertEqual(sink.evidence_existed, [True])
        self.assertEqual(records(sink.getvalue())[-1]['status'], 'timeout')

    def test_corrupt_utf8_and_oversized_fixture_tails_are_bounded(self):
        sink = Sink()
        with self.assertRaises(UnicodeDecodeError):
            with tempfile.TemporaryDirectory() as tmp:
                scene = Path(tmp)
                sink.scene = scene
                calls = scene / 'calls.jsonl'
                with redirect_stderr(sink), CheckTrace('service', calls) as trace:
                    with trace.case(0):
                        trace.run('service.run', child(
                            "import os,sys;from pathlib import Path;"
                            "Path(sys.argv[1]).write_bytes("
                            "b'[\"launchctl\",\"print\",\"/private/TOKEN\"]\\n'*150+"
                            "b'\\xff broken\\n');"
                            "os.write(1,b'TOKEN /private/fixture '*700+b'\\xff');"
                            "os.write(2,b'error SECRET '*1000)"
                        ) + [str(calls)], timeout=15)
        evidence = self.evidence(sink)
        self.assertFalse(scene.exists())
        self.assertEqual(sink.evidence_existed, [True])
        self.assertTrue(evidence['calls']['truncated'])
        self.assertLessEqual(len(evidence['calls']['tail']), CALL_LINES)
        self.assertEqual(evidence['calls']['tail'][-1], ['<malformed>'])
        for name in ('stdout', 'stderr'):
            self.assertTrue(evidence['child'][name]['truncated'])
            self.assertLessEqual(len(evidence['child'][name]['tail']), STREAM_CHARS)
        for secret in ('TOKEN', 'SECRET', '/private/', '\ufffd'):
            self.assertNotIn(secret, sink.getvalue())

    def test_cancellation_keeps_scene_cleans_and_only_kills_owned_group(self):
        # Each cancellation targets a fresh helper process, not this test runner.
        # Its child creates a grandchild in the same private group; a separate
        # innocent process must survive both KeyboardInterrupt and SIGTERM.
        program = r'''
import io,json,os,signal,sys,tempfile
from pathlib import Path
from contextlib import redirect_stderr
from st_check_trace import CheckTrace,PREFIX,CheckTerminated
root=Path(sys.argv[1]);number=int(sys.argv[2]);sink=io.StringIO();seen=[]
class Output:
 def write(self,text):
  sink.write(text)
  if text.startswith(PREFIX) and json.loads(text[len(PREFIX):])['event']=='evidence':
   seen.append((scene/'calls.jsonl').exists())
 def flush(self): pass
try:
 with tempfile.TemporaryDirectory(dir=root) as tmp:
  scene=Path(tmp)
  with redirect_stderr(Output()),CheckTrace('service',scene/'calls.jsonl') as trace:
   with trace.case(0):
    code="""
import json,os,signal,subprocess,sys,time
from pathlib import Path
scene=Path(sys.argv[1]);root=scene.parent
kid=subprocess.Popen([sys.executable,'-B','-c',
 'import sys,time;from pathlib import Path;time.sleep(2);Path(sys.argv[1]).write_text("escaped")',str(root/'escaped')])
(scene/'calls.jsonl').write_text('["launchctl","bootout","secret-target"]\\n')
print('SwapTune: service stopped',flush=True)
print('error SECRET',file=sys.stderr,flush=True)
os.kill(int(sys.argv[3]),int(sys.argv[2]));time.sleep(60)
"""
    trace.run('service.run',[sys.executable,'-B','-c',code,str(scene),str(number),str(os.getpid())],timeout=15)
except (KeyboardInterrupt,CheckTerminated) as error:
 print(json.dumps({'kind':type(error).__name__,'code':getattr(error,'code',130),
  'scene_gone':not scene.exists(),'retained_before_cleanup':seen,
  'trace':sink.getvalue(),'handler_restored':signal.getsignal(signal.SIGTERM)==signal.SIG_DFL}),flush=True)
 raise SystemExit(getattr(error,'code',130))
raise SystemExit(99)
'''
        for number, expected, kind in ((signal.SIGINT, 130, 'KeyboardInterrupt'),
                                       (signal.SIGTERM, 143, 'CheckTerminated')):
            with self.subTest(signal=number), tempfile.TemporaryDirectory() as tmp:
                env = dict(os.environ, PYTHONPATH=str(TOOLS), PYTHONDONTWRITEBYTECODE='1')
                innocent = subprocess.Popen(child('import time;time.sleep(60)'),
                                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                try:
                    result = subprocess.run(child(program) + [tmp, str(number)],
                                            env=env, capture_output=True, text=True, timeout=15)
                    self.assertEqual(result.returncode, expected, result.stderr)
                    payload = json.loads(result.stdout)
                    self.assertEqual(payload['kind'], kind)
                    self.assertEqual(payload['code'], expected)
                    self.assertTrue(payload['scene_gone'])
                    self.assertTrue(payload['handler_restored'])
                    self.assertEqual(payload['retained_before_cleanup'], [True])
                    rows = records(payload['trace'])
                    evidence = [r for r in rows if r['event'] == 'evidence']
                    self.assertEqual(len(evidence), 1)
                    self.assertEqual(evidence[0]['status'], 'canceled')
                    self.assertEqual(evidence[0]['child']['returncode'], -signal.SIGKILL)
                    self.assertEqual(evidence[0]['calls']['tail'][0][:2], ['launchctl', 'bootout'])
                    self.assertNotIn('SECRET', payload['trace'])
                    self.assertEqual(rows[-1]['status'], 'canceled')
                    self.assertIsNone(innocent.poll())
                    # A real short wait-child, not a background polling loop.
                    subprocess.run(child('import time;time.sleep(2.1)'), check=True, timeout=5)
                    self.assertFalse((Path(tmp) / 'escaped').exists())
                    self.assertIsNone(innocent.poll())
                finally:
                    innocent.kill()
                    innocent.wait()

    def test_hard_outer_kill_still_has_last_flushed_stage_not_success(self):
        program = '''
from st_check_trace import CheckTrace
import os,signal,sys
with CheckTrace('keyboard') as trace:
 with trace.case(0):
  trace.run('keyboard.run',[sys.executable,'-B','-c',
   'import os,signal,sys;os.kill(int(sys.argv[1]),signal.SIGKILL)',str(os.getpid())],timeout=20)
'''
        result = subprocess.run(child(program), capture_output=True, text=True,
            env=dict(os.environ, PYTHONPATH=str(TOOLS), PYTHONDONTWRITEBYTECODE='1'), timeout=15)
        self.assertEqual(result.returncode, -signal.SIGKILL)
        rows = records(result.stderr)
        self.assertEqual([(r['stage'], r['event']) for r in rows], [
            ('keyboard.check', 'start'), ('keyboard.case', 'start'), ('keyboard.run', 'start')])
        self.assertFalse(any(r.get('status') == 'ok' for r in rows))

    def test_original_timeout_flags_bad_variants_and_oracles_contract(self):
        keyboard = ast.parse((TOOLS / 'test_keyboard_core.py').read_text())
        service = ast.parse((TOOLS / 'test_service_scripts.py').read_text())
        local = ast.parse((TOOLS / 'test_local.py').read_text())
        def timeouts(tree):
            return sorted(ast.literal_eval(k.value)
                for node in ast.walk(tree) if isinstance(node, ast.Call)
                for k in node.keywords if k.arg == 'timeout')
        self.assertEqual(timeouts(keyboard), [20, 90])
        self.assertEqual(timeouts(service), [5, 15])
        self.assertEqual(timeouts(local), [120])
        runs = [node for node in ast.walk(keyboard) if isinstance(node, ast.Call)
                and isinstance(node.func, ast.Attribute) and node.func.attr == 'run']
        compile_call = next(node for node in runs if ast.literal_eval(node.args[0]) == 'keyboard.compile')
        self.assertEqual(ast.unparse(compile_call.args[1]),
            "[CC, '-std=c11', '-Wall', '-Wextra', '-Werror', opt, '-I' + str(headers), str(S / 'Tools/test_keyboard_core.c'), '-o', str(out)]")
        self.assertTrue(next(ast.literal_eval(k.value) for k in compile_call.keywords if k.arg == 'check'))
        variants = next(ast.literal_eval(node.value) for node in keyboard.body
                        if isinstance(node, ast.Assign) and isinstance(node.targets[0], ast.Name)
                        and node.targets[0].id == 'variants')
        self.assertEqual(variants, [
            ('identity', 'STBandCore.h', '!v.keyboardIdentity||v.mainApp', 'v.mainApp', 'identity-required'),
            ('application', 'STBandCore.h', 'if(!v.application)STB_DECIDE', 'if(false)STB_DECIDE', 'application-required'),
            ('capacity', 'STBandCore.h', 'if(!v.capacity)STB_DECIDE', 'if(false)STB_DECIDE', 'shared-capacity'),
            ('recheck', 'STBandCore.h', 'r.error=q->check(q->context,enable);if(r.error)return r;', 'r.error=0;if(r.error)return r;', 'ordered-enable'),
            ('path', 'STKeyboardPathCore.h', 'if(!STBPUUIDValid(tail,(size_t)(a-tail)))return STKPUUID;', 'if(false)return STKPUUID;', 'invalid-path'),
        ])
        assertions = sorted(ast.unparse(node.test) for node in ast.walk(service)
                            if isinstance(node, ast.Assert))
        self.assertEqual(assertions, sorted([
            'text.count(anchor) == 1', '(r.returncode == 0) == ok', 'calls == []',
            "'bootstrap' not in actions and 'enable' not in actions",
            "service == []", "service == ['restore']",
            "service == ['resume'] and actions.count('bootstrap') == 1",
            "calls[-1] == ['launchctl', 'print', 'system/' + LABEL]",
            "service == [] and 'bootstrap' not in actions",
            "'bootstrap' not in actions and 'enable' not in actions",
            "'bootstrap' not in actions", "'removal refused' in r.stderr",
        ]))
        keyboard_tests = {ast.unparse(node.test) for node in ast.walk(keyboard)
                          if isinstance(node, ast.If)}
        self.assertTrue({
            "r.returncode != 0 or not r.stdout.startswith('KEYBOARD_CORE_PASS ')",
            "original.count(old) != 1",
            "r.returncode != 1 or r.stderr.strip() != 'KEYBOARD_CORE_FAIL ' + label",
        }.issubset(keyboard_tests))

    def test_missing_child_and_closed_sink_do_not_mask_first_failure(self):
        class BrokenSink:
            def write(self, value):
                raise OSError('closed')
            def flush(self):
                raise OSError('closed')
        with tempfile.TemporaryDirectory() as tmp:
            missing = str(Path(tmp) / 'not-executable')
            with self.assertRaises(FileNotFoundError):
                with redirect_stderr(BrokenSink()), CheckTrace('keyboard') as trace:
                    with trace.case(0):
                        trace.run('keyboard.run', [missing], timeout=20)


if __name__ == '__main__':
    unittest.main(verbosity=2)

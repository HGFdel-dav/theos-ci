"""Host-only guards for the status wire format and privacy boundaries."""
import importlib.util, json, re, shutil, subprocess, sys, tempfile, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
CODE = (ROOT/'Common/PXVisibleActivity.m').read_text()
READER = ROOT/'tools/read_activity_diagnostics.py'
SPEC = importlib.util.spec_from_file_location('px_activity_reader', READER)
reader = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(reader)
FMT, = re.findall(r'@"(VISIBLE_ACTIVITY build=[^"]+)"', CODE)


def line(group=1, ok=0, reason=1, codes='1130'):
    return ('06:59:59.998 '+FMT % (group,ok,reason,*map(int,codes))+'\n').encode()


class ActivityDiagnostics(unittest.TestCase):
    def test_identity_checks_wire(self):
        fields = 'input ident proc reverse'.split()
        for codes in ['2000','3000','1210','1220','1230','1240','1120','1130','1140',
                      '1113','1114','1115','1116']:
            for group in (range(5) if codes[1]=='1' else (0,)):
                row, = reader.parse(line(group, codes=codes))['rows']
                self.assertEqual((row['group'],row['reason']),(group,1))
                self.assertEqual(''.join(str(row[k]) for k in fields),codes)
        self.assertEqual(reader.GROUPS,('unknown','qidian','hello_bike','qq','other'))

    def test_initial_success_is_not_page_success(self):
        for n in [0,2,3,4,5,6,7,8]:
            row, = reader.parse(line(2,0,n,'1111'))['rows']
            self.assertEqual((row['supplement'],row['reason']),(0,n))
        row, = reader.parse(line(0,0,8,'1000'))['rows']
        self.assertEqual(row['checked'],'unknown')
        self.assertEqual(reader.parse(line(3,1,0,'1111'))['rows'][0]['supplement'],1)

    def test_rejects_partial_and_inconsistent_without_echo(self):
        x=line()
        samples=[x[:-1],x[:-6]+b'\n',b'comment '+x, x[:-1]+b' hidden-value\n',
                 x.replace(b'group=1', b'group=1 group=2'),x.replace(b'group=1',b'group=5'),
                 x.replace(b'clone0.156',b'clone0.150'), x.replace(b'06:',b'26:'),
                 x.replace(b'proc=3',b'proc=0'),x.replace(b'input=1 ',b''),x+x[:-1],
                 line(2,0,1,'2000'),line(0,0,1,'0000'),line(3,0,1,'1111'),
                 line(0,0,1,'1125'),line(3,1,7,'1111'),line(1,0,3,'1130')]
        for data in samples:
            report=reader.parse(data)
            self.assertEqual(report['rejected'],1)
            self.assertEqual(len(report['rows']),int(data==x+x[:-1]))
            self.assertNotIn('hidden-value',json.dumps(report))
        with self.assertRaises(ValueError): reader.parse(b'X'*(reader.LIMIT+1))

    def test_file_boundaries_and_no_timestamp_guessing(self):
        old=b'23:59:58.777 VISIBLE_ACTIVITY native=0 supplement=0 reason=1\n'
        ready=b'00:01:01.123 VISIBLE_ACTIVITY install=1 original=1\n'
        data=old+ready+line(1)+b'other private-text\n'+line(2).replace(b'\n',b'\r\n')+line(3)
        with tempfile.TemporaryDirectory() as d:
            f=Path(d)/'fixture.txt'
            for payload,rc in [(data,0),(old,2),(data+line()[:-2],3)]:
                f.write_bytes(payload)
                p=subprocess.run([sys.executable,'-BS',str(READER),str(f)],capture_output=True)
                self.assertEqual(p.returncode,rc,p.stderr)
                self.assertNotIn(b'private-text',p.stdout+p.stderr)
                result=json.loads(p.stdout)
                self.assertEqual(result['legacy'],1)
                if rc!=2:
                    self.assertEqual(result['setup'],1)
                    self.assertEqual([r['group'] for r in result['rows']],[1,2,3])

    def test_status_after_decision(self):
        fn=CODE.split('static bool PXVAHasVisibleApplication(id application) {',1)[1].split('BOOL PXVisibleActivityInstall',1)[0]
        self.assertLess(fn.index('PXVisibleActivityDecision('),fn.index('PXVADRecord('))
        self.assertEqual(fn.split('PXVADRecord(')[1].strip(),'checked, initial, reason, accepted);\n    return accepted;\n}')
        self.assertIn('group, (int)accepted, reason, initial.input, initial.identifier, initial.process, initial.reverse',CODE)
        self.assertIn('build='+reader.BUILD+' ',FMT)
        self.assertNotIn('%@',FMT)
        self.assertIn('+'+reader.BUILD+'\n',(ROOT/'control.in').read_text())
        mem=(ROOT/'Common/PXWindowMemory.m').read_text()
        self.assertIn('return PXWindowMemoryHasVisibleApplicationObserved(application, reason, NULL, NULL);',mem)
        self.assertEqual(mem.count('*checkedIdentifier = bundle;'),1)

    def test_host_budget(self):
        cc=shutil.which('clang') or shutil.which('cc')
        self.assertTrue(cc)
        with tempfile.TemporaryDirectory() as d:
            exe=str(Path(d)/'test')
            subprocess.run([cc,'-std=c11','-Wall','-Wextra','-Werror','-I'+str(ROOT/'Common'),
                            str(ROOT/'tests/activity_diagnostic_host.c'),'-o',exe],check=True)
            self.assertIn(b'300000 initial failures',subprocess.check_output([exe]))


if __name__ == '__main__':
    unittest.main()

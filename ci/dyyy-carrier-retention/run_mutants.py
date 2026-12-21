#!/usr/bin/env python3
"""Bounded host mutations. Product files are never overwritten."""
import pathlib,subprocess,tempfile,json,os
P=pathlib.Path(__file__).resolve().parents[2]
C=P/'debs/DYYY';T=pathlib.Path(__file__).resolve().parent
out=P.parent/'checks/mutants';out.mkdir(parents=True,exist_ok=False)
rows=[]
policy=(C/'DYYYCarrierEvidencePolicy.h').read_text()
mutants=[('no-queue-limit','if (b->pending >= 4)','if (false)'),
 ('no-disabled-gate','if (!consent || !full_screen || !option)','if (false)'),
 ('unbounded-part-size','bytes <= 65536','bytes <= 65537'),
 ('no-reentrant-gate','if (reading || in_hit)','if (false)'),
 ('no-time-limit','elapsed > 240.0','elapsed > 241.0'),
 ('no-kind-file-limit','parts > maximum - b->kind_files[kind]','parts > 10000')]
with tempfile.TemporaryDirectory(prefix='dyyy-ce-mutants-') as tmp:
 root=pathlib.Path(tmp)
 for name,old,new in mutants:
  assert policy.count(old)==1,name
  d=root/name;d.mkdir();(d/'DYYYCarrierEvidencePolicy.h').write_text(policy.replace(old,new))
  binary=d/'test';q=subprocess.run(['/usr/bin/clang','-std=c11','-Wall','-Wextra','-Werror','-Wno-unused-parameter','-pedantic','-I'+str(d),str(T/'policy_tests.c'),'-o',str(binary)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=30)
  row={'name':name,'compile_rc':q.returncode};(out/(name+'-compile.log')).write_bytes(q.stdout)
  if q.returncode==0:
   q=subprocess.run([str(binary)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=10)
   row.update(runtime_rc=q.returncode,runtime_rejected=q.returncode==1);(out/(name+'-runtime.log')).write_bytes(q.stdout)
  rows.append(row)
 result={'status':'PASS' if all(x.get('runtime_rejected') for x in rows) else 'FAIL','rows':rows,'scope':'production pure policy host tests, not UIKit'}
 (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2));raise SystemExit(result['status']!='PASS')

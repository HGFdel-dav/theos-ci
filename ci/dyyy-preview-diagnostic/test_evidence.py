#!/usr/bin/env python3
"""Mutate saved execution receipts and ensure the independent reader refuses."""
import argparse,json,pathlib,shutil,tempfile
from evidence import verify,load,sha

def main():
 ap=argparse.ArgumentParser();ap.add_argument('--evidence',type=pathlib.Path,required=True);ap.add_argument('--output',type=pathlib.Path,required=True);a=ap.parse_args()
 good=verify(a.evidence);results=[]
 # A copied receipt still names the original absolute build directory. Change
 # only those two paths in the isolated fixture, then verify it BEFORE mutation.
 expected={
  'fake-summary':'missing compiler/execution receipts',
  'missing-executable':'missing replay artifact: layout-on/replay',
  'fake-binary-with-updated-hash':'not an executable host image',
  'compile-failure-as-killed-mutant':'compile failure is not a behavior result',
  'wrong-production-hash':'candidate identity differs',
  'missing-real-method-rehashed':'actual production method missing: + (void)updatePreviewContent:',
  'surviving-mutant-rehashed':'compile failure is not a behavior result',
  'missing-compiler-transcript':'compiler or run transcript missing',
 }
 def run(label,mutate):
  with tempfile.TemporaryDirectory(prefix='d28-receipt-negative-') as td:
   p=(pathlib.Path(td)/'evidence').resolve();shutil.copytree(a.evidence,p)
   r=load(p/'RESULT.json')
   for row in r['replays']:
    d=p/row['label'];old=a.evidence.resolve()/row['label'];f=d/'RESULT.json';j=load(f)
    cmd=j['command']
    for name in ('replay.m','replay'):
     assert cmd.count(str(old/name))==1
     cmd[cmd.index(str(old/name))]=str(d/name)
    f.write_text(json.dumps(j,indent=2)+'\n');row['result_sha256']=sha(f)
   store(p,r)
   if verify(p)!=good:raise AssertionError('unmodified fixture failed: '+label)
   mutate(p)
   try:verify(p)
   except ValueError as e:
    if str(e)!=expected[label]:raise AssertionError('unexpected refusal: '+label+': '+str(e)) from e
    results.append(dict(label=label,control_verified=True,rejected=True,reason=str(e)));return
   raise AssertionError('bad receipt accepted: '+label)
 def store(p,r): (p/'RESULT.json').write_text(json.dumps(r,indent=2)+'\n')
 def change_receipt(p,index,fn):
  r=load(p/'RESULT.json');fn(p/r['replays'][index]['label'],r['replays'][index]);store(p,r)
 def fake(p):
  store(p,dict(state='DIAGNOSTIC_HOST_PASS',**{'pass':True},actual_diagnostic_executed=True,mode='gnu-host',layout_checks_on=462,layout_checks_off=462,replays=[]))
 def absent(p): (p/'layout-on/replay').unlink()
 def not_binary(p):
  def edit(d,row): (d/'replay').write_bytes(b'NO COMPILER WAS RUN');row['binary_sha256']=sha(d/'replay')
  change_receipt(p,2,edit)
 def compilefail(p):
  def edit(d,row):
   j=load(d/'RESULT.json');j['compile_exit']=1;(d/'RESULT.json').write_text(json.dumps(j));row['compile_exit']=1;row['result_sha256']=sha(d/'RESULT.json')
  change_receipt(p,4,edit)
 def source(p):
  r=load(p/'RESULT.json');r['source_sha256']['DYYYPreviewDiagnostic.h']='0'*64;store(p,r)
 def missing_method(p):
  def edit(d,row):
   f=d/'replay.m';text=f.read_text();old='DYYYPreviewDiagMark(DYYYPreviewReasonAccepted);';assert text.count(old)==1;f.write_text(text.replace(old,'/* actual method omitted */'))
   row['generated_sha256']=sha(f);j=load(d/'INPUTS.json');j['generated_sha256']=sha(f);(d/'INPUTS.json').write_text(json.dumps(j));row['inputs_sha256']=sha(d/'INPUTS.json')
  change_receipt(p,2,edit)
 def failed_mutant(p):
  def edit(d,row):
   j=load(d/'RESULT.json');j['run_exit']=0;(d/'RESULT.json').write_text(json.dumps(j));row['exit']=0;row['result_sha256']=sha(d/'RESULT.json')
  change_receipt(p,4,edit)
 for label,fn in [('fake-summary',fake),('missing-executable',absent),('fake-binary-with-updated-hash',not_binary),('compile-failure-as-killed-mutant',compilefail),('wrong-production-hash',source),('missing-real-method-rehashed',missing_method),('surviving-mutant-rehashed',failed_mutant),('missing-compiler-transcript',lambda p:(p/'layout-on/compile.log').unlink())]:run(label,fn)
 report=dict(status='RECEIPT_NEGATIVES_PASS',tests=results,positive=good['status']);a.output.write_text(json.dumps(report,indent=2)+'\n');print(report['status'],len(results))
if __name__=='__main__':main()

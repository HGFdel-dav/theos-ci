#!/usr/bin/env python3
"""Verbatim production C scan on fake bytes; no Apple build or kernel access."""
from pathlib import Path
import hashlib,json,subprocess,tempfile
S=Path(__file__).resolve().parents[1]
def extract(text):
 start='// Candidate discovery reuses the original triple and nearby int-pair shapes.'
 end='static BOOL STLocWrite64Inside('
 a='static BOOL STLocSwapCountFromBytes('
 b='static BOOL STLocSwapDerivedFiles('
 for x in (start,end,a,b):assert text.count(x)==1,x
 return text[text.index(start):text.index(end)]+text[text.index(a):text.index(b)]
def main():
 text=(S/'Sources/STLocate.m').read_text();code=extract(text)
 assert text.count('swap mutation unavailable: candidate identity and live-file ownership unverified on 19F77; no write')==3
 assert 'gCachedTriple' not in text
 fixture=S/'Tools/test_swap_scan.c';rows=[]
 early='words[0]=buffer[index];words[1]=buffer[index+1];words[2]=buffer[index+2];'
 variants=[('first-hit',early,early+' free(buffer);if(address)*address=only;if(a)*a=words[0];if(b)*b=words[1];if(c)*c=words[2];return YES;','second-candidate-no-cache'),
 ('incomplete','if(!STLocRead(base,buffer,wanted)){gChunksFailed++;gSwapIssue=STLocSwapReadFailed;goto fail;}','if(!STLocRead(base,buffer,wanted)){base+=chunk;continue;}','late-read-fails-closed'),
 ('pair-incomplete','if(!STLocRead(candidate,pair,sizeof(pair))) {gChunksFailed++;gSwapIssue=STLocSwapReadFailed;return NO;}','if(!STLocRead(candidate,pair,sizeof(pair))) {continue;}','pair-read-fails-closed'),
 ('readback','if(memcmp(verify,words,sizeof(words))||memcmp(current,pair,sizeof(pair)))','if(NO&&(memcmp(verify,words,sizeof(words))||memcmp(current,pair,sizeof(pair))))','triple-readback-changed'),
 ('missing-zero','if(!present||!files)return NO;','(void)present;if(!files)return NO;','missing-not-zero')]
 for name,old,new,label in variants:assert code.count(old)==1,name
 with tempfile.TemporaryDirectory(prefix='swaptune-scan-') as tmp:
  d=Path(tmp)
  for name,body,opt,label in [('good-O0',code,'-O0',None),('good-O2',code,'-O2',None)]+[(n,code.replace(o,r,1),'-O2',label) for n,o,r,label in variants]:
   (d/'SwapScan.inc').write_text(body);binary=d/name
   p=subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(d),str(fixture),'-o',str(binary)],capture_output=True,text=True,timeout=120)
   if p.returncode:raise AssertionError((name,'compile',p.stdout,p.stderr))
   r=subprocess.run([str(binary)],capture_output=True,text=True,timeout=30)
   if r.returncode!=(71 if label else 0) or (label and r.stderr!='SWAP_SCAN_FAIL '+label+'\n'):raise AssertionError((name,'run',r.returncode,r.stdout,r.stderr))
   rows.append({'variant':name,'exit':r.returncode,'stdout':r.stdout,'stderr':r.stderr})
 print(json.dumps({'mode':'VERBATIM_PRODUCTION_C_FAKE_READS','source_sha256':hashlib.sha256(text.encode()).hexdigest(),'extracted_sha256':hashlib.sha256(code.encode()).hexdigest(),'results':rows,'Apple_executed':0,'device_access':0,'writes_enabled':False},indent=2))
if __name__=='__main__':main()

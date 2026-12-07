#!/usr/bin/env python3
"""Actual copied bad-source controls. No compilation, device, network or retries."""
import hashlib,json,os,pathlib,shutil,subprocess,sys,tempfile
sys.dont_write_bytecode=True
C=pathlib.Path(__file__).resolve().parent;R=C.parents[1]
M=[
 ('CACHE_IGNORES_TEXT','DYYYFloatSpeedButton.m','cachedOptions && [cachedConfig isEqualToString:speedConfig]','cachedOptions'),
 ('CACHE_RETAINS_MUTABLE_KEY','DYYYFloatSpeedButton.m','cachedConfig = [speedConfig copy];','cachedConfig = speedConfig;'),
 ('CACHE_RETURNS_MUTABLE_ARRAY','DYYYFloatSpeedButton.m','NSArray<NSString *> *options = [DYYYParsedSpeedOptionsFromString(speedConfig) copy];','NSArray<NSString *> *options = DYYYParsedSpeedOptionsFromString(speedConfig);'),
 ('CACHE_SHARED_BY_WORKERS','DYYYFloatSpeedButton.m','if (!NSThread.isMainThread) {\n        return DYYYParsedSpeedOptionsFromString(speedConfig);','if (NO) {\n        return DYYYParsedSpeedOptionsFromString(speedConfig);'),
 ('REQUIRED_SPEEDS_NOT_RECHECKED','DYYYFloatSpeedButton.m','!DYYYSpeedOptionsCoverRequiredPlaybackSpeeds(validSpeeds)','NO'),
 ('BURST_NOT_COALESCED','DYYYFloatingButtonCoordinator.m','if (self.defaultsRefreshScheduled) return;','/* missing coalescing guard */'),
 ('PENDING_FLAG_STUCK','DYYYFloatingButtonCoordinator.m','self.defaultsRefreshScheduled = NO;','/* missing reset */'),
 ('PENDING_FLAG_UNSYNCHRONIZED','DYYYFloatingButtonCoordinator.m','@synchronized (self) {','if (YES) {')]
def main():
 out=pathlib.Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=False);rows=[]
 env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1');script=C/'test_hotpath_source.py'
 def run(label,source):
  child=dict(env,DYYY_HOTPATH_SOURCE=str(source));log=out/(label+'.log')
  with log.open('wb') as f:p=subprocess.run([sys.executable,'-S',str(script)],env=child,stdout=f,stderr=subprocess.STDOUT,timeout=60)
  data=log.read_bytes();return p.returncode,data,hashlib.sha256(data).hexdigest()
 good,data,h=run('good',R/'debs/DYYY');assert good==0,data[-3000:]
 rows.append({'label':'good','exit':good,'sha256':h})
 for label,name,a,b in M:
  with tempfile.TemporaryDirectory(prefix='dyyy-hotpath-bad-') as t:
   source=pathlib.Path(t)/'source';shutil.copytree(R/'debs/DYYY',source)
   p=source/name;raw=p.read_text();count=raw.count(a);assert count==(2 if label=='PENDING_FLAG_UNSYNCHRONIZED' else 1),(label,count)
   p.write_text(raw.replace(a,b));code,data,h=run(label,source)
   assert code==1 and b'FAIL:' in data and b'ERROR:' not in data,(label,code,data[-3000:])
   rows.append({'label':label,'exit':code,'sha256':h,'original_sha256':hashlib.sha256(raw.encode()).hexdigest(),'bad_source_sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
 (out/'RESULT.json').write_text(json.dumps({'state':'SOURCE_CONTROLS_GOOD0_BAD1','bad_sources':len(M),'rows':rows,'native_executed':0},indent=2)+'\n')
 print('HOTPATH_SOURCE_MUTANTS good=0 bad=1 total='+str(len(M))+' native=0')
if __name__=='__main__':main()

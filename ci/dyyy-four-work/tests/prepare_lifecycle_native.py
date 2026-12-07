#!/usr/bin/env python3
"""Exact live/observer production excerpts; prepare only, never compiles."""
import pathlib,sys,json,hashlib
R=pathlib.Path(__file__).resolve().parents[1]
def sha(b):return hashlib.sha256(b).hexdigest()
def extract(t,start,end):
 assert t.count(start)==1 and t.count(end)==1,(start,end)
 return t[t.index(start):t.index(end)]
def main():
 out=R/'evidence/lifecycle-native-prepared';out.mkdir(parents=True,exist_ok=False);rows=[]
 items=[('live','DYYY.xm','static NSHashTable<UIView *> *DYYYLiveDurationTrackedRoots(void)', 'static UIViewController *DYYYLiveDurationContainerAudienceVC(id container)', '/* PRODUCTION_LIVE */'),('observer','DYYYSettings.xm','@interface DYYYRemoteConfigObservation : NSObject {','static NSString *DYYYStringOrEmpty(id value)', '/* PRODUCTION_OBSERVER */')]
 for suite,name,start,end,marker in items:
  p=R/'candidate/debs/DYYY'/name;raw=p.read_bytes();text=raw.decode();body=extract(text,start,end)
  template=(R/'tests'/(suite+'_native.m.in')).read_text();assert template.count(marker)==1
  fixture=template.replace(marker,body);target=out/(suite+'.m');target.write_text(fixture)
  rows.append({'suite':suite,'phase':'candidate','fixture':target.name,'sha256':sha(target.read_bytes()),'source':name,'source_sha256':sha(raw),'excerpts':[{'start':start,'end':end,'raw_sha256':sha(body.encode()),'adaptation':'none; external UIKit/timer dependencies substituted by fixture classes'}],'native_executed':False})
 (out/'MANIFEST.json').write_text(json.dumps({'status':'PREPARED_NOT_COMPILED_NOT_RUN','fixtures':rows,'boundary':'Real Foundation notification center and Objective-C ownership; fake UIKit/timer, no iOS scheduling/audio/player/CPU measurement.'},indent=2)+'\n')
 print('PREPARED lifecycle exact-production live+observer fixtures; native=0')
if __name__=='__main__':main()

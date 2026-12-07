#!/usr/bin/env python3
"""Prepare exact comment/helper and coordinator/Ensure production excerpts; never compile/run."""
import pathlib,hashlib,json,sys
sys.dont_write_bytecode=True
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));from test_speed_local import function
R=pathlib.Path(__file__).resolve().parents[1]
def sha(b):return hashlib.sha256(b).hexdigest()
def main():
 out=R/'evidence/comment-coordinator-prepared';out.mkdir(parents=True,exist_ok=False);rows=[]
 source=R/'candidate/debs/DYYY';u=(source/'DYYYUtils.m').read_text();x=(source/'DYYY.xm').read_text();c=(source/'DYYYFloatingButtonCoordinator.m').read_text();h=(source/'DYYYFloatingButtonCoordinator.h').read_text()
 def fixture(suite,parts,meta,sources):
  template=(R/'tests'/(suite+'_native.m.in')).read_text()
  for marker,body in parts.items():assert template.count(marker)==1,marker;template=template.replace(marker,body,1)
  target=out/(suite+'.m');target.write_text(template)
  rows.append({'suite':suite,'phase':'candidate','fixture':target.name,'sha256':sha(target.read_bytes()),'sources':{name:sha((source/name).read_bytes()) for name in sources},'excerpts':meta,'native_executed':False})
 ubodies=[];umeta=[]
 for sig,counter in [('+ (BOOL)_traverseViewHierarchy:',None),('+ (NSArray<__kindof UIView *> *)findAllSubviewsOfClass:','gSingleQueries'),('+ (NSArray<NSArray<UIView *> *> *)findAllSubviewsOfClasses:','gMultiQueries'),('+ (void)applyBlurEffectToView:',None)]:
  raw=function(u,sig);body=raw
  if counter:i=body.index('{');body=body[:i+1]+'\n    '+counter+'++;'+body[i+1:]
  ubodies.append(body);umeta.append({'source':'DYYYUtils.m','signature':sig,'raw_sha256':sha(raw.encode()),'generated_sha256':sha(body.encode()),'instrumentation':counter+' entry counter only' if counter else 'none'})
 hook=x.split('%hook AWECommentContainerViewController\n');assert len(hook)==2;method=function(hook[1].split('\n%end',1)[0],'- (void)viewDidLayoutSubviews');start=method.index('    if (!DYYYGetBool(@"DYYYEnableCommentBlur"))');tail=method[start:];body='- (void)applyInputMaterial {\n'+tail
 umeta.append({'source':'DYYY.xm','signature':'AWECommentContainerViewController viewDidLayoutSubviews material tail','raw_sha256':sha(tail.encode()),'generated_sha256':sha(body.encode()),'boundary':'Exact tail from enable gate to method end; wrapper renamed, original/layout/pause lifecycle prefix not executed.'})
 fixture('comment',{'/* PRODUCTION_UTILS */':'\n\n'.join(ubodies),'/* PRODUCTION_COMMENT_TAIL */':body},umeta,['DYYYUtils.m','DYYY.xm'])
 cbodies=[];cmeta=[]
 sigs=['+ (DYYYFloatingButtonVisibility)visibilityWithPlayback:','+ (instancetype)sharedCoordinator','+ (BOOL)isControllerVisible:','+ (BOOL)isRelaxedVisibleInteractionController:','+ (UIViewController *)currentInteractionController','+ (void)registerInteractionController:','+ (void)unregisterInteractionController:','+ (void)commentController:','+ (void)pureModeController:','+ (void)setApplicationActive:','- (void)defaultsDidChange:','+ (void)reloadConfiguration','+ (void)setNeedsRefresh','- (BOOL)hasVisibleController:','+ (void)refresh {','+ (void)refreshWithCurrentInteractionController:','+ (void)refreshWithInteractionController:']
 for sig in sigs:
  raw=function(c,sig);body=raw
  if sig=='+ (UIViewController *)currentInteractionController':i=body.index('{');body=body[:i+1]+'\n    gSelections++;'+body[i+1:]
  cbodies.append(body);cmeta.append({'source':'DYYYFloatingButtonCoordinator.m','signature':sig,'raw_sha256':sha(raw.encode()),'generated_sha256':sha(body.encode()),'instrumentation':'currentInteractionController entry counter only' if body!=raw else 'none'})
 extension=c[c.index('@interface DYYYFloatingButtonCoordinator ()'):c.index('\n@implementation DYYYFloatingButtonCoordinator')];header='\n'.join(line for line in h.splitlines() if not line.startswith('#import'))
 ebodies=[]
 for sig in ['id DYYYCurrentSpeedInteractionController(void)','static void DYYYEnsureFloatSpeedButton(']:
  raw=function(x,sig);ebodies.append(raw);cmeta.append({'source':'DYYY.xm','signature':sig,'raw_sha256':sha(raw.encode()),'generated_sha256':sha(raw.encode()),'instrumentation':'none'})
 fixture('coordinator',{'/* PRODUCTION_HEADER */':header,'/* PRODUCTION_EXTENSION */':extension,'/* PRODUCTION_COORDINATOR */':'\n\n'.join(cbodies),'/* PRODUCTION_ENSURE */':'\n\n'.join(ebodies)},cmeta,['DYYYFloatingButtonCoordinator.m','DYYYFloatingButtonCoordinator.h','DYYY.xm'])
 (out/'MANIFEST.json').write_text(json.dumps({'status':'PREPARED_NOT_COMPILED_NOT_RUN','fixtures':rows,'boundaries':['Fake UIKit geometry/material/timers, real Foundation and dispatch; no iOS runtime/performance claim.','Coordinator actual visibility/selection/register/schedule/refresh and Ensure are extracted; playback matching/restore, button attach/reload and clear polling effects are controlled outside dependencies.','Comment exact material tail excludes original lifecycle/pause prefix. Background-alpha inherited gate is preserved, not claimed fixed.']},indent=2)+'\n')
 print('PREPARED comment+coordinator exact production excerpts; native=0')
if __name__=='__main__':main()

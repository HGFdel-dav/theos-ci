#!/usr/bin/env python3
"""Generate exact production excerpts for future macOS checks. No compile/run."""
import pathlib,json,hashlib,sys
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent))
from test_speed_local import function
R=pathlib.Path(__file__).resolve().parents[1];O=R/'evidence/speed-native-prepared';O.mkdir(exist_ok=False)
F=R/'before/ci/dyyy-speed-label-sync/tests/native_speed_label.m'
base_fixture=F.read_text()
def change(t,a,b):
 assert t.count(a)==1,a
 return t.replace(a,b,1)

def generate(phase):
 S=R/phase/'debs/DYYY';xm=(S/'DYYY.xm').read_text();speed=(S/'DYYYFloatSpeedButton.m').read_text()
 fixture=base_fixture
 fixture=change(fixture,'- (double)doubleForKey:(NSString *)key;','- (double)doubleForKey:(NSString *)key;\n- (id)objectForKey:(NSString *)key;\n- (void)setObject:(id)value forKey:(NSString *)key;')
 fixture=change(fixture,'- (BOOL)boolForKey:(NSString *)key { return [self.values[key] boolValue]; }','- (id)objectForKey:(NSString *)key { return self.values[key]; }\n- (void)setObject:(id)value forKey:(NSString *)key { self.values[key]=value; }\n- (BOOL)boolForKey:(NSString *)key { return [self.values[key] boolValue]; }')
 fixture=change(fixture,'NSArray *getSpeedOptions(void) { return gSpeeds; }','static NSUInteger gParses,gOptionReads;\nstatic NSString *const kDYYYDefaultSpeedSettingsString = @"0.75,1.0,1.25,1.5,2.0,2.5,3.0";')
 fixture=change(fixture,'    gCurrent=Controller(@"A");','    [TestDefaults standardUserDefaults].values[@"DYYYSpeedSettings"]=[gSpeeds componentsJoinedByString:@","];\n    gCurrent=Controller(@"A");')
 if phase=='candidate':
  fixture=change(fixture,'+ (void)refresh;','+ (void)refresh;\n+ (void)refreshWithCurrentInteractionController:(UIViewController *)controller;')
  fixture=change(fixture,'+ (void)refresh { gRefreshes++; }','+ (void)refresh { gRefreshes++; }\n+ (void)refreshWithCurrentInteractionController:(UIViewController *)controller { if (controller!=gCurrent) abort(); gRefreshes++; }')
 sigs=['static NSString *DYYYFormatSpeedOption(', 'static BOOL DYYYSpeedValuesMatch(', 'static NSString *DYYYSpeedSettingsStringFromValue(', 'static NSArray<NSString *> *DYYYParsedSpeedOptionsFromString(', 'static double DYYYSpeedPreferenceValue(', 'static BOOL DYYYSpeedOptionsContainSpeed(', 'static BOOL DYYYSpeedOptionsCoverRequiredPlaybackSpeeds(']
 if phase=='candidate':sigs+=['static NSArray<NSString *> *DYYYCachedParsedSpeedOptionsFromString(', 'static NSArray<NSString *> *DYYYNormalizedSpeedOptions(']
 sigs+=['BOOL DYYYNormalizeSpeedSettingsForRequiredSpeeds(', 'NSArray *getSpeedOptions()']
 if phase=='candidate':sigs+=['static NSInteger DYYYCurrentSpeedIndexForOptions(']
 sigs+=['NSInteger getCurrentSpeedIndex()', 'float getCurrentSpeed()', 'void setCurrentSpeedIndex(', 'BOOL setCurrentSpeedValue(', 'void updateSpeedButtonUI()']
 bodies=[];meta=[]
 for sig in sigs:
  text=function(speed,sig);adapted=text
  counter='gParses' if sig.startswith('static NSArray<NSString *> *DYYYParsedSpeedOptionsFromString(') else ('gOptionReads' if sig=='NSArray *getSpeedOptions()' else None)
  if counter:
   brace=text.index('{');adapted=text[:brace+1]+'\n    '+counter+'++;'+text[brace+1:]
  bodies.append(adapted);meta.append({'source':'DYYYFloatSpeedButton.m','signature':sig,'raw_sha256':hashlib.sha256(text.encode()).hexdigest(),'instrumentation':counter+' entry counter only' if counter else None})
 for sig in ['static void DYYYClearLongPressSpeedState(', 'static BOOL DYYYAwemeModelsMatch(', 'static NSString *DYYYSpeedAwemeIdentifier(', 'static double DYYYDefaultPlaybackSpeed(', 'static void DYYYRestoreFloatSpeedButtonForAwemeIfNeeded(', 'static void DYYYEnsureFloatSpeedButton(']:
  text=function(xm,sig);bodies.append(text);meta.append({'source':'DYYY.xm','signature':sig,'raw_sha256':hashlib.sha256(text.encode()).hexdigest()})
 tails=[s.split('\n%end',1)[0] for s in xm.split('%hook AWEPlayInteractionViewController\n')[1:] if '- (void)speedButtonTapped:(UIButton *)sender' in s.split('\n%end',1)[0]]
 assert len(tails)==1
 layout=function(tails[0],'- (void)viewDidLayoutSubviews').split('    UIViewController *directParentVC',1)[0]
 assert layout.count('%orig;')==1
 category='@implementation AWEPlayInteractionViewController (LayoutFixture)\n'+layout.replace('%orig;','gOriginalLayouts++;')+'}\n@end\n'
 fixture=change(fixture,'/* PRODUCTION_EXCERPTS */','\n\n'.join(bodies)+'\n'+category)
 extra='''
    Reset(); gParses=0; gOptionReads=0; CHECK(fabsf(getCurrentSpeed()-1.65f)<0.001f);
    CHECK(gOptionReads==EXPECTED_OPTION_READS);
    printf("METRIC normal_current_speed_parses=%lu\\n",(unsigned long)gParses);
    CHECK(gParses==EXPECTED_PARSES);
    [TestDefaults standardUserDefaults].values[@"DYYYCurrentSpeedIndex"]=@(-3);
    CHECK(fabsf(getCurrentSpeed()-0.75f)<0.001f); CHECK(getCurrentSpeedIndex()==0);
    [TestDefaults standardUserDefaults].values[@"DYYYSpeedSettings"]=@"junk,NaN,-2,0";
    CHECK(getSpeedOptions().count==7);
    [TestDefaults standardUserDefaults].values[@"DYYYSpeedSettings"]=@"1.0,2.0";
    CHECK(getSpeedOptions().count==2);
    [TestDefaults standardUserDefaults].values[@"DYYYLongPressSpeed"]=@3.0;
    CHECK(getSpeedOptions().count==7);
    [TestDefaults standardUserDefaults].values[@"DYYYSpeedSettings"]=@"0.75,1.0,2.0,3.0";
    CHECK(DYYYNormalizeSpeedSettingsForRequiredSpeeds()==NO);
    CHECK(!setCurrentSpeedValue(NAN)); CHECK(!setCurrentSpeedValue(-1));
    setCurrentSpeedIndex(-1); CHECK(getCurrentSpeedIndex()==3); CHECK(fabsf(getCurrentSpeed()-3.0f)<0.001f);
    printf("PROGRESS additional-normalization-and-index-contracts\\n");
'''
 if phase=='candidate':
  extra+=(R/'tests/hotpath_speed_cases.part').read_text()
 fixture=change(fixture,'    printf("PASS production-excerpt speed-label scenarios=15 assertions=%lu\\n",(unsigned long)gChecks);',extra+'    printf("PASS production-excerpt speed-label scenarios=15 assertions=%lu\\n",(unsigned long)gChecks);')
 fixture='#define EXPECTED_PARSES '+('0' if phase=='candidate' else '4')+'\n#define EXPECTED_OPTION_READS '+('1' if phase=='candidate' else '2')+'\n'+fixture
 p=O/(phase+'-speed.m');p.write_text(fixture)
 return {'phase':phase,'fixture':p.name,'sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'bodies':meta,'native_run':False}
rows=[generate(p) for p in ['before','candidate']]
(O/'MANIFEST.json').write_text(json.dumps({'status':'PREPARED_NOT_COMPILED_NOT_RUN','fixtures':rows,'old_fixture_sha256':hashlib.sha256(F.read_bytes()).hexdigest(),'boundaries':['macOS Foundation snippets and fake defaults/coordinator; not UIKit/player/device', 'original15cases preserved; exact source parser and index implementation now included','counter injected at parser entry only; wrappers replace layout orig and stub coordinator UI']},indent=2)+'\n')
print('PREPARED exact before/candidate speed functions and original15scenarios; native executed=0')

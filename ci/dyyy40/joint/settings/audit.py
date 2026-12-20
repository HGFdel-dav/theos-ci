from pathlib import Path
import sys,re,json,subprocess,unittest,collections,hashlib
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import os
from common import body,code,sha,SOURCE,REPO,TOK
BASE='2b0aeef2089ccb51888d454a4eac2196f87a35d5'
files=('DYYYSettings.xm','DYYYSettingsHelper.m')
actual={n:(SOURCE/n).read_text() for n in files}
before={n:subprocess.check_output(['git','-C',str(REPO),'show',BASE+':debs/DYYY/'+n]).decode() for n in files}

def verify(a):
 s=a[files[0]];h=a[files[1]]
 assert 'viewModel.colorStyle' not in code(s) and 'viewModel.colorStyle' not in code(h)
 for name,t in a.items():
  styles=lambda text:collections.Counter(re.findall(r'\b(?!viewModel\b)\w+\.colorStyle\s*=\s*\d+;',code(text)))
  # Match raw numeric assignments: code masks only strings, not these literals.
  assert styles(t)==styles(before[name]),name+' row styles changed'
 show=body(s,'void showDYYYSettingsVC(')
 assert '__weak UINavigationController *weakNavigationController = rootVC.navigationController;' in show
 assert '[rootVC.navigationController pushViewController:' not in show
 assert 'DYYYBuildSettingsSearchIndexIfNeeded(mainItems)' not in show
 assert 'DYYYAttachSettingsSearchHeader(settingsVC, viewModel, rootSections, mainItems)' in show
 assert 'viewModel.sectionDataArray = rootSections;' in show
 sub=body(h,'+ (AWESettingBaseViewController *)createSubSettingsViewController:')
 assert 'viewModel.sectionDataArray = sectionsArray;' in sub and '&kViewModelKey' in sub
 sections=body(s,'- (NSArray *)sectionsForSearchText:')
 assert sections.index('if (query.length == 0)')<sections.index('if (self.categoryItems.count > 0)')
 assert sections.count('DYYYBuildSettingsSearchIndexIfNeeded(')==1
 assert '@catch (__unused NSException *exception)' in sections
 assert 'return self.originalSections;' in sections.split('@catch',1)[1].split('@finally',1)[0]
 assert '@finally' in sections and 'DYYYResetSettingsSearchIndex();' in sections.split('@finally',1)[1]
 assert 'self.searchEntries = DYYYSettingsSearchEntries();' in sections and 'self.categoryItems = nil;' in sections
 register=body(s,'static void DYYYRegisterSearchSections(')
 assert '!DYYYBuildingSettingsSearchIndex' in register
 build=body(s,'static void DYYYBuildSettingsSearchIndexIfNeeded(')
 assert '@finally' in build and 'DYYYBuildingSettingsSearchIndex = wasBuilding;' in build
 assert '[NSHashTable weakObjectsHashTable]' in s
 assert 'NSHashTable<AWESettingItemModel *> *clearDependentItems' in s and 'NSHashTable<AWESettingItemModel *> *speedDependentItems' in s
 assert '__block __weak AWESettingItemModel *saveABTestConfigFileItemRef' in s
 assert 'BOOL updatesClearDependencies = (item == enableClearButton);' in s
 assert 'if (updatesClearDependencies)' in s
 assert '__weak AWESettingsViewModel *weakEntryModel = self;' in s
 assert 'UIViewController *rootVC = weakEntryModel.controllerDelegate;' in s
 assert '__weak AWESettingItemModel *weakTextItem = item;' in h
 assert 'AWESettingItemModel *item = weakTextItem;' in h
 assert len(re.findall(r'__weak AWESettingItemModel \*dyyyWeakHandlerOwner\d+ = ',s))==26
 for m in re.finditer(r'(\w+)\.(cellTappedBlock|switchChangedBlock) = \^\{',s):
  opening=m.end()-1;depth=0;end=None
  for t in TOK.finditer(s,opening):
   if t[0]=='{':depth+=1
   elif t[0]=='}':
    depth-=1
    if depth==0:end=t.end();break
  assert end
  b=code(s[m.end():end])
  if re.search(r'\b'+m[1]+r'\b',b):
   assert re.search(r'AWESettingItemModel \*'+m[1]+r' = dyyyWeakHandlerOwner\d+;',b),str(m[1])+' captures owner'
 # Preserve exact preexisting cancellation/back/save/notification and native agreement.
 for sig in ('- (BOOL)handleBackNavigationRequest','- (void)searchTextDidChange:','- (void)restoreNavigationGestureState','- (void)gestureRecognizerShouldBegin:'):
  if sig=='- (void)gestureRecognizerShouldBegin:':continue
  assert body(s,sig)==body(before[files[0]],sig),sig
 for sig in ('+ (void)setUserDefaults:','+ (void)handleConflictsAndDependenciesForSetting:','+ (void)applyDependencyRulesForItem:','+ (void)showUserAgreementAlert','+ (void)showTextInputAlert:(NSString *)title defaultText:(NSString *)defaultText placeholder:'):
  assert body(h,sig)==body(before[files[1]],sig),sig
 assert body(s,'static void DYYYInstallRemoteConfigObserver(')==body(before[files[0]],'static void DYYYInstallRemoteConfigObserver(')
 return True

if __name__=='__main__':
 out=Path(os.environ['DYYY40_AUDIT_OUTPUT']);out.parent.mkdir(parents=True,exist_ok=True)
 result={'status':'INCOMPLETE','source_sha256':{n:sha((SOURCE/n).read_bytes()) for n in files},'boundary':'Source contracts and rejected source mutations only; not Apple compilation, Foundation ARC/true-weak or real settings UI execution.'}
 try:
  assert verify(actual)
  mutations=[(files[0],'// 页面模型沿用原生默认样式','viewModel.colorStyle = 0; // 页面模型沿用原生默认样式'),(files[1],'// 与主页面一致','viewModel.colorStyle = 0; // 与主页面一致'),(files[0],'dyyyItem.colorStyle = 2;','dyyyItem.colorStyle = 0;'),(files[0],'DYYYAttachSettingsSearchHeader(settingsVC, viewModel, rootSections, mainItems);','DYYYBuildSettingsSearchIndexIfNeeded(mainItems);\nDYYYAttachSettingsSearchHeader(settingsVC, viewModel, rootSections, mainItems);'),(files[0],'!DYYYBuildingSettingsSearchIndex || categoryTitle.length','categoryTitle.length'),(files[0],'self.categoryItems = nil;',''),(files[0],'__block __weak AWESettingItemModel *saveABTestConfigFileItemRef','__block AWESettingItemModel *saveABTestConfigFileItemRef'),(files[0],'NSHashTable<AWESettingItemModel *> *clearDependentItems','NSMutableArray<AWESettingItemModel *> *clearDependentItems'),(files[0],'DYYYBuildingSettingsSearchIndex = wasBuilding;','DYYYBuildingSettingsSearchIndex = YES;'),(files[0],'__weak UINavigationController *weakNavigationController','UINavigationController *weakNavigationController'),(files[1],'AWESettingItemModel *item = weakTextItem;','AWESettingItemModel *item = nil;'),(files[0],'self.viewModel.sectionDataArray = self.originalSections;','self.viewModel.sectionDataArray = @[];'),(files[0],'        } @catch (__unused NSException *exception) {\n            // 不发布半成品索引，分类输入仍在，下次搜索可重试；原页面继续可用。\n            return self.originalSections;\n        } @finally {','        } @finally {')]
  rejected=[]
  for name,old,new in mutations:
   assert old in actual[name],old
   bad=dict(actual);bad[name]=actual[name].replace(old,new,1)
   try:verify(bad)
   except (AssertionError,ValueError):rejected.append(old)
   else:raise AssertionError('mutation accepted '+old)
  result.update(status='SOURCE_CONTRACT_PASS',self_handler_weak_entries=26,source_mutants_rejected=len(rejected),source_mutants_total=len(mutations),source_unchanged=all(sha((SOURCE/n).read_bytes())==v for n,v in result['source_sha256'].items()),tests=['main/sub style compatibility','row style exact preserved','first nonempty search laziness','local search ownership and finally reset','weak category navigation','26 own-handler + generic-text weak captures','weak speed/clear dependency graph','native save/notify/dependency/cancel/agreement unchanged','remote-observer untouched'])
 except BaseException as e:
  result.update(status='FAILED',error=repr(e));out.write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n');raise
 out.write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n');print(json.dumps(result,indent=2,ensure_ascii=False))

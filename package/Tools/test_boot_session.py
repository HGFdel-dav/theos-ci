#!/usr/bin/env python3
"""Portable real C identity checks + exact production wiring. Never iOS execution."""
from pathlib import Path
import hashlib,json,shutil,subprocess,tempfile,unittest
S=Path(__file__).resolve().parents[1]
def require(ok,message):
 if not ok:raise AssertionError(message)
def contract(root):
 p=lambda n:(root/n).read_text()
 h=p('Sources/STBootIdentity.h');r=p('Sources/STRuntime.m');b=p('Sources/STBand.m');v=p('Sources/Prefs/STPrefs.m')
 for text in (r,b,v):require('#import "STBootIdentity.h"' in text,'shared-header')
 require(h.count('sysctlbyname("kern.bootsessionuuid"')==2,'two-session-reads')
 require('!STBSSameUUID(uuid,sizeof(uuid),again,n)' in h,'same-session-recheck')
 require('return STBootRead();' in r and 'return STBootStamp(STBootRead());' in b,'real-shared-read')
 require('if(!STBootSame(stamp,boot))return nil;' in v,'prefs-session-check')
 require('STBootSame(previous[@"boot"],boot)' in r,'journal-session-check')
 require('STBootSame(saved[@"boot"],STRunBoot())' in r,'watch-session-check')
 require('if(STBootLegacyNeedsHold(previous,boot))return STRunHoldLegacy(previous,boot,device,settings,dry);' in r,'legacy-block-before-work')
 require(r.index('if(STBootLegacyNeedsHold(previous,boot))')<r.index('scope=restoreOnly?STPolicyBeginRuntimeRestore'),'legacy-before-native-policy')
 require('journal[@"priorSnapshot"]=[previous copy];' in r and '[prior removeObjectForKey:@"priorSnapshot"]' not in r,'whole-history-retained')
 require('STRuntimeResume' in r and 'if(STBootLegacyNeedsHold(journal,boot))return EX_TEMPFAIL;' in r,'resume-no-legacy-replay')
 require('if(!STRunValidJournal(next)||(!dry&&!STRunStore(ST_BACKUP_LEAF,next)))return NO;' in r,'mixed-journal-refused')
 require(r.index('if(!STRunValidJournal(next)')<r.index('journal[@"protectionRecords"]=pending;return YES;'),'no-memory-pollution')
 require('if([protection[@"state"] isEqual:@"journal-failed"])return EX_IOERR;' in r,'stop-after-uncertain-intent')
 require('if(![c[@"boot"] isEqual:STBandBoot()])return ESTALE;' in b,'submit-session-check')
 require('STBootLegacyReceiptBound' in v and 'STBootLegacyReceiptBound' in r,'bound-hold-visibility')
 require('legacyUnbound' in v and '尚未恢复' in v,'no-fake-recovery')
 require('(STPathsStrictBoolean(settings[@"tuning_enabled"])&&[settings[@"tuning_enabled"] boolValue])?@YES:@NO' in r,'legacy-status-tuning-cfboolean')
 require(r.count('@"remainingCapacity":(journal[@"capacity"]!=nil)?@YES:@NO')==2,'recovery-capacity-cfboolean')
 require(r.count('@"remainingCapacity":@(journal[@"capacity"]!=nil)')==0,'recovery-capacity-no-numeric-boxing')
 return True
class Wiring(unittest.TestCase):
 def test_current(self):self.assertTrue(contract(S))
 def test_real_bad_sources(self):
  changes=[('Sources/Prefs/STPrefs.m','if(!STBootSame(stamp,boot))return nil;','if(NO)return nil;'),
   ('Sources/STRuntime.m','if(STBootLegacyNeedsHold(previous,boot))return STRunHoldLegacy(previous,boot,device,settings,dry);',';'),
   ('Sources/STRuntime.m','journal[@"priorSnapshot"]=[previous copy];','journal[@"priorSnapshot"]=@{};'),
   ('Sources/STBand.m','if(![c[@"boot"] isEqual:STBandBoot()])return ESTALE;',';'),
   ('Sources/STBootIdentity.h','!STBSSameUUID(uuid,sizeof(uuid),again,n)','NO'),
   ('Sources/STRuntime.m','@"tuningEnabled":(STPathsStrictBoolean(settings[@"tuning_enabled"])&&[settings[@"tuning_enabled"] boolValue])?@YES:@NO,','@"tuningEnabled":@(STPathsStrictBoolean(settings[@"tuning_enabled"])&&[settings[@"tuning_enabled"] boolValue]),'),
   ('Sources/STRuntime.m','        @"remainingCapacity":(journal[@"capacity"]!=nil)?@YES:@NO,','        @"remainingCapacity":@(journal[@"capacity"]!=nil),'),
   ('Sources/STRuntime.m','            @"remainingKnobs":@([journal[@"knobs"] count]),@"remainingProtection":@([journal[@"protectionRecords"] count]),@"remainingCapacity":(journal[@"capacity"]!=nil)?@YES:@NO,','            @"remainingKnobs":@([journal[@"knobs"] count]),@"remainingProtection":@([journal[@"protectionRecords"] count]),@"remainingCapacity":@(journal[@"capacity"]!=nil),')]
  with tempfile.TemporaryDirectory(prefix='boot-source-check-') as tmp:
   d=Path(tmp)
   for name in ('STBootIdentity.h','STRuntime.m','STBand.m','Prefs/STPrefs.m'):
    dst=d/'Sources'/name;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(S/'Sources'/name,dst)
   self.assertTrue(contract(d))
   for name,old,new in changes:
    with self.subTest(path=name,anchor=old):
     path=d/name;text=path.read_text();self.assertEqual(text.count(old),1);path.write_text(text.replace(old,new,1))
     with self.assertRaises(AssertionError):contract(d)
     path.write_text(text);self.assertTrue(contract(d))
 def test_actual_host_core(self):
  cc=shutil.which('cc');self.assertIsNotNone(cc)
  with tempfile.TemporaryDirectory(prefix='boot-real-c-') as tmp:
   d=Path(tmp)
   for opt in ('-O0','-O2'):
    binary=d/opt[1:];cmd=[cc,'-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(S/'Sources'),str(S/'Tools/test_boot_session.c'),'-o',str(binary)]
    subprocess.run(cmd,check=True,timeout=90)
    p=subprocess.run([str(binary)],capture_output=True,text=True,timeout=15)
    self.assertEqual(p.returncode,0,p.stderr);self.assertIn('BOOT_CORE_PASS',p.stdout);print(opt,p.stdout.strip(),flush=True)
   original=(S/'Sources/STBootSessionCore.h').read_text()
   for i,(old,new) in enumerate([('bytes!=37','false'),('memcmp(a,b,37)==0','true'),('if(!observed)return true;','if(!observed)return false;')]):
    with self.subTest(mutant=i):
     self.assertEqual(original.count(old),1);(d/'STBootSessionCore.h').write_text(original.replace(old,new,1));binary=d/('bad'+str(i))
     subprocess.run([cc,'-std=c11','-O2','-I'+str(d),str(S/'Tools/test_boot_session.c'),'-o',str(binary)],check=True,timeout=90)
     p=subprocess.run([str(binary)],capture_output=True,text=True,timeout=15)
     self.assertEqual(p.returncode,73,p.stderr);self.assertIn('BOOT_CORE_FAIL',p.stderr)
if __name__=='__main__':unittest.main(verbosity=2)

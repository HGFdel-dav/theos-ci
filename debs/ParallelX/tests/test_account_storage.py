"""Run real account IO in synthetic roots, never touch user preferences."""
from pathlib import Path
import fcntl, os, plistlib, shutil, subprocess, sys, tempfile, unittest

ROOT = Path(__file__).resolve().parents[1]
NAME = 'com.niubiprass.clonex.plist'
LOCK = 'com.niubiprass.clonex.lock'

class AccountIO(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.temp.cleanup)
        cls.exe = Path(cls.temp.name)/'account-io'
        subprocess.run([shutil.which('cc') or 'clang','-std=gnu11','-Wall','-Wextra','-Werror',
                        '-I',str(ROOT),str(ROOT/'tests/account_storage_host.c'),'-o',str(cls.exe)],check=True,timeout=120)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(); self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.root = self.base/'Containers/Shared/AppGroup/.jbroot-current'
        self.dir = self.root/'var/mobile/Library/Preferences'
        self.dir.mkdir(parents=True)
        self.file = self.dir/NAME

    def invoke(self, op, data=b'', *, root=None, folder=None):
        return subprocess.run([str(self.exe),str(root or self.root),str(folder or self.dir),op],
                              input=data,stdout=subprocess.PIPE,check=True,timeout=10).stdout

    def test_other_view_is_never_the_destination(self):
        other = self.base/'unrelated'; other.mkdir()
        backup = other/NAME; backup.write_bytes(b'untouched')
        for view in (other, self.base/'unresolvable'):
            raw=plistlib.dumps({'CXStore':{'CXHiddenItems':[view.name]}},fmt=plistlib.FMT_BINARY)
            subprocess.run([str(self.exe),str(self.root),str(self.dir),'write'],
                           env={**os.environ,'PX_ACCOUNT_FIXTURE_VIEW':str(view)},
                           input=raw,check=True,timeout=10)
            self.assertEqual(self.invoke('read'),raw)
            self.assertEqual(backup.read_bytes(),b'untouched')
            self.assertEqual(list(other.iterdir()),[backup])
            self.assertFalse((self.base/'unresolvable').exists())

    def test_missing_does_not_create_defaults_or_lock(self):
        self.assertEqual(self.invoke('read'),b'missing\n')
        self.assertEqual(list(self.dir.iterdir()),[])

    def test_switch_round_trip_in_separate_processes(self):
        menu = self.dir/'com.moxuan.parallelx.plist'
        memory = self.dir/'com.niubiprass.clonex.window-memory.plist'
        for p in (menu,memory): p.write_bytes(b'preserved')
        for hidden in (['reader#cat'], [], ['reader#cat','chat#alt'],['chat#alt'],[]):
            model={'CXStore':{'CXHiddenItems':hidden,'future':9}, 'sibling':42}
            raw=plistlib.dumps(model,fmt=plistlib.FMT_BINARY)
            self.invoke('write',raw)
            self.assertEqual(self.invoke('read'),raw)
            self.assertEqual(plistlib.loads(self.file.read_bytes()),model)
            self.assertEqual(self.file.stat().st_mode & 0o777,0o600)
            self.assertFalse(list(self.dir.glob('*.tmp')))
            for p in (menu,memory): self.assertEqual(p.read_bytes(),b'preserved')

    def test_reject_wrong_root_and_real_user_tree(self):
        ordinary=self.base/'var/mobile/Library/Preferences';ordinary.mkdir(parents=True)
        self.invoke('deny',folder=ordinary,root=self.base)
        other=self.root.with_name('.jbroot-current-old')/'var/mobile/Library/Preferences';other.mkdir(parents=True)
        self.invoke('deny',folder=other)
        self.assertFalse(list(ordinary.iterdir())+list(other.iterdir()))

    def test_no_intermediate_redirect_to_sibling(self):
        p=self.root/'var'; dst=self.root.with_name('.jbroot-old');p.rename(dst);p.symlink_to(dst)
        self.invoke('deny'); self.assertFalse(list(self.dir.iterdir()))

    def test_bad_target_does_not_follow_or_block(self):
        real=self.base/'keep';real.write_bytes(b'keep');self.file.symlink_to(real)
        self.invoke('bad');self.assertEqual(self.invoke('read'),b'denied\n')
        self.assertEqual(real.read_bytes(),b'keep');self.assertTrue(self.file.is_symlink())
        self.file.unlink(); os.mkfifo(self.file);self.invoke('bad')
        self.assertEqual(self.invoke('read'),b'denied\n')

    def test_lock_busy_and_unsafe_lock(self):
        p=self.dir/LOCK
        with p.open('w') as f:
            fcntl.flock(f,fcntl.LOCK_EX); self.invoke('deny')
        p.unlink(); p.symlink_to(self.base/'absent'); self.invoke('deny')
        self.assertFalse((self.base/'absent').exists()); self.assertFalse(self.file.exists())

    def test_replaced_lock(self):
        self.invoke('lock');self.assertFalse(self.file.exists())

    def test_replaced_directory(self):
        self.invoke('swap'); self.assertFalse(self.file.exists())
        self.assertFalse((self.dir.with_name('Preferences.old')/NAME).exists())

    def test_invalid_input_size(self):
        for size in (0,512*1024+1):
            self.file.write_bytes(b'X'*size);self.assertEqual(self.invoke('read'),b'denied\n')
            self.assertEqual(self.file.stat().st_size,size)

    def test_another_folder_inside_same_root_is_not_preferences(self):
        other = self.dir.with_name('Other'); other.mkdir()
        self.invoke('deny', folder=other)
        self.assertFalse(list(other.iterdir()))


class FoundationAccountStore(unittest.TestCase):
    def assemble(self, tmp):
        # Importing a .m as a header enables header-only nullability warnings.
        # Keep the full unmodified implementation as code in the translation unit.
        host = (ROOT/'tests/account_store_foundation.m').read_text()
        production = (ROOT/'Common/PXClonePrefs.m').read_text()
        marker = '#import "Common/PXClonePrefs.m"'
        self.assertEqual(host.count(marker),1)
        source = tmp/'combined.m'
        source.write_text(host.replace(marker,production))
        self.assertIn(production,source.read_text())
        return ['-fblocks','-fobjc-arc','-Wall','-Wextra','-Werror','-Wno-unused-parameter',
                '-I'+str(ROOT),'-I'+str(ROOT/'Common'),str(source)]

    def test_account_backend_static_ios155(self):
        sdk=Path('/opt/theos/sdks/iPhoneOS15.5.sdk')
        if sys.platform=='darwin' or not sdk.exists() or not shutil.which('clang'):
            self.skipTest('iOS SDK syntax lane not available; native lane separate')
        with tempfile.TemporaryDirectory() as tmp:
            args = self.assemble(Path(tmp))
            for role in ('SETTINGS','RUNTIME'):
                subprocess.run(['clang','-fsyntax-only','-target','arm64e-apple-ios15.0',
                    '-isysroot',str(sdk),'-DPXWM_STORE_'+role+'_ONLY=1',*args],check=True,timeout=150)

    def test_apple_end_to_end_storage(self):
        if sys.platform != 'darwin':
            self.skipTest('Requires Apple Foundation, not run on this host')
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp).resolve(); args = self.assemble(tmp)
            root = tmp/'Containers/Shared/AppGroup/.jbroot-fixture'
            folder = root/'var/mobile/Library/Preferences'; folder.mkdir(parents=True)
            store=folder/NAME; legacy=root/'fixture.legacy'
            for role in ('SETTINGS','RUNTIME'):
                subprocess.run(['xcrun','clang','-O2','-DPXWM_STORE_'+role+'_ONLY=1',
                                *args,'-framework','Foundation','-o',str(tmp/role)],check=True,timeout=120)
            def run(action, role='SETTINGS'):
                got = subprocess.check_output([str(tmp/role),str(root),action],timeout=20,text=True)
                self.assertIn('ACCOUNT_OK '+action,got)
            def put(obj): store.write_bytes(plistlib.dumps(obj,fmt=plistlib.FMT_BINARY))
            def doc(): return plistlib.loads(store.read_bytes())
            run('shown'); self.assertFalse(store.exists())
            run('off'); run('hidden','RUNTIME'); run('hidden'); run('no-write','RUNTIME')
            self.assertEqual(doc()['CXStore']['CXHiddenItems'],['book#cat'])
            run('on'); run('shown','RUNTIME'); run('shown')
            before=store.read_bytes(); run('blocked'); run('stale')
            self.assertEqual(store.read_bytes(),before)
            put({'CXStore':{'CXHiddenItems':['chat#alt'],'unknown':5},'sibling':17})
            run('off'); run('hidden','RUNTIME'); run('on')
            self.assertEqual(doc()['sibling'],17); self.assertEqual(doc()['CXStore']['unknown'],5)
            self.assertEqual(doc()['CXStore']['CXHiddenItems'],['chat#alt'])
            put({'CXHiddenItems':['book#cat'],'other':12}); run('on')
            self.assertEqual(doc()['other'],12); self.assertNotIn('CXHiddenItems',doc())
            self.assertEqual(doc()['CXStore']['CXHiddenItems'],[])
            for bad in ({'CXStore':7},{'CXHiddenItems':2},{'CXStore':{'CXSelectionResets':{'key':0}}}):
                put(bad); before=store.read_bytes(); run('corrupt'); self.assertEqual(before,store.read_bytes())
            store.unlink();legacy.write_bytes(plistlib.dumps({'CXStore':{'CXHiddenItems':['book#cat']}}))
            run('hidden','RUNTIME');self.assertTrue(legacy.exists());self.assertFalse(store.exists())
            run('migration');self.assertFalse(legacy.exists());run('hidden','RUNTIME')
            self.assertEqual(doc()['CXStore']['CXHiddenItems'],['book#cat'])

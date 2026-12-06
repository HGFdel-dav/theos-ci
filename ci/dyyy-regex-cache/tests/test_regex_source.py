#!/usr/bin/env python3
"""Source contracts only; no Python regex model or iSH compilation claim."""
import hashlib, json, os, pathlib, re, unittest
D=pathlib.Path(__file__).resolve().parents[1]
B=D/'before'
S=pathlib.Path(os.environ.get('DYYY_REGEX_SOURCE',str(D/'source')))
METHOD_START='+ (NSRegularExpression * _Nullable)fixedRegularExpressionForPurpose:'

def method(text):
    start=text.index(METHOD_START); opening=text.index('{',start)
    depth=1; i=opening+1; quote=None; line=False; block=False
    while i<len(text):
        c=text[i]; n=text[i:i+2]
        if line:
            if c=='\n': line=False
        elif block:
            if n=='*/': block=False; i+=1
        elif quote:
            if c=='\\': i+=1
            elif c==quote: quote=None
        elif n=='//': line=True; i+=1
        elif n=='/*': block=True; i+=1
        elif c in ('"',"'"): quote=c
        elif c=='{': depth+=1
        elif c=='}':
            depth-=1
            if depth==0: return text[start:i+1]
        i+=1
    raise ValueError('unclosed Objective-C method')

def replacements():
    xm=(B/'DYYY.xm').read_text()
    original=re.findall(r'NSRegularExpression \*regex = \[NSRegularExpression regularExpressionWithPattern:@"(?:\\.|[^"\\])*" options:0 error:(?:&error|nil)\];',xm)
    if len(original)!=3: raise ValueError('baseline must contain exactly three repeated compiler sites')
    purposes=('DYYYRegularExpressionCommentTimestampWithSuffix','DYYYRegularExpressionCommentTimestamp','DYYYRegularExpressionHashtag')
    fresh=[f'NSRegularExpression *regex = [DYYYUtils fixedRegularExpressionForPurpose:{p} error:'+('&error' if i<2 else 'nil')+'];' for i,p in enumerate(purposes)]
    return list(zip(original,fresh))

class SourceContract(unittest.TestCase):
    def setUp(self):
        self.h=(S/'DYYYUtils.h').read_text(); self.m=(S/'DYYYUtils.m').read_text(); self.xm=(S/'DYYY.xm').read_text()
    def body(self):
        self.assertIn(METHOD_START,self.m,'new helper missing')
        return method(self.m)
    def test_baseline_git_blobs_and_modes(self):
        tree=json.loads((D/'evidence/baseline-recovery/dyyy-tree.json').read_text())
        self.assertEqual(len(tree['tree']),83)
        for ent in tree['tree']:
            p=B/ent['path']; data=p.read_bytes()
            self.assertEqual(hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest(),ent['sha'],p.name)
            self.assertEqual(len(data),ent['size'],p.name)
            self.assertEqual(p.stat().st_mode&0o777,0o755 if ent['mode']=='100755' else 0o644,p.name)
    def test_only_five_product_files_changed(self):
        self.assertEqual({p.name for p in S.iterdir()},{p.name for p in B.iterdir()})
        changed={p.name for p in B.iterdir() if p.read_bytes()!=(S/p.name).read_bytes()}
        self.assertEqual(changed,{'DYYY.xm','DYYYUtils.h','DYYYUtils.m','DYYYConstants.h','control'})
        for p in B.iterdir(): self.assertEqual(p.stat().st_mode&0o777,(S/p.name).stat().st_mode&0o777,p.name)
    def test_xm_only_three_calls_replaced_and_gates_unchanged(self):
        inverse=self.xm
        for old,new in replacements():
            self.assertEqual(inverse.count(new),1,new)
            inverse=inverse.replace(new,old)
        self.assertEqual(inverse,(B/'DYYY.xm').read_text(),'all original gates/handlers/playback/effect code must stay byte-identical')
    def test_utils_only_adds_one_method(self):
        body=self.body(); addition='#pragma mark - 固定正则缓存\n\n'+body+'\n\n'
        self.assertEqual(self.m.count(addition),1)
        self.assertEqual(self.m.replace(addition,''),(B/'DYYYUtils.m').read_text())
    def test_header_only_adds_enum_and_one_nullable_interface(self):
        enum=re.search(r'typedef NS_ENUM\(NSUInteger, DYYYRegularExpressionPurpose\) \{.*?\};\n\n',self.h,re.S)
        self.assertIsNotNone(enum)
        pairs=re.findall(r'(DYYYRegularExpression\w+) = (\d+)',enum.group())
        self.assertEqual(pairs,[('DYYYRegularExpressionCommentTimestampWithSuffix','0'),('DYYYRegularExpressionCommentTimestamp','1'),('DYYYRegularExpressionHashtag','2')])
        interface=re.search(r'\n#pragma mark - 固定正则缓存\n\n/\*\*.*?\*/\n\+ \(nullable NSRegularExpression \*\)fixedRegularExpressionForPurpose:.*?;\n',self.h,re.S)
        self.assertIsNotNone(interface)
        self.assertIn('NSError * _Nullable __autoreleasing * _Nullable',interface.group())
        inverse=self.h.replace(enum.group(),'').replace(interface.group(),'')
        self.assertEqual(inverse,(B/'DYYYUtils.h').read_text())
    def test_fixed_patterns_are_exact_baseline_patterns(self):
        body=self.body(); pats=re.findall(r'pattern = (@"(?:\\.|[^"\\])*");',body)
        originals=[re.search(r'regularExpressionWithPattern:(@"(?:\\.|[^"\\])*")',old).group(1) for old,_ in replacements()]
        self.assertEqual(pats,originals)
        self.assertRegex(body,r'default:\s*return nil;')
        self.assertEqual(body.count('case DYYYRegularExpression'),3)
    def test_cache_is_threadsafe_bounded_and_dispatch_once_initialized(self):
        body=self.body()
        self.assertIn('static NSCache<NSString *, NSRegularExpression *> *cache = nil;',body)
        self.assertIn('dispatch_once(&onceToken, ^{',body)
        self.assertIn('cache.countLimit = 3;',body)
        self.assertIn('[cache objectForKey:pattern]',body)
        self.assertIn('[cache setObject:expression forKey:pattern]',body)
        self.assertNotIn('NSMutableDictionary',body)
    def test_success_hit_short_circuits_before_compiler(self):
        body=self.body(); hit=re.search(r'if \(expression\) \{\s*return expression;\s*\}',body)
        self.assertIsNotNone(hit)
        self.assertLess(hit.end(),body.index('[NSRegularExpression regularExpressionWithPattern:'))
    def test_compile_options_error_and_failure_no_cache(self):
        body=self.body()
        self.assertIn('expression = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:error];',body)
        self.assertRegex(body,r'if \(expression\) \{\s*\[cache setObject:expression forKey:pattern\];\s*\}')
        self.assertEqual(body.count('regularExpressionWithPattern:'),1)
        self.assertTrue(body.endswith('return expression;\n}'))
    def test_no_new_async_work_preferences_or_global_hook(self):
        body=self.body()
        for token in ('dispatch_async','NSTimer','NSUserDefaults','NSNotification','%hook','method_exchangeImplementations','objc_setAssociatedObject'):
            self.assertNotIn(token,body)
        self.assertEqual((B/'DYYYSettings.xm').read_bytes(),(S/'DYYYSettings.xm').read_bytes())
    def test_adjacent_login_regex_already_cached_and_not_changed(self):
        p='DYYYLoginBypassManager.m'; self.assertEqual((B/p).read_bytes(),(S/p).read_bytes())
        data=(S/p).read_text(); self.assertIn('static NSRegularExpression *cloneRegex = nil;',data)
        self.assertIn('dispatch_once',data)
    def test_version_change_is_only_version(self):
        for p in ('DYYYConstants.h','control'):
            current=(S/p).read_bytes()
            self.assertEqual(current.count(b'2.3-1+niubi41.1.2'),1)
            self.assertEqual(current.replace(b'2.3-1+niubi41.1.2',b'2.3-1+niubi41.1.1'),(B/p).read_bytes())
    def test_makefile_reuses_existing_utils_source_and_sdk(self):
        old=(B/'Makefile').read_bytes(); self.assertEqual(old,(S/'Makefile').read_bytes())
        self.assertIn(b'DYYYUtils.m',old); self.assertIn(b'TARGET = iphone:clang:15.5:14.0',old)

    def test_native_fixture_is_exact_preparation_not_runtime_result(self):
        body=self.body(); fixture=(D/'tests/native_regex.m').read_text()
        receipt=json.loads((D/'evidence/NATIVE-PREPARED.json').read_text())
        self.assertEqual(receipt['state'],'PREPARED_NOT_COMPILED_NOT_RUN')
        self.assertEqual(receipt['real_method_sha256'],hashlib.sha256(body.encode()).hexdigest())
        self.assertEqual(fixture.count(body),1)
        self.assertEqual(receipt['fixture_sha256'],hashlib.sha256(fixture.encode()).hexdigest())
        self.assertEqual(len(receipt['native_pass_labels']),6)
        self.assertEqual(receipt['real_method_exact_copies'],1)

if __name__=='__main__': unittest.main(verbosity=2)

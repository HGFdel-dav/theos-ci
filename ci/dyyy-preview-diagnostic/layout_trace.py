"""Test-only layout observer; never part of the injected product."""
import hashlib, re
from itertools import permutations, product, zip_longest

# Separate inputs for the two sibling fixtures, plus all six orders of
# the moving title/caption/button. Exercise the stationary upper overlay
# in all four slots without multiplying equivalent output traces by four.
LABELS=('baseline27','layout-off','layout-on')
def orders():
 for slot,(normal,tall) in enumerate(product(('CB','BC'),('cb','bc'))):
  for triple in permutations('TCB'):
   top=''.join(triple)
   yield normal+'-'+tall+'-'+top[:slot]+'U'+top[slot:]
ORDERS=tuple(orders())

# The fake state owns a forwarding adapter, NOT a new strong set of roots.
# The real Foundation weak table (GNU: its existing stand-in) still owns
# membership. Only its allObjects snapshot is permuted. The ordering keys
# come from fixture identity, never from coordinates, output or enumeration.
ROOTS=r'''
static const char *d28Order="CB-cb-UTCB";
static unsigned d28NextView;
@interface D28RootInput : NSObject { @public NSHashTable *members; }
@end
@implementation D28RootInput
- (NSUInteger)count{return members.count;}
- (void)addObject:(id)obj{[members addObject:obj];}
- (void)removeObject:(id)obj{[members removeObject:obj];}
- (NSArray *)allObjects{
 NSArray *snapshot=members.allObjects;
 if(snapshot.count<2)return snapshot;
 if(snapshot.count!=2 && snapshot.count!=4){fprintf(stderr,"D28 unexpected roots\n");abort();}
 const char *plan=d28Order;
 if(snapshot.count==4)plan+=6;
 else for(UIView *v in snapshot)if(v->_d28Role=='c'||v->_d28Role=='b'){plan+=3;break;}
 ReplayList *result=ReplayCollection();
 char roles[5]={0};
 for(NSUInteger i=0;i<snapshot.count;i++){
  for(UIView *v in snapshot)if(v->_d28Role==plan[i]){
   if(roles[i]){fprintf(stderr,"D28 duplicate fixture role\n");abort();}
   [result addObject:v];roles[i]=v->_d28Role;
  }
  if(!roles[i]){fprintf(stderr,"D28 missing fixture role %c\n",plan[i]);abort();}
 }
 fprintf(stderr,"D28_INPUT %s\n",roles);
 return result;
}
@end
'''
ACCESSORS=r'''
// Only the generated host state is adapted; keep the extracted methods intact.
- (void)setPreviewRoots:(NSHashTable *)table{
 if(!table){_previewRoots=nil;return;}
 D28RootInput *input=[D28RootInput new];input->members=table;_previewRoots=input;
}
- (NSHashTable *)previewRoots{return (id)_previewRoots;}
'''

def order_inputs(text):
 # Independent, process-local view IDs (no object addresses). Preserve the
 # legacy digest verbatim; also record every identity, argument and CHECK.
 marker='@interface UIView:NSObject {'
 text=once(text,marker,marker+'\n @public unsigned _d28ID; char _d28Role;')
 marker='@implementation UIView\n'
 text=once(text,marker,marker+'+ (instancetype)new{UIView *v=[super new];v->_d28ID=++d28NextView;return (id)v;}\n')
 text=once(text,'D28Hash(line);d28LayoutEvents++;',r'''D28Hash(line);d28LayoutEvents++;
 UIView *v=object;
 fprintf(stderr,"D28_STEP %u:%c %s",v->_d28ID,v->_d28Role?v->_d28Role:'-',line);''')
 text=once(text,'D28Hash(line);d28Assertions++;',r'''D28Hash(line);d28Assertions++;
 fprintf(stderr,"D28_STEP 0:- %s",line);''')
 marker='@interface DYYYFullscreenPlayerState:NSObject {'
 text=once(text,marker,ROOTS+'\n'+marker)
 text=once(text,'NSHashTable * _previewRoots;','D28RootInput * _previewRoots;')
 text=once(text,'@synthesize previewRoots=_previewRoots;',ACCESSORS)
 for anchor,tag in [('f.stack=[IESLiveStackView new];',"f.stack->_d28Role=h==926?'b':'B';"),
                    ('f.inner=[AWEElementStackView new];',"f.inner->_d28Role=h==926?'c':'C';"),
                    ('ReplayPreviewCallback(upper);ReplayPreviewCallback(title);',None)]:
  text=once(text,anchor,anchor+tag if tag else "upper->_d28Role='U';title->_d28Role='T';"+anchor)
 entry='int main(void){'
 text=once(text,entry,'int main(int argc,char **argv){\n'+
           ' if(argc==2 && strlen(argv[1])==10)d28Order=argv[1];else if(argc!=1)return 2;\n'+
           ' fprintf(stderr,"D28_ORDER %s\\n",d28Order);\n')
 return text

def once(text,old,new):
 if text.count(old)!=1:raise ValueError('non-unique replay anchor: '+old[:90])
 return text.replace(old,new,1)

OBSERVER=r'''
// Capture actual fake-UIKit setter arguments; no object addresses or UI getters.
#include <inttypes.h>
static uint64_t d28LayoutDigest=UINT64_C(14695981039346656037);
static uint64_t d28LayoutEvents,d28Assertions;
static void D28Hash(const char *s){for(;*s;s++){d28LayoutDigest^=(unsigned char)*s;d28LayoutDigest*=UINT64_C(1099511628211);}}
static void D28Write(const char *kind,id object,double a,double b,double c,double d){
 char line[320];snprintf(line,sizeof(line),"%s %s %.17g %.17g %.17g %.17g\n",kind,class_getName(object_getClass(object)),a,b,c,d);
 D28Hash(line);d28LayoutEvents++;
}
static BOOL D28Assert(BOOL value,const char *label){
 char line[320];snprintf(line,sizeof(line),"check %s %d\n",label,value?1:0);D28Hash(line);d28Assertions++;return value;
}
static void D28PrintLayout(void){fprintf(stderr,"D28_LAYOUT events=%" PRIu64 " assertions=%" PRIu64 " digest=%016" PRIx64 "\n",d28LayoutEvents,d28Assertions,d28LayoutDigest);}
'''

def observe(text):
 # Insert after classes are declared; all wrappers are generated from production.
 marker='@interface DYYYFullscreenCoordinator:NSObject\n'
 text=once(text,marker,OBSERVER+'\n'+marker)
 text=once(text,'- (void)setFrame:(CGRect)r {\n _writes++;','- (void)setFrame:(CGRect)r {\n D28Write("frame",self,r.origin.x,r.origin.y,r.size.width,r.size.height);\n _writes++;')
 text=once(text,'- (void)setCenter:(CGPoint)p {\n previewWrites++;','- (void)setCenter:(CGPoint)p {\n D28Write("preview-center",self,p.x,p.y,0,0);\n previewWrites++;')
 text=once(text,'- (void)setNeedsLayout{_needsLayout++;}','- (void)setNeedsLayout{D28Write("needs-layout",self,0,0,0,0);_needsLayout++;}')
 text=once(text,'- (void)setHidden:(BOOL)v{_hidden=v;}','- (void)setHidden:(BOOL)v{D28Write("hidden",self,v,0,0,0);_hidden=v;}')
 text=once(text,'- (void)setContentOffset:(CGPoint)p animated:(BOOL)animated{_off=p;','- (void)setContentOffset:(CGPoint)p animated:(BOOL)animated{D28Write("offset",self,p.x,p.y,animated,0);_off=p;')
 text=once(text,'#define CHECK(condition,label) do{checks++;if(!(condition))','#define CHECK(condition,label) do{checks++;if(!D28Assert((condition),(label)))')
 text=once(text,'printf("checks=%lu failures=%lu\\n",checks,failures);return failures?1:0;', 'D28PrintLayout();printf("checks=%lu failures=%lu\\n",checks,failures);return failures?1:0;')
 # Forward declaration before support classes whose setters call the observer.
 return '#include <stdint.h>\nstatic void D28Write(const char *,id,double,double,double,double);\n'+text

def parse_layout(text):
 m=re.findall(r'^D28_LAYOUT events=(\d+) assertions=(\d+) digest=([0-9a-f]{16})$',text,re.M)
 if len(m)!=1:raise ValueError('missing/duplicate actual layout digest')
 events,checks,digest=m[0]
 return dict(events=int(events),assertions=int(checks),digest=digest)


def steps(text):
 return [line[9:] for line in text.splitlines() if line.startswith('D28_STEP ')]


def mismatch(expected,actual,order,label):
 """Report first divergence, including repeated actions and trailing changes."""
 for i,(a,b) in enumerate(zip_longest(expected,actual)):
  if a==b:continue
  before=expected[:i]
  count=sum(not x.startswith('0:- check ') for x in before)
  last=next((x[10:] for x in reversed(before) if x.startswith('0:- check ')),'start')
  detail=''
  if a and b and not a.startswith('0:- ') and a.split()[:3]==b.split()[:3]:
   detail=' '.join(f'{axis}={x}->{y}' for axis,x,y in zip(('x','y','w','h'),a.split()[3:],b.split()[3:]) if x!=y)
  elif len(actual)>len(expected):detail='extra step(s)'
  elif len(actual)<len(expected):detail='missing step(s)'
  raise ValueError(f'layout mismatch order={order} baseline27 vs {label} step={i+1} after_writes={count} after_check={last!r} expected={a!r} actual={b!r} {detail}')


def validate_reference(rows,summary,order):
 # Recompute the original FNV over the exact text (the identity prefix is
 # extra evidence). Do this once per identical triplet, not on sorted sets.
 raw=[];writes=checks=0
 for i,row in enumerate(rows,1):
  tag,sep,line=row.partition(' ')
  if tag=='0:-' and line.startswith('check ') and line.endswith(' 1'):checks+=1
  elif re.fullmatch(r'[1-9]\d*:[CBcbTU-]',tag) and len(line.split())==6 and line.split()[0] in ('frame','preview-center','hidden','offset','needs-layout'):writes+=1
  else:raise ValueError(f'invalid step order={order} step={i} {row}')
  raw.append(line+'\n')
 if (writes,checks)!=(514,462):raise ValueError(f'wrong action/check counts order={order}: {writes}/{checks}')
 digest=14695981039346656037
 for byte in ''.join(raw).encode():digest=((digest^byte)*1099511628211)&0xffffffffffffffff
 if summary!=dict(events=writes,assertions=checks,digest=f'{digest:016x}'):
  raise ValueError('action log does not match original digest: '+order)


def check_inputs(output,order,label):
 # Prove which orders were actually supplied, including switch-off/restore.
 normal,tall,four=order.split('-');moving=four.replace('U','')
 expected=[normal]*11+[tall]*11+[four]*2
 lines=output.splitlines();supplied=[];applied=[];current=None
 for s in lines:
  if s.startswith('D28_INPUT '):
   supplied.append(s[10:]);current=[];applied.append(current)
  elif s.startswith('D28_STEP 0:- check '):current=None
  elif current is not None and s.startswith('D28_STEP ') and ' preview-center ' in s:
   current.append(s.split()[1].split(':')[-1])
 if [s for s in lines if s.startswith('D28_ORDER ')]!=['D28_ORDER '+order] or supplied!=expected:
  raise ValueError(f'wrong fixture input order={order} {label} observed={supplied}')
 def cycle(pair):return [pair]+['']*8+[pair,pair]
 applied=[''.join(g) for g in applied]
 if applied!=cycle(normal)+cycle(tall)+[moving,moving]:
  raise ValueError(f'missing ordered move/restore order={order} {label} observed={applied}')
 if [s for s in lines if s.startswith('checks=')]!=['checks=462 failures=0']:
  raise ValueError(f'old checks missing order={order} {label}')
 capture=[s for s in lines if s.startswith('D28_CAPTURE ')]
 records=[s for s in lines if s.startswith('D28_RECORD ')]
 if label=='layout-on':
  if len(records)!=32 or capture!=['D28_CAPTURE records=32 errors=0 pending=0 batches=24']:
   raise ValueError('ON capture missing or out of bounds: '+order)
 elif records or capture!=(['D28_CAPTURE records=0 errors=0 pending=0 batches=0'] if label=='layout-off' else []):
  raise ValueError('unexpected capture: '+label+' '+order)


def compare(order,outputs):
 if order not in ORDERS or len(outputs)!=3:raise ValueError('incomplete comparison')
 rows=steps(outputs[0])
 for label,text in zip(LABELS[1:],outputs[1:]):
  other=steps(text)
  if rows!=other:mismatch(rows,other,order,label)
 summary=parse_layout(outputs[0]);validate_reference(rows,summary,order)
 for label,text in zip(LABELS,outputs):
  check_inputs(text,order,label)
  if parse_layout(text)!=summary:raise ValueError(f'layout digest mismatch order={order} {label}')
 return dict(order=order,layout=summary,steps_sha256=hashlib.sha256(('\n'.join(rows)+'\n').encode()).hexdigest())

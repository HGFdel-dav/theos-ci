"""Test-only layout observer; never part of the injected product."""
import re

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

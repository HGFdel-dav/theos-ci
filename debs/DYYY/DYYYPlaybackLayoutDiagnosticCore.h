#ifndef DYYY_PLAYBACK_LAYOUT_DIAGNOSTIC_CORE_H
#define DYYY_PLAYBACK_LAYOUT_DIAGNOSTIC_CORE_H
#include <stdint.h>
#include <string.h>
#include <math.h>
#include <stdio.h>
#include <stdarg.h>
/* Fixed value records only. Never contains object pointers or user text. */
#define D30_CLASS_CAP 80
#define D30_NODE_MAX 8
#define D30_HIT_MAX 3
#define D30_DETAIL_MAX 5
#define D30_SCAN_MAX 32
#define D30_SCAN_DEPTH 4
#define D30_CHILD_MAX 8
#define D30_OWNER_MAX 8
#define D30_VIEW_SLOTS 24
#define D30_WINDOW_SLOTS 8
#define D30_TOTAL_MAX 64
#define D30_ROLE_MAX 24
#define D30_PENDING_MAX 2
#define D30_LINE_CAP 8192
#define D30_INTERVAL 1.0

enum D30Role { D30Interaction=1,D30Progress=2,D30Slider=3,D30PlayerProgress=4,D30MoreFrame=5,D30MoreLayout=6,D30Relation=7 };
enum D30Route { D30Unknown=0,D30NoWindow,D30Yield,D30Remote,D30NativeHandled,D30Recommended,D30Disabled,D30NoParent,D30InvalidParent,D30FallbackFull,D30FallbackInset,D30MoreUnchanged,D30MoreShifted,D30LayoutObserved,D30MoreFullscreenOff,D30MoreCollectionGuard,D30MoreNoParent,D30MoreNoHeight,D30MoreOutsideTolerance,D30MoreInsideTolerance,D30RecommendedNoWindow,D30RecommendedYield,D30RecommendedInvalid,D30RecommendedImageComment,D30RecommendedFullscreenOff,D30RecommendedGuideReady,D30RecommendedFrameChanged,D30RecommendedFrameUnchanged,D30DetailSetFrame,D30DetailSnapshot };
enum D30Native { D30NativeUnknown=0,D30NativeEntered,D30NativeBusy,D30NativeYield,D30NativeInvalid,D30NativeNoBar,D30NativeSelected,D30NativeLegacy,D30NativeDisabled };
enum D30BranchFlag { D30RichContentMatched=1u,D30ChatVersionLegacy=2u,D30ChatVersionModern=4u,D30FrameChanged=8u,D30GuideReached=16u,D30DetailRowReconciled=32u };
enum D30BarRule { D30ActiveHeight=1,D30TabHeight,D30ActiveRect,D30RecommendedRect };
typedef struct { double x,y,w,h; unsigned valid; } D30Rect;
typedef struct {
 char cls[D30_CLASS_CAP+1];
 D30Rect local,bounds,window;
 unsigned present,hidden,alphaKnown,alphaVisible,kind,node,parent,depth,error;
} D30View;
typedef struct { D30View view; unsigned rule,valueKnown;double value; } D30Bar;
typedef struct {
 uint64_t sequence; double mono;
 unsigned role,route,nativeRule,viewID,windowID,source,sourceObserved;
 unsigned ownerCount,ownerTruncated,ownerCycle,sourceError;
 char owners[D30_OWNER_MAX][D30_CLASS_CAP+1];
 D30View before,after,parent;
 D30Rect proposal,outgoing;
 D30Bar bars[3]; unsigned barCount,barOverflow;
 D30View nodes[D30_NODE_MAX]; unsigned nodeCount,scanned,scanTruncated,scanCycle,scanError,anchorPresent;
 unsigned windowChanged,readError;
 D30View hits[D30_HIT_MAX]; unsigned hitCount;
 unsigned detailPresent; double detailVal[D30_DETAIL_MAX];
 unsigned sliderKnown,entryKnown,geometryOnly;
 unsigned sliderPresent,sliderIsView,frameChanged,guideReached;
 unsigned branchFlags;
 char sliderClass[D30_CLASS_CAP+1];
} D30Record;
typedef struct { unsigned total,roles[8],pending; } D30Budget;
static inline int D30Reserve(D30Budget *b,unsigned role) {
 if (role<1 || role>7 || b->total>=D30_TOTAL_MAX || b->roles[role]>=D30_ROLE_MAX) return 0;
 unsigned old=__atomic_fetch_add(&b->pending,1,__ATOMIC_RELAXED);
 if (old>=D30_PENDING_MAX) {__atomic_fetch_sub(&b->pending,1,__ATOMIC_RELAXED);return 0;}
 b->total++;b->roles[role]++;return 1;
}
static inline void D30Release(D30Budget *b) { __atomic_fetch_sub(&b->pending,1,__ATOMIC_RELAXED); }
static inline D30Rect D30MakeRect(double x,double y,double w,double h) {
 D30Rect r;memset(&r,0,sizeof(r));
 if (isfinite(x)&&isfinite(y)&&isfinite(w)&&isfinite(h)&&fabs(x)<=1e7&&fabs(y)<=1e7&&w>=0&&h>=0&&w<=1e7&&h<=1e7) {
  r.x=x;r.y=y;r.w=w;r.h=h;r.valid=1;
 }return r;
}
static inline void D30Class(char *out,const char *s) {
 unsigned i=0;
 for (;s&&s[i]&&i<D30_CLASS_CAP;i++) {
  unsigned char c=(unsigned char)s[i];
  out[i]=((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='_'||c=='.'||c=='$')?(char)c:'_';
 }out[i]=0;
}
typedef struct { char *p;size_t cap,used;int failed; } D30Writer;
static inline void D30Append(D30Writer *w,const char *format,...) {
 if (w->failed || w->used>=w->cap) {w->failed=1;return;}
 va_list a;va_start(a,format);int n=vsnprintf(w->p+w->used,w->cap-w->used,format,a);va_end(a);
 if (n<0 || (size_t)n>=w->cap-w->used) {w->failed=1;return;}w->used+=(size_t)n;
}
static inline void D30PrintRect(D30Writer *w,D30Rect r) {
 if (!r.valid) D30Append(w,"?");else D30Append(w,"%.2f,%.2f,%.2f,%.2f",r.x,r.y,r.w,r.h);
}
static inline void D30PrintView(D30Writer *w,const D30View *v) {
 D30Append(w,"{%s,p%u,h%u,a%u/%u,k%u,n%u/%u,d%u,e%u,l=",v->cls,v->present,v->hidden,v->alphaKnown,v->alphaVisible,v->kind,v->node,v->parent,v->depth,v->error);
 D30PrintRect(w,v->local);D30Append(w,";b=");D30PrintRect(w,v->bounds);D30Append(w,";w=");D30PrintRect(w,v->window);D30Append(w,"}");
}
static inline size_t D30Format(const D30Record *r,char *out,size_t cap) {
 if (!out||!cap) return 0;
 D30Writer w={out,cap,0,0};out[0]=0;
 D30Append(&w,"[DYYYPlaybackLayout] v=41.1.32 seq=%llu mono=%.3f role=%u route=%u native=%u view=%u win=%u src=%u/%u owners=",(unsigned long long)r->sequence,r->mono,r->role,r->route,r->nativeRule,r->viewID,r->windowID,r->source,r->sourceObserved);
 for (unsigned i=0;i<r->ownerCount&&i<D30_OWNER_MAX;i++) D30Append(&w,"%s%s",i?">":"",r->owners[i]);
 D30Append(&w," ownerFlags=%u/%u/%u before=",r->ownerTruncated,r->ownerCycle,r->sourceError);D30PrintView(&w,&r->before);
 D30Append(&w," after=");D30PrintView(&w,&r->after);D30Append(&w," parent=");D30PrintView(&w,&r->parent);
 D30Append(&w," proposal=");D30PrintRect(&w,r->proposal);D30Append(&w," outgoing=");D30PrintRect(&w,r->outgoing);
 D30Append(&w," bars=%u/%u",r->barCount,r->barOverflow);
 for(unsigned i=0;i<r->barCount&&i<3;i++){D30Append(&w," bar%u(rule%u,value=",i,r->bars[i].rule);if(r->bars[i].valueKnown)D30Append(&w,"%.2f",r->bars[i].value);else D30Append(&w,"?");D30Append(&w,")=");D30PrintView(&w,&r->bars[i].view);}
 D30Append(&w," nodes=%u scanned=%u scanFlags=%u/%u/%u anchor=%u winChanged=%u readError=%u sliderClass=%u moreViewClass=%u geometryOnly=%u;candidate-links=unverified",r->nodeCount,r->scanned,r->scanTruncated,r->scanCycle,r->scanError,r->anchorPresent,r->windowChanged,r->readError,r->sliderKnown,r->entryKnown,r->geometryOnly);
 for(unsigned i=0;i<r->nodeCount&&i<D30_NODE_MAX;i++){D30Append(&w," candidate%u=",i);D30PrintView(&w,&r->nodes[i]);}
 D30Append(&w," bounded=");
 if(!r->anchorPresent)D30Append(&w,"root-unresolved");
 else if(r->scanTruncated||r->scanCycle||r->scanError)D30Append(&w,"partial-unknown");
 else if(r->nodeCount)D30Append(&w,"candidates-unverified");
 else D30Append(&w,"no-candidate-in-bound");
 D30Append(&w," sliderState=%u/%u/%s changed=%u guideReached=%u flags=%u",r->sliderPresent,r->sliderIsView,r->sliderClass[0]?r->sliderClass:"unknown",r->frameChanged,r->guideReached,r->branchFlags);
 if(r->hitCount){D30Append(&w," hits=%u",r->hitCount);for(unsigned i=0;i<r->hitCount&&i<D30_HIT_MAX;i++){D30Append(&w," hit%u=",i);D30PrintView(&w,&r->hits[i]);}}
 if(r->detailPresent){D30Append(&w," detail=%u",r->detailPresent);for(unsigned i=0;i<D30_DETAIL_MAX;i++)D30Append(&w," %.2f",r->detailVal[i]);}
 if(w.failed){out[0]=0;return 0;}return w.used;
}
#endif

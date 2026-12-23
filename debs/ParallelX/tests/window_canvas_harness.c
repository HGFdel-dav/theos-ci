#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include "PXWindowCanvasPolicy.h"
static unsigned checks;
#define CHECK(x) do {checks++;if(!(x)){fprintf(stderr,"FAIL:%d %s\n",__LINE__,#x);return 1;}}while(0)
static PXWMCanvasRepairGate ready(void) {
 return (PXWMCanvasRepairGate){.ready=true,.sameObjects=true,.normalSpace=true,
 .directChild=true,.canvasIdentity=true,.frameAtTarget=true};
}
int main(void) {
 PXWMRect dock={0,0,56,121.18974358974359},normal={0,0,312,675.2};
 CHECK(PXWMCanvasWasDockScaled(normal,dock,dock));
 CHECK(!PXWMCanvasWasDockScaled(normal,(PXWMRect){0,0,312,420},(PXWMRect){0,0,312,420}));
 CHECK(!PXWMCanvasWasDockScaled(normal,(PXWMRect){0,0,120,260},(PXWMRect){0,0,120,260}));
 CHECK(!PXWMCanvasWasDockScaled(normal,dock,(PXWMRect){3,0,56,121.18974358974359}));
 // Independent truth table: idle and live move may lay out; pending always wins,
 // including the retained continuityMove anchor during an animation after release.
 const bool expectedLayout[8]={true,true,false,true,false,false,false,false};
 for(unsigned i=0;i<8;i++) {
  CHECK(PXWMContentSyncMayLayout(i&4,i&2,i&1)==expectedLayout[i]);
 }
 // Preserve aspect and centre when the second window uses a different ratio.
 PXWMRect screen={0,0,390,844},nativeFrame={66,84.4,312,675.2},fit;
 PXWMGeometry saved={{40,60,160,320},screen};
 CHECK(PXWMRestore(saved,screen,nativeFrame,&fit));
 CHECK(fabs(fit.width-147.86729857819904)<1e-6 && fabs(fit.height-320)<1e-6);
 CHECK(fabs(fit.x+fit.width/2-120)<1e-6 && fabs(fit.y-60)<1e-6);
 CHECK(PXWMRestore(saved,screen,(PXWMRect){66,84.4,312,624},&fit));
 CHECK(PXWMRectNear(fit,saved.frame,1e-6));
 PXWMRect card={0,0,307.0805687203791,664.5538461538462};
 PXWMRect small={0,0,56,121},out={0},content={0},expected={0};double scale=0;
 PXWMCanvasRepairGate g=ready();
 CHECK(PXWMContentFit(small,390,844,&content,&scale));expected=content;
 CHECK(content.width<56 && fabs(content.height-121)<1e-9);
 CHECK(PXWMRectNear(content,expected,1));
 CHECK(!PXWMRestoredContentMatches(true,false,true,content,expected));
 CHECK(!PXWMCanvasGeometryMatches(card,small,small));
 CHECK(PXWMCanvasRepairTarget(g,card,small,small,&out));
 CHECK(PXWMRectNear(out,card,0));
 CHECK(PXWMCanvasGeometryMatches(card,out,out));
 CHECK(!PXWMCanvasRepairTarget(g,card,out,out,&small));
 CHECK(PXWMContentFit(card,390,844,&expected,&scale));
 CHECK(expected.width>306 && expected.height>664);
 CHECK(!PXWMRestoredContentMatches(true,true,true,content,expected));
 content=expected;CHECK(PXWMRestoredContentMatches(true,true,true,content,expected));
 for(unsigned bits=0;bits<8;bits++)
  CHECK(PXWMRestoredContentMatches(bits&1,bits&2,bits&4,content,expected)==(bits==7));
 small=(PXWMRect){0,0,56,121};
 for(unsigned i=0;i<10;i++) {
  g=ready();
  switch(i) {
   case 0:g.ready=false;break;case 1:g.sameObjects=false;break;
   case 2:g.normalSpace=false;break;case 3:g.nativeExpansion=true;break;
   case 4:g.deferred=true;break;case 5:g.interacting=true;break;
   case 6:g.savePending=true;break;case 7:g.directChild=false;break;
   case 8:g.canvasIdentity=false;break;case 9:g.frameAtTarget=false;break;
  }
  out=(PXWMRect){1,2,3,4};
  CHECK(!PXWMCanvasRepairTarget(g,card,small,small,&out));
  CHECK(out.x==1 && out.y==2 && out.width==3 && out.height==4);
 }
 g=ready(); CHECK(!PXWMCanvasRepairTarget(g,card,small,small,NULL));
 const double bad[]={NAN,INFINITY,-INFINITY,-1,0};
 for(unsigned i=0;i<5;i++) for(unsigned field=0;field<6;field++) {
  PXWMRect cb=card,b=small,f=small;
  switch(field) {
   case 0:cb.width=bad[i];break;case 1:cb.height=bad[i];break;
   case 2:b.width=bad[i];break;case 3:b.height=bad[i];break;
   case 4:f.width=bad[i];break;case 5:f.height=bad[i];break;
  }
  CHECK(!PXWMCanvasRepairTarget(g,cb,b,f,&out));
 }
 CHECK(!PXWMCanvasRepairTarget(g,(PXWMRect){0,0,56,121},small,small,&out));
 CHECK(!PXWMCanvasRepairTarget(g,(PXWMRect){0,0,56,250},(PXWMRect){0,0,20,100},(PXWMRect){0,0,20,100},&out));
 CHECK(!PXWMCanvasRepairTarget(g,(PXWMRect){0,0,250,56},(PXWMRect){0,0,100,20},(PXWMRect){0,0,100,20},&out));
 CHECK(!PXWMCanvasRepairTarget(g,card,(PXWMRect){3,4,56,121},small,&out));
 CHECK(!PXWMCanvasRepairTarget(g,card,small,(PXWMRect){5,7,56,121},&out));
 CHECK(!PXWMCanvasGeometryMatches(card,(PXWMRect){3,4,card.width,card.height},card));
 CHECK(!PXWMCanvasGeometryMatches(card,card,(PXWMRect){5,7,card.width,card.height}));
 CHECK(!PXWMRestoredContentMatches(true,true,true,(PXWMRect){NAN,0,1,1},expected));
 CHECK(!PXWMRestoredContentMatches(true,true,true,content,(PXWMRect){0,0,0,0}));
 // Two independent outputs: repairing B cannot change A's target or memory.
 PXWMRect a=card,b={0,0,160,320},oa,ob;
 CHECK(PXWMCanvasRepairTarget(g,a,small,small,&oa));
 CHECK(PXWMCanvasRepairTarget(g,b,small,small,&ob));
 CHECK(PXWMRectNear(oa,a,0) && PXWMRectNear(ob,b,0));
 for(unsigned n=0;n<500;n++) {
  PXWMRect c={0,0,64+n*.27,128+n*.43};
  CHECK(PXWMCanvasRepairTarget(g,c,small,small,&out));
  CHECK(PXWMCanvasGeometryMatches(c,out,out));
  CHECK(PXWMContentFit(out,390,844,&expected,&scale));
  CHECK(PXWMRestoredContentMatches(true,true,true,expected,expected));
 }
 printf("CANVAS_POLICY_PASS checks=%u\n",checks);return 0;
}

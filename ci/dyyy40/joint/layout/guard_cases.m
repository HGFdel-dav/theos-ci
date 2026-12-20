// Synthetic guard cases for nested-parent rejection, guide coordination,
// outer handoff, detach/cleanup, and non-preview isolation.
static void LPGuards(void){
 // 1. Unregistered separate guide/rows triggered only through outer rejected shell.
 for(int kind=0;kind<7;kind++){
  PreviewCard p=LPCard(kind,YES,YES,844,83);CGFloat base=PBottom(p.bottom);
  ReplayPreviewCallback(p.shell);Drain();
  CHECK(LPAligned(p,761)&&!p.shell->previewWrites&&p.entry->previewWrites==1&&p.rows->previewWrites==1,"outer-only callback discovers nested stacks");
  [DYYYFullscreenCoordinator leaveFeedPreview:p.shell];Drain();
  CHECK(LPAligned(p,base)&&!Pending(),"leaving outer shell clears and restores displaced children");
  DYYYFullscreenPlayerState *batch=[DYYYFullscreenCoordinator state:p.f.page];
  CHECK(![DYYYFullscreenCoordinator state:p.entry].previewPage&&!batch.previewRoots.count,"leaving outer shell unregisters child stacks");
 }
 // 2. Mid-line spanning foreground without nested safety must remain native.
 PreviewCard c=LPCard(0,NO,NO,844,83);
 LPSet(c.entry,CGRectMake(0,200,390,644));
 LPSet(c.f.button,CGRectMake(106,180,178,40));
 LPSet(c.f.tag,CGRectMake(12,560,46,13));
 LPSet(c.f.label,CGRectMake(12,588,160,16));
 LPSet(c.bottom,CGRectMake(12,618,170,16));
 ReplayPreviewCallback(c.shell);Drain();
 CHECK(!c.shell->previewWrites&&!c.entry->previewWrites&&LPNear(PBottom(c.bottom),834),"midline span stays untouched without breaking");
 // 3. Lower rows with hidden or non-moving entry guide must stay untouched rather than colliding.
 c=LPCard(0,NO,YES,844,83);CGFloat rowBase=PBottom(c.bottom),entryBase=PBottom(c.f.button);
 c.f.button.hidden=YES;
 ReplayPreviewCallback(c.rows);ReplayPreviewCallback(c.entry);Drain();
 CHECK(PBottom(c.bottom)==rowBase&&PBottom(c.f.button)==entryBase&&!LPWrites(c),"missing movable guide keeps rows native");
 c=LPCard(0,NO,YES,844,83);
 PAdd([TTPlayerView2 new],c.entry,c.entry.bounds);
 ReplayPreviewCallback(c.rows);ReplayPreviewCallback(c.entry);Drain();
 CHECK(PBottom(c.bottom)==rowBase&&PBottom(c.f.button)==entryBase&&!LPWrites(c),"blocked guide keeps lower rows from colliding");
 // 4. Outer parent becomes safe later: child offsets settle without double lift.
 c=LPCard(0,NO,YES,844,83);
 ReplayPreviewCallback(c.shell);Drain();
 CHECK(LPAligned(c,761)&&!c.shell->previewWrites&&c.entry->previewWrites==1&&c.rows->previewWrites==1,"initial outer player falls back to children");
 UIView *keep=nil;
 for (UIView *sub in c.shell.subviews) { if (sub!=c.blocker) { keep=sub; break; } }
 if (!keep) { CHECK(NO,"outer handoff requires foreground wrapper"); return; }
 c.shell->_children=ReplayCollection();PAdd(keep,c.shell,keep.frame);
 ReplayPreviewCallback(c.shell);Drain();
 CHECK(LPAligned(c,761)&&c.shell->previewWrites==1,"now-safe outer takes over with no double lift");
 gFS=NO;[DYYYFullscreenCoordinator layoutFeedTable:c.f.table bottomBarHeight:83];Drain();
 CHECK(LPAligned(c,834.4)&&c.shell->previewWrites==2,"outer handoff restores cleanly on switch off");
 // 5. Hostile unrelated UILabel above midline inside shell never gets shifted.
 c=LPCard(3,YES,YES,844,83);CGFloat topY=c.blocker.frame.origin.y;
 ReplayPreviewCallback(c.shell);Drain();
 CHECK(c.blocker.frame.origin.y==topY&&LPAligned(c,761),"top overlay stays anchored while bottom cluster lifts");
 // 6. Non-preview AWEFeed / Detail / LiveAudience controllers remain untouched.
 Feed f=NewFeed();[DYYYFullscreenCoordinator layoutFeedPreview:f.table bottomBarHeight:83];Drain();
 CHECK(!f.table->_writes&&!Pending(),"non-prestream view ignored by preview entrypoint");
}

// SPDX-License-Identifier: MIT
// Explicit maintenance transaction, included inside STPaths implementation after
// source discovery helpers. Never called from ordinary Settings saves.
#ifndef ST_MIGRATION_STAGE_HOOK
#define ST_MIGRATION_STAGE_HOOK(stage) ((void)0)
#endif
@interface STMigrationContext : NSObject
@property(nonatomic) int directory;
@property(nonatomic) int transaction;
@property(nonatomic) unsigned checkpoint;
@property(nonatomic) STBatchState lastState;
@property(nonatomic,copy) NSDictionary *plan;
@property(nonatomic,copy) BOOL (^permit)(void);
@property(nonatomic,copy) BOOL (^cancel)(void);
@property(nonatomic,strong) NSError *failure;
@end
@implementation STMigrationContext
@end
static NSString *STMigrationPhaseName(STBatchState phase) {
    switch(phase) {
        case STBatchPrepared:return @"prepared";case STBatchCapturing:return @"capturing";
        case STBatchCaptured:return @"captured";case STBatchPublishing:return @"publishing";
        case STBatchVerifying:return @"verifying";case STBatchCommitted:return @"committed";
        case STBatchRollingBack:return @"rolling_back";case STBatchRolledBack:return @"rolled_back";
        case STBatchHeld:return @"held";case STBatchCanceled:return @"canceled";
        default:return @"invalid";
    }
}
static BOOL STMigrationFail(STMigrationContext *ctx,int code,NSString *message) {
    ctx.failure=[NSError errorWithDomain:STPathsErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey:message}];return NO;
}
static int STMigrationSlot(STMigrationContext *ctx,NSString *name,BOOL create) {
    if(create&&mkdirat(ctx.transaction,name.fileSystemRepresentation,0700)&&errno!=EEXIST)return -1;
    int fd=openat(ctx.transaction,name.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if(fd<0)return -1;
    if((create&&geteuid()==0&&fchown(fd,stpMobile,stpGroup))||!STCapturePrivateDirectory(fd,stpMobile,NULL)){close(fd);return -1;}
    return fd;
}
static NSData *STMigrationPlist(id object) {
    return [NSPropertyListSerialization dataWithPropertyList:object format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
}
// Create once, sync, read the actual named file back; never discard evidence on
// error. No rename overwrite is needed for immutable plans/checkpoint files.
static BOOL STMigrationRecord(int dir,NSString *name,NSData *data) {
    int fd=openat(dir,name.fileSystemRepresentation,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0)return NO;BOOL ok=YES;
    if((geteuid()==0&&fchown(fd,stpMobile,stpGroup))||fchmod(fd,0600))ok=NO;
    size_t off=0;
    while(ok&&off<data.length) {
        ssize_t n=write(fd,(const char *)data.bytes+off,data.length-off);
        if(n<0&&errno==EINTR)continue;if(n<=0){ok=NO;break;}off+=(size_t)n;
    }
    if(ok&&(fsync(fd)||STCaptureSyncDirectory(dir)))ok=NO;
    close(fd);if(!ok)return NO;
    return [STPathsReadAt(dir,name,NULL,NULL) isEqualToData:data];
}
static BOOL STMigrationMatch(int dir,NSString *name,NSData *bytes,NSData *stamp) {
    struct stat expected,actual;
    if(stamp.length!=sizeof(expected))return NO;[stamp getBytes:&expected length:sizeof(expected)];
    NSData *data=STPathsReadAt(dir,name,&actual,NULL);
    return data&&STPathsCStamp(actual,expected)&&[data isEqualToData:bytes];
}
static BOOL STMigrationMissing(int dir,NSString *name) {
    struct stat info;return fstatat(dir,name.fileSystemRepresentation,&info,AT_SYMLINK_NOFOLLOW)<0&&errno==ENOENT;
}
static int STMigrationSourceDirectory(NSDictionary *row) {
    int fd=open([row[@"directory"] fileSystemRepresentation],O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if(fd<0)return -1;struct stat actual,expected;NSData *bytes=row[@"parentStamp"];
    if(bytes.length!=sizeof(expected)||fstat(fd,&actual)){close(fd);return -1;}
    [bytes getBytes:&expected length:sizeof(expected)];
    if(!STPathsCIdentity(actual,expected)||!S_ISDIR(actual.st_mode)){close(fd);errno=ESTALE;return -1;}
    return fd;
}
static BOOL STMigrationOwnTarget(STMigrationContext *ctx,NSString *leaf) {
    for(NSDictionary *target in ctx.plan[@"targets"])
        if([target[@"leaf"] isEqual:leaf])return STMigrationMatch(ctx.directory,leaf,target[@"bytes"],target[@"stamp"]);
    return NO;
}
static bool STMigrationPermit(void *raw) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;
    struct stat original,current,named;NSData *stamp=ctx.plan[@"currentIdentity"];
    BOOL anchored=fstat(ctx.directory,&current)==0&&stat(stpDirectory.fileSystemRepresentation,&named)==0&&STPathsCIdentity(current,named);
    if(stamp){if(stamp.length!=sizeof(original))anchored=NO;else{[stamp getBytes:&original length:sizeof(original)];anchored=anchored&&STPathsCIdentity(current,original);}}
    BOOL ok=anchored&&ctx.permit&&!ctx.cancel()&&ctx.permit();
    return ok||STMigrationFail(ctx,ECANCELED,@"迁移维护条件已失效或已取消；停止提交并尝试恢复");
}
static bool STMigrationCheckpoint(void *raw,STBatchState state) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;
    NSString *name=[NSString stringWithFormat:@"checkpoint-%08u",++ctx.checkpoint];
    NSDictionary *record=@{@"schema":@1,@"phase":@(state),@"name":STMigrationPhaseName(state),@"planID":ctx.plan[@"planID"]};
    if(!STMigrationRecord(ctx.transaction,name,STMigrationPlist(record)))return STMigrationFail(ctx,errno?:EIO,@"迁移检查点未可靠保存；保留全部事务证据");
    ctx.lastState=state;ST_MIGRATION_STAGE_HOOK(state);return YES;
}
static bool STMigrationVerifySource(void *raw,size_t index);
static bool STMigrationCancel(void *raw) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;
    return !STMigrationPermit(raw)||ctx.cancel();
}
static bool STMigrationCapture(void *raw,size_t index) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;NSDictionary *row=ctx.plan[@"sources"][index];
    int source=STMigrationSourceDirectory(row);if(source<0)return STMigrationFail(ctx,errno,@"旧目录已变化，禁止重新猜测位置");
    NSString *slotName=row[@"slot"];int slot=STMigrationSlot(ctx,slotName,NO);STCaptureResult result;
    if(slot<0&&errno==ENOENT) {
        struct stat expected;[row[@"stamp"] getBytes:&expected length:sizeof(expected)];NSData *bytes=row[@"original"];
        result=STCaptureBegin(source,[row[@"directory"] fileSystemRepresentation],[row[@"sourceLeaf"] UTF8String],expected,bytes.bytes,bytes.length,ctx.transaction,slotName.UTF8String,stpMobile,stpGroup,STMigrationCancel,raw);
    } else if(slot<0)result=STCaptureAnswer(STCaptureInvalid,errno,false);
    else {
        if(STMigrationMatch(slot,@"captured",row[@"original"],row[@"stamp"])&&STMigrationVerifySource(raw,index)) {
            close(slot);close(source);return YES;
        }
        result=STCaptureInspect(slot,source,stpMobile);
        if(result.state==STCaptureSourceIntact&&!STMigrationCancel(raw)) {
            if(STCaptureRenameExclusive(source,[row[@"sourceLeaf"] UTF8String],slot,"captured")||STCaptureSyncDirectory(source)||STCaptureSyncDirectory(slot))result=STCaptureAnswer(STCaptureHeld,errno,false);
            else result=STCaptureInspect(slot,source,stpMobile);
        }
        close(slot);
    }
    close(source);
    return result.state==STCaptureVerified||STMigrationFail(ctx,result.error?:EIO,@"捕获的实际文件不符合计划或独占移名失败；保留原件与证据");
}
static bool STMigrationVerifySource(void *raw,size_t index) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;NSDictionary *row=ctx.plan[@"sources"][index];
    int source=STMigrationSourceDirectory(row),slot=STMigrationSlot(ctx,row[@"slot"],NO);
    BOOL ok=source>=0&&slot>=0&&STMigrationMatch(slot,@"captured",row[@"original"],row[@"stamp"]);
    if(ok&&!STMigrationMissing(source,row[@"sourceLeaf"])) {
        // Only the output belonging to this transaction may reuse an original
        // CURRENT plist name. Recreated legacy JSON/domain names always conflict.
        ok=[row[@"current"] boolValue]&&STMigrationOwnTarget(ctx,row[@"sourceLeaf"]);
    }
    if(slot>=0)close(slot);if(source>=0)close(source);
    return ok||STMigrationFail(ctx,EAGAIN,@"旧写入方仍在改写或旧名已重建；不能宣称迁移成功");
}
static bool STMigrationPublish(void *raw,size_t index) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;NSDictionary *target=ctx.plan[@"targets"][index];
    if(STMigrationMatch(ctx.directory,target[@"leaf"],target[@"bytes"],target[@"stamp"]))return YES;
    int slot=STMigrationSlot(ctx,target[@"slot"],NO);BOOL ok=slot>=0&&STMigrationMatch(slot,@"snapshot",target[@"bytes"],target[@"stamp"]);
    if(ok)ok=STCaptureRenameExclusive(slot,"snapshot",ctx.directory,[target[@"leaf"] UTF8String])==0&&STCaptureSyncDirectory(slot)==0&&STCaptureSyncDirectory(ctx.directory)==0;
    if(slot>=0)close(slot);
    return ok||STMigrationFail(ctx,errno?:EAGAIN,@"目标名已被占用或目标发布失败，绝不覆盖外部新文件");
}
static bool STMigrationVerifyTarget(void *raw,size_t index) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;NSDictionary *row=ctx.plan[@"targets"][index];
    return STMigrationMatch(ctx.directory,row[@"leaf"],row[@"bytes"],row[@"stamp"])||STMigrationFail(ctx,EIO,@"迁入后的目标文件读回不符");
}
static bool STMigrationRetract(void *raw,size_t index) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;NSDictionary *row=ctx.plan[@"targets"][index];
    int slot=STMigrationSlot(ctx,row[@"slot"],NO);if(slot<0)return STMigrationFail(ctx,errno,@"目标准备证据缺失，不能猜测回退");
    BOOL prepared=STMigrationMatch(slot,@"snapshot",row[@"bytes"],row[@"stamp"]);
    BOOL missing=STMigrationMissing(ctx.directory,row[@"leaf"]);
    BOOL ok=prepared&&(missing||!STMigrationMatch(ctx.directory,row[@"leaf"],row[@"bytes"],row[@"stamp"]));
    if(!prepared&&STMigrationMatch(ctx.directory,row[@"leaf"],row[@"bytes"],row[@"stamp"])) {
        ok=STCaptureRenameExclusive(ctx.directory,[row[@"leaf"] UTF8String],slot,"snapshot")==0&&
            STCaptureSyncDirectory(ctx.directory)==0&&STCaptureSyncDirectory(slot)==0&&
            STMigrationMatch(slot,@"snapshot",row[@"bytes"],row[@"stamp"]);
    }
    // If a prepared target is still present, this output was never published;
    // an unrelated target name belongs to a source or external writer, not us.
    close(slot);return ok||STMigrationFail(ctx,EEXIST,@"无法只撤回本事务发布的目标，保留现场");
}
static bool STMigrationRestoreSource(void *raw,size_t index) {
    STMigrationContext *ctx=(__bridge STMigrationContext *)raw;NSDictionary *row=ctx.plan[@"sources"][index];
    int source=STMigrationSourceDirectory(row);if(source<0)return STMigrationFail(ctx,errno,@"原目录身份不符，无法恢复");
    int slot=STMigrationSlot(ctx,row[@"slot"],NO);BOOL ok=NO;
    if(slot<0&&errno==ENOENT)ok=STMigrationMatch(source,row[@"sourceLeaf"],row[@"original"],row[@"stamp"]);
    else if(slot>=0) {
        // Restore uses the retained plan bytes as authority, even if capture
        // stopped before writing its own intent. Never overwrite a new name.
        if(STMigrationMissing(slot,@"captured"))ok=STMigrationMatch(source,row[@"sourceLeaf"],row[@"original"],row[@"stamp"]);
        else if(STMigrationMatch(slot,@"captured",row[@"original"],row[@"stamp"])) {
            ok=STCaptureRenameExclusive(slot,"captured",source,[row[@"sourceLeaf"] UTF8String])==0&&
                STCaptureSyncDirectory(slot)==0&&STCaptureSyncDirectory(source)==0&&
                STMigrationMatch(source,row[@"sourceLeaf"],row[@"original"],row[@"stamp"]);
        }
        close(slot);
    }
    close(source);return ok||STMigrationFail(ctx,EAGAIN,@"恢复与新文件冲突或旧fd已改写，原件保留在隐根事务目录");
}
static STBatchOps STMigrationCallbacks(void) {
    STBatchOps ops={STMigrationPermit,STMigrationCheckpoint,STMigrationCapture,STMigrationVerifySource,
        STMigrationPublish,STMigrationVerifyTarget,STMigrationRetract,STMigrationRestoreSource};return ops;
}
static NSString *STMigrationTargetSlot(NSUInteger index) {return [NSString stringWithFormat:@"target-%08lu",(unsigned long)index];}
static NSString *STMigrationSourceSlot(NSUInteger index) {return [NSString stringWithFormat:@"capture-%016llx",(unsigned long long)index+1];}
// All source bytes and target selection are fixed BEFORE the first capture.
// The plan itself is immutable and bounded by the per-file limit.
static NSDictionary *STMigrationBuildPlan(STMigrationContext *ctx,NSArray *directories) {
    NSMutableArray *all=[NSMutableArray array];NSMutableDictionary *byLeaf=[NSMutableDictionary dictionary];
    NSMutableSet *identities=[NSMutableSet set];
    for(NSString *leaf in STPathsLeaves()) {
        NSError *collectError=nil;
        NSArray *found=STPathsCollect(leaf,NO,directories,ctx.directory,&collectError);
        if(!found){ctx.failure=collectError;return nil;}
        NSMutableArray *group=[found mutableCopy];
        if([leaf isEqual:ST_SETTINGS_LEAF]) {
            NSArray *domain=STPathsCollect(leaf,YES,directories,ctx.directory,&collectError);
            if(!domain){ctx.failure=collectError;return nil;}[group addObjectsFromArray:domain];
        }
        for(STPathsSource *source in group) {
            NSString *key=[NSString stringWithFormat:@"%llu:%llu",(unsigned long long)source->fileInfo.st_dev,(unsigned long long)source->fileInfo.st_ino];
            if([identities containsObject:key])continue;[identities addObject:key];[all addObject:source];
        }
        if(group.count)byLeaf[leaf]=group;
    }
    if(all.count==0||all.count>32){STMigrationFail(ctx,EINVAL,@"迁移源为空或超过32项；未移动任何文件");return nil;}
    struct stat current;if(fstat(ctx.directory,&current))return nil;
    NSMutableArray *sources=[NSMutableArray array],*targets=[NSMutableArray array];BOOL legacy=NO;NSUInteger totalBytes=0;
    for(STPathsSource *source in all) {
        if(source->originalData.length>ST_PATHS_MAX_BYTES/4-totalBytes) {
            STMigrationFail(ctx,EFBIG,@"迁移原字节合计超过1MiB保守上限；未移动任何源");return nil;
        }
        totalBytes+=source->originalData.length;
        if(source->fileInfo.st_dev!=current.st_dev){STMigrationFail(ctx,EXDEV,@"旧文件与当前隐根跨卷，不能安全捕获");return nil;}
        if(!source->current)legacy=YES;
        if([source->leaf isEqual:ST_BACKUP_LEAF]) {
            NSDictionary *record=STPathsDecode(source->data,source->leaf,NULL);
            if([record[@"schema"] intValue]==3){STMigrationFail(ctx,EBUSY,@"存在未关闭的参数事务，必须先保留并处理，迁移不可覆盖");return nil;}
        }
        [sources addObject:@{@"directory":source->directory,@"sourceLeaf":source->sourceLeaf,@"leaf":source->leaf,
            @"original":source->originalData,@"stamp":[NSData dataWithBytes:&source->fileInfo length:sizeof(struct stat)],
            @"parentStamp":[NSData dataWithBytes:&source->directoryInfo length:sizeof(struct stat)],
            @"slot":STMigrationSourceSlot(sources.count),@"current":source->current?@YES:@NO}];
    }
    if(!legacy){STMigrationFail(ctx,EALREADY,@"只有当前配置，不需要执行旧配置迁移");return nil;}
    for(NSString *leaf in STPathsLeaves()) {
        STPathsSource *winner=STPathsNewest(byLeaf[leaf]?:@[]);if(!winner)continue;
        id value=STPathsDecode(winner->data,leaf,NULL);if(!value)return nil;
        if([leaf isEqual:ST_SETTINGS_LEAF]) {
            NSMutableDictionary *settings=[value mutableCopy];settings[@"tuning_enabled"]=@NO;
            // Explicit targets from an old/new installation are never silently
            // authorized by moving a preference file to a new root.
            [settings removeObjectForKey:@"targets"];value=settings;
        } else if([leaf isEqual:ST_STATUS_LEAF]) {
            value=@{@"state":@"historical_migrated",@"capacityApplied":@NO,@"protectionApplied":@NO,@"prior":value};
        }
        NSData *bytes=STMigrationPlist(value);if(!bytes||!STPathsDecode(bytes,leaf,NULL))return nil;
        NSString *name=STMigrationTargetSlot(targets.count);int slot=STMigrationSlot(ctx,name,YES);
        if(slot<0)return nil;
        BOOL ok=STCaptureWriteSnapshot(slot,bytes.bytes,bytes.length,stpMobile,stpGroup)==0;
        struct stat info;if(ok&&fstatat(slot,"snapshot",&info,AT_SYMLINK_NOFOLLOW))ok=NO;
        close(slot);if(!ok)return nil;
        [targets addObject:@{@"leaf":leaf,@"slot":name,@"bytes":bytes,@"stamp":[NSData dataWithBytes:&info length:sizeof(info)]}];
    }
    return @{@"schema":@1,@"planID":NSUUID.UUID.UUIDString,@"currentDirectory":stpDirectory,
        @"currentIdentity":[NSData dataWithBytes:&current length:sizeof(current)],@"sources":sources,@"targets":targets};
}
// Recompute target meaning from retained source bytes during every resume.
// A structurally valid but modified plan must not silently pick arbitrary new
// capacity/list values or claim a different source was the newest one.
static id STMigrationExpectedValue(NSString *leaf,NSDictionary *source) {
    NSData *bytes=source[@"original"];NSString *name=source[@"sourceLeaf"];
    id value=[name.pathExtension isEqual:@"json"]?
        [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL]:
        [NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:NULL error:NULL];
    if(!value)return nil;
    if([leaf isEqual:ST_SETTINGS_LEAF]) {
        if(![value isKindOfClass:NSDictionary.class])return nil;
        NSMutableDictionary *settings;
        if([source[@"current"] boolValue])settings=[value mutableCopy];
        else {
            settings=[NSMutableDictionary dictionary];
            if(value[@"capacity_mb"])settings[@"capacity_mb"]=value[@"capacity_mb"];
            if(value[@"swap_all_apps"])settings[@"swap_all_apps"]=value[@"swap_all_apps"];
        }
        settings[@"tuning_enabled"]=@NO;[settings removeObjectForKey:@"targets"];value=settings;
    } else if([leaf isEqual:ST_STATUS_LEAF]) {
        if(![value isKindOfClass:NSDictionary.class])return nil;
        value=@{@"state":@"historical_migrated",@"capacityApplied":@NO,@"protectionApplied":@NO,@"prior":value};
    }
    NSData *encoded=STMigrationPlist(value);
    return encoded&&STPathsDecode(encoded,leaf,NULL)?value:nil;
}
static BOOL STMigrationValidPlan(STMigrationContext *ctx,NSArray *approved) {
    NSDictionary *p=ctx.plan;struct stat actual,expected;id sourceRows=p[@"sources"],targetRows=p[@"targets"];
    if(![p isKindOfClass:NSDictionary.class]||![p[@"schema"] isEqual:@1]||
       ![p[@"planID"] isKindOfClass:NSString.class]||[[NSUUID alloc] initWithUUIDString:p[@"planID"]]==nil||
       ![p[@"currentDirectory"] isEqual:stpDirectory]||![p[@"currentIdentity"] isKindOfClass:NSData.class]||
       [p[@"currentIdentity"] length]!=sizeof(expected)||fstat(ctx.directory,&actual))return NO;
    [p[@"currentIdentity"] getBytes:&expected length:sizeof(expected)];
    if(!STPathsCIdentity(actual,expected)||![sourceRows isKindOfClass:NSArray.class]||![targetRows isKindOfClass:NSArray.class]||
       [sourceRows count]==0||[sourceRows count]>32||[targetRows count]==0||[targetRows count]>4)return NO;
    NSMutableSet *identities=[NSMutableSet set],*leaves=[NSMutableSet set];NSUInteger i=0;
    for(id row in sourceRows) {
        if(![row isKindOfClass:NSDictionary.class]||![approved containsObject:row[@"directory"]]||
           ![row[@"sourceLeaf"] isKindOfClass:NSString.class]||!STCaptureLeaf([row[@"sourceLeaf"] UTF8String])||
           ![STPathsLeaves() containsObject:row[@"leaf"]]||![row[@"slot"] isEqual:STMigrationSourceSlot(i++)]||
           ![row[@"original"] isKindOfClass:NSData.class]||[row[@"original"] length]>ST_PATHS_MAX_BYTES||
           ![row[@"stamp"] isKindOfClass:NSData.class]||[row[@"stamp"] length]!=sizeof(struct stat)||
           ![row[@"parentStamp"] isKindOfClass:NSData.class]||[row[@"parentStamp"] length]!=sizeof(struct stat)||
           !STPathsStrictBoolean(row[@"current"]))return NO;
        struct stat stamp,parent;[row[@"stamp"] getBytes:&stamp length:sizeof(stamp)];[row[@"parentStamp"] getBytes:&parent length:sizeof(parent)];
        NSString *identity=[NSString stringWithFormat:@"%llu:%llu",(unsigned long long)stamp.st_dev,(unsigned long long)stamp.st_ino];
        if(!STPathsCRegular(stamp,stpMobile)||stamp.st_size<0||(uint64_t)stamp.st_size!=[row[@"original"] length]||
           stamp.st_dev!=actual.st_dev||!S_ISDIR(parent.st_mode)||[identities containsObject:identity])return NO;
        [identities addObject:identity];
        NSString *legacyJSON=[[row[@"leaf"] stringByDeletingPathExtension] stringByAppendingPathExtension:@"json"];
        if(![row[@"sourceLeaf"] isEqual:row[@"leaf"]]&&![row[@"sourceLeaf"] isEqual:legacyJSON]&&
           !([row[@"leaf"] isEqual:ST_SETTINGS_LEAF]&&[row[@"sourceLeaf"] isEqual:@"dev.pear.swaptune.plist"]))return NO;
        NSData *original=row[@"original"];
        id value=[[row[@"sourceLeaf"] pathExtension] isEqual:@"json"]?
            [NSJSONSerialization JSONObjectWithData:original options:0 error:NULL]:
            [NSPropertyListSerialization propertyListWithData:original options:NSPropertyListImmutable format:NULL error:NULL];
        if(!value)return NO;
        if([row[@"leaf"] isEqual:ST_BACKUP_LEAF]&&[value isKindOfClass:NSDictionary.class]&&[value[@"schema"] intValue]==3)return NO;
        if([row[@"current"] boolValue]&&(!STPathsCIdentity(parent,actual)||![row[@"sourceLeaf"] isEqual:row[@"leaf"]]))return NO;
    }
    i=0;
    for(id row in targetRows) {
        if(![row isKindOfClass:NSDictionary.class]||![STPathsLeaves() containsObject:row[@"leaf"]]||
           [leaves containsObject:row[@"leaf"]]||![row[@"slot"] isEqual:STMigrationTargetSlot(i++)]||
           ![row[@"bytes"] isKindOfClass:NSData.class]||[row[@"bytes"] length]>ST_PATHS_MAX_BYTES||
           ![row[@"stamp"] isKindOfClass:NSData.class]||[row[@"stamp"] length]!=sizeof(struct stat)||
           !STPathsDecode(row[@"bytes"],row[@"leaf"],NULL))return NO;
        struct stat stamp;[row[@"stamp"] getBytes:&stamp length:sizeof(stamp)];
        if(!STPathsCRegular(stamp,stpMobile)||stamp.st_dev!=actual.st_dev||stamp.st_size<0||(uint64_t)stamp.st_size!=[row[@"bytes"] length])return NO;
        NSDictionary *winner=nil;
        for(NSDictionary *source in sourceRows) {
            if(![source[@"leaf"] isEqual:row[@"leaf"]])continue;
            struct stat a,b;[source[@"stamp"] getBytes:&a length:sizeof(a)];
            if(winner)[winner[@"stamp"] getBytes:&b length:sizeof(b)];else memset(&b,0,sizeof(b));
            struct timespec am=STPathsCMtime(a),bm=STPathsCMtime(b);
            if(!winner||am.tv_sec>bm.tv_sec||(am.tv_sec==bm.tv_sec&&am.tv_nsec>bm.tv_nsec)||
               (am.tv_sec==bm.tv_sec&&am.tv_nsec==bm.tv_nsec&&[source[@"current"] boolValue]&&![winner[@"current"] boolValue]))winner=source;
        }
        id value=STPathsDecode(row[@"bytes"],row[@"leaf"],NULL);
        id expected=winner?STMigrationExpectedValue(row[@"leaf"],winner):nil;
        if(!expected||![value isEqual:expected])return NO;
        if([row[@"leaf"] isEqual:ST_SETTINGS_LEAF]&&(!STPathsStrictBoolean(value[@"tuning_enabled"])||[value[@"tuning_enabled"] boolValue]||value[@"targets"]))return NO;
        if([row[@"leaf"] isEqual:ST_STATUS_LEAF]&&(![value[@"state"] isEqual:@"historical_migrated"]||[value[@"capacityApplied"] boolValue]||[value[@"protectionApplied"] boolValue]))return NO;
        if([row[@"leaf"] isEqual:ST_BACKUP_LEAF]&&[value[@"schema"] intValue]==3)return NO;
        [leaves addObject:row[@"leaf"]];
    }
    return YES;
}
static BOOL STMigrationLoad(STMigrationContext *ctx,NSArray *approved) {
    NSData *bytes=STPathsReadAt(ctx.transaction,@"plan.plist",NULL,NULL);
    id plan=bytes?[NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:NULL error:NULL]:nil;
    if(![plan isKindOfClass:NSDictionary.class])return STMigrationFail(ctx,EINVAL,@"完整迁移计划不存在或损坏；不猜测中断状态");
    ctx.plan=plan;if(!STMigrationValidPlan(ctx,approved))return STMigrationFail(ctx,EINVAL,@"迁移计划身份、类型或目标无效；保留现场");
    DIR *listing=fdopendir(dup(ctx.transaction));if(!listing)return NO;
    NSMutableDictionary *checkpoints=[NSMutableDictionary dictionary];struct dirent *entry;BOOL valid=YES;
    while((entry=readdir(listing))) {
        if(strncmp(entry->d_name,"checkpoint-",11))continue;
        NSString *name=[NSString stringWithUTF8String:entry->d_name];
        if(strlen(entry->d_name)!=19){valid=NO;break;}
        unsigned n=0;
        for(unsigned j=11;j<19;j++){char c=entry->d_name[j];if(c<'0'||c>'9'){valid=NO;break;}n=n*10+(unsigned)(c-'0');}
        if(!valid||n==0||n>4096||checkpoints[@(n)]){valid=NO;break;}
        NSData *data=STPathsReadAt(ctx.transaction,name,NULL,NULL);
        id record=data?[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL]:nil;
        if(![record isKindOfClass:NSDictionary.class]||![record[@"schema"] isEqual:@1]||![record[@"planID"] isEqual:ctx.plan[@"planID"]]||
           ![record[@"phase"] isKindOfClass:NSNumber.class]||[record[@"phase"] integerValue]<0||[record[@"phase"] integerValue]>STBatchInvalid||
           ![record[@"name"] isEqual:STMigrationPhaseName([record[@"phase"] integerValue])]){valid=NO;break;}
        checkpoints[@(n)]=record;
    }
    closedir(listing);
    if(!valid)return STMigrationFail(ctx,EINVAL,@"检查点截断或损坏，不能确认提交/回退边界");
    for(NSUInteger n=1;n<=checkpoints.count;n++)if(!checkpoints[@(n)])return STMigrationFail(ctx,EINVAL,@"检查点序列中断，需保留证据人工核查");
    BOOL sealed=NO;
    for(NSUInteger n=1;n<=checkpoints.count;n++) {
        STBatchState state=[checkpoints[@(n)][@"phase"] integerValue];
        if(sealed)return STMigrationFail(ctx,EINVAL,@"最终收据后又出现操作检查点，不能自动恢复");
        if(state==STBatchCommitted)sealed=YES;
    }
    ctx.checkpoint=(unsigned)checkpoints.count;
    ctx.lastState=ctx.checkpoint?[checkpoints[@(ctx.checkpoint)][@"phase"] integerValue]:STBatchPrepared;return YES;
}
static BOOL STMigrationSeal(STMigrationContext *ctx,NSString *phase) {
    NSString *archive=[NSString stringWithFormat:@".dev.pear.swaptune.migration.%@.%@",phase,ctx.plan[@"planID"]];
    struct stat named,opened;BOOL archived=NO;
    if(fstat(ctx.transaction,&opened))return STMigrationFail(ctx,errno,@"事务描述符已失效");
    if(!fstatat(ctx.directory,".dev.pear.swaptune.migration",&named,AT_SYMLINK_NOFOLLOW)) {
        if(!STPathsCIdentity(named,opened)||STCaptureRenameExclusive(ctx.directory,".dev.pear.swaptune.migration",ctx.directory,archive.UTF8String))
            return STMigrationFail(ctx,errno?:EAGAIN,@"事务目录被替换，不能封存");
        archived=YES;
    } else if(errno==ENOENT&&!fstatat(ctx.directory,archive.UTF8String,&named,AT_SYMLINK_NOFOLLOW)&&STPathsCIdentity(named,opened))archived=YES;
    if(!archived||STCaptureSyncDirectory(ctx.directory))return STMigrationFail(ctx,errno?:EIO,@"最终目录封存未确认，收据保留且保存被阻断");
    ST_MIGRATION_STAGE_HOOK(100); // archive name is durable; final seal not yet written
    NSDictionary *seal=@{@"schema":@1,@"planID":ctx.plan[@"planID"],@"phase":phase};
    NSData *prior=STPathsReadAt(ctx.transaction,@"sealed.plist",NULL,NULL);
    if(prior) {
        id actual=[NSPropertyListSerialization propertyListWithData:prior options:NSPropertyListImmutable format:NULL error:NULL];
        return [actual isEqual:seal]||STMigrationFail(ctx,EINVAL,@"封存标记冲突，保留证据");
    }
    return STMigrationRecord(ctx.transaction,@"sealed.plist",STMigrationPlist(seal))||STMigrationFail(ctx,errno?:EIO,@"封存收据未可靠保存，禁止冒迁移完成");
}
BOOL STPathsMaintenanceRuntimeAvailable(void) {
#ifdef ST_PATHS_TESTING
    return YES; // Temporary-directory native test only; absent in product builds.
#else
    return NO; // New multi-file adapter has not passed native/device validation.
#endif
}
NSDictionary *STPathsRunMaintenance(NSString *action,BOOL (^permit)(void),BOOL (^cancel)(void),NSError **error) {
    if(error)*error=nil;
    if(!STPathsMaintenanceRuntimeAvailable()) {
        STPathsFail(error,ENOTSUP,@"新多文件迁移尚未原生验收；本候选不允许实际迁移");
        return @{@"state":@"native_validation_required",@"committed":@NO};
    }
    if(![@[@"apply",@"resume",@"rollback"] containsObject:action]||!permit||!cancel||cancel()||!permit()) {
        STPathsFail(error,EPERM,@"仅限明确停止旧写方后的维护操作；没有自动停止进程");
        return @{@"state":@"maintenance_required",@"committed":@NO};
    }
    int mutation=STPathsMutationLock(error);if(mutation<0)return @{@"state":@"locked",@"committed":@NO};
    int lock=-1,dir=STPathsBeginWrite(&lock,error);
    if(dir<0){close(mutation);return @{@"state":@"locked",@"committed":@NO};}
    STMigrationContext *ctx=[STMigrationContext new];ctx.directory=dir;ctx.transaction=-1;ctx.permit=permit;ctx.cancel=cancel;
    BOOL committed=NO,rolledBack=NO,started=NO,touched=NO;STBatchResult batch={STBatchHeld,0,0,0};
    @try {
        NSError *directoryError=nil;NSArray *approved=STPathsLegacyDirectories(&directoryError);
        if(!approved){ctx.failure=directoryError;return @{@"state":@"scan_failed",@"committed":@NO};}
        BOOL fresh=[action isEqual:@"apply"];
        if(fresh) {
            NSDictionary *inventory=STPathsMigrationInventory(NULL);
            if([inventory[@"complete"] boolValue]&&[inventory[@"state"] isEqual:@"current_only"])
                return @{@"state":@"current_only_no_migration_needed",@"committed":@NO,@"noChangesNeeded":@YES};
        }
        if(fresh) {
            NSArray *unsealed=STPathsUnsealedArchives(dir);
            if(!unsealed||unsealed.count){STMigrationFail(ctx,EBUSY,@"尚有未封存收据；请先resume/rollback，不创建另一迁移");return @{@"state":@"unsealed_preserved",@"committed":@NO};}
        }
        if(fresh&&mkdirat(dir,".dev.pear.swaptune.migration",0700)) {
            STMigrationFail(ctx,errno,@"已有未完成迁移或无法创建私有事务目录，需resume/rollback");return @{@"state":@"pending_preserved",@"committed":@NO};
        }
        touched=fresh;
        ctx.transaction=openat(dir,".dev.pear.swaptune.migration",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        if(ctx.transaction<0&&!fresh&&errno==ENOENT) {
            NSArray *unsealed=STPathsUnsealedArchives(dir);
            if(unsealed.count==1)ctx.transaction=openat(dir,[unsealed[0] fileSystemRepresentation],O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        }
        if(ctx.transaction<0||(fresh&&geteuid()==0&&fchown(ctx.transaction,stpMobile,stpGroup))||!STCapturePrivateDirectory(ctx.transaction,stpMobile,NULL)) {
            STMigrationFail(ctx,errno,@"事务目录所有者或权限无效");return @{@"state":@"unsafe_preserved",@"committed":@NO};
        }
        if(fresh) {
            if(STCaptureSyncDirectory(dir)||!STMigrationPermit((__bridge void *)ctx))return @{@"state":@"maintenance_lost",@"committed":@NO};
            ctx.plan=STMigrationBuildPlan(ctx,approved);
            NSData *bytes=ctx.plan?STMigrationPlist(ctx.plan):nil;
            if(!bytes||bytes.length>ST_PATHS_MAX_BYTES||!STMigrationValidPlan(ctx,approved)||!STMigrationRecord(ctx.transaction,@"plan.plist",bytes)) {
                if(!ctx.failure)STMigrationFail(ctx,errno?:EFBIG,@"迁移完整计划未准备/读回，未移动源文件");
                return @{@"state":@"preparation_failed_preserved",@"committed":@NO};
            }
        } else if(!STMigrationLoad(ctx,approved))return @{@"state":@"unconfirmed_preserved",@"committed":@NO};
        STBatchOps ops=STMigrationCallbacks();size_t count=[ctx.plan[@"sources"] count],targets=[ctx.plan[@"targets"] count];
        started=YES;
        if(!fresh&&ctx.lastState==STBatchCommitted) {
            if([action isEqual:@"rollback"]){STMigrationFail(ctx,EPERM,@"已有提交收据，不能当未提交回退");return @{@"state":@"committed_needs_seal",@"committed":@NO};}
            BOOL verified=STMigrationPermit((__bridge void *)ctx);
            for(size_t n=0;n<targets&&verified;n++)verified=STMigrationVerifyTarget((__bridge void *)ctx,n);
            for(size_t n=0;n<count&&verified;n++)verified=STMigrationVerifySource((__bridge void *)ctx,n);
            if(!verified)return @{@"state":@"committed_conflict_preserved",@"committed":@NO};
            batch.state=STBatchCommitted;
        } else if([action isEqual:@"rollback"]||(!fresh&&(ctx.lastState==STBatchRollingBack||ctx.lastState==STBatchRolledBack))) {
            batch=STBatchRollback(&ops,(__bridge void *)ctx,count,targets);
        } else batch=STBatchExecute(&ops,(__bridge void *)ctx,count,targets);
        if(batch.state==STBatchCommitted)committed=STMigrationSeal(ctx,@"committed");
        else if(batch.state==STBatchRolledBack)rolledBack=STMigrationSeal(ctx,@"rolledback");
        if(committed||rolledBack)stpMigrated=NO; // Re-scan normal stores; do not inherit an earlier cache.
    } @finally {
        if(ctx.transaction>=0)close(ctx.transaction);
        STPathsEndWrite(dir,lock);close(mutation);
        if(error&&ctx.failure)*error=ctx.failure;
        if(touched||started)CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)STPathsSettingsChangedNotification,NULL,NULL,YES);
    }
    NSString *state=committed?@"committed":(rolledBack?@"rolled_back":STMigrationPhaseName(batch.state));
    return @{@"state":state,@"committed":@(committed),@"rolledBack":@(rolledBack),@"started":@(started),
        @"captureAttempts":@(batch.captureAttempts),@"publishAttempts":@(batch.publishAttempts),@"recoveryFailures":@(batch.recoveryFailures),@"runtimeTuningEnabled":@NO};
}

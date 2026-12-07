// Verbatim 0.6.21 validation ranges; only STBand -> STLegacyBand namespacing.
static BOOL STLegacyBandMainPath(NSString *path) {
    // Classify only; never rewrite proc_pidpath bytes used by STLegacyBandSame,
    // Info.plist validation, journal identity or the final submission recheck.
    const char *bytes=path.UTF8String;
    if(!bytes||[path lengthOfBytesUsingEncoding:NSUTF8StringEncoding]!=strlen(bytes))return NO;
    return STBPClassify(path.UTF8String)==STBPMain;
}

static STBPhase STLegacyBandPhase(NSString *phase) {
    NSArray *names=@[@"new",@"active",@"pending-enable",@"uncertain-enable",@"enable-failed",@"not-submitted",@"pending-disable",@"uncertain-disable",@"disable-failed"];
    NSUInteger i=[names indexOfObject:phase];return i==NSNotFound?STBNew:(STBPhase)i;
}
static NSString *STLegacyBandPhaseName(STBPhase phase) {
    return @[@"new",@"active",@"pending-enable",@"uncertain-enable",@"enable-failed",@"not-submitted",@"pending-disable",@"uncertain-disable",@"disable-failed"][(NSUInteger)phase];
}
static NSDictionary *STLegacyBandRecord(NSDictionary *identity,STBPhase phase,int error) {
    return @{@"schema":@1,@"origin":@"stband-v1",@"pid":identity[@"pid"],@"birthSec":identity[@"birthSec"],
        @"birthUSec":identity[@"birthUSec"],@"executable":identity[@"executable"],@"bundleIdentifier":identity[@"bundleIdentifier"],
        @"boot":identity[@"boot"],@"phase":STLegacyBandPhaseName(phase),@"lastErrno":@(error),@"ownershipNotExclusive":@YES};
}
static BOOL STLegacyBandInteger(id n) {
    return [n isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)n)==CFNumberGetTypeID()&&strchr("cCsSiIlLqQ",[n objCType][0]);
}
static NSDictionary *STLegacyBandValidRecord(id d) {
    if(![d isKindOfClass:NSDictionary.class]||![d[@"origin"] isEqual:@"stband-v1"]||![d[@"schema"] isEqual:@1])return nil;
    for(NSString *key in @[@"pid",@"birthSec",@"birthUSec",@"lastErrno"])if(!STLegacyBandInteger(d[key]))return nil;
    if([d[@"pid"] longLongValue]<=0||[d[@"pid"] unsignedLongLongValue]>INT_MAX||[d[@"birthSec"] longLongValue]<=0||
        [d[@"birthUSec"] unsignedLongLongValue]>=1000000||[d[@"lastErrno"] longLongValue]<0||[d[@"lastErrno"] longLongValue]>INT_MAX)return nil;
    for(NSString *key in @[@"executable",@"bundleIdentifier",@"boot",@"phase"])if(![d[key] isKindOfClass:NSString.class]||![d[key] length]||[d[key] length]>4095)return nil;
    if(!STLegacyBandMainPath(d[@"executable"])||[d[@"bundleIdentifier"] hasPrefix:@"com.apple."]||STLegacyBandPhase(d[@"phase"])==STBNew)return nil;
    return STLegacyBandRecord(d,STLegacyBandPhase(d[@"phase"]),[d[@"lastErrno"] intValue]);
}
BOOL STLegacyBandValidateRecords(id records) {
    if(![records isKindOfClass:NSArray.class]||[records count]>STB_MAX_RECORDS)return NO;
    NSMutableSet *seen=[NSMutableSet set];
    for(id item in records) {
        NSDictionary *row=STLegacyBandValidRecord(item);
        if(!row||[seen containsObject:row[@"pid"]])return NO;
        [seen addObject:row[@"pid"]];
    }
    return YES;
}

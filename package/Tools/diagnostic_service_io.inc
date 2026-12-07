// External diagnostic file I/O only. Never routes through legacy disk/writes.
// STPathsStrictBoolean is NOT defined here: ServiceRuntime.inc extracts its
// actual STPaths.h implementation once, shared with the real STDiagnostics.inc.
static NSMutableDictionary<NSString *,NSData *> *diagStore;
static NSMutableArray<NSString *> *diagReads,*diagUpdates,*diagServiceTrace;
static NSUInteger diagWrites;
static int diagReadError,diagUpdateError;
static BOOL diagThrowRead,diagThrowUpdate,diagBootFailure,diagFailStatusSave;
static NSString *diagReadFailureLeaf;
static NSString *const diagControl=@"dev.pear.swaptune.diagnostics-control.plist";
static NSString *const diagRuntime=@"dev.pear.swaptune.diagnostics-runtime.plist";
static NSString *const diagUI=@"dev.pear.swaptune.diagnostics-ui.plist";
static BOOL diagAllowed(NSString *leaf) {
    return [@[diagControl,diagRuntime,diagUI] containsObject:leaf];
}
static BOOL diagIOError(NSError **error,int code) {
    if(error)*error=[NSError errorWithDomain:@"fixture.diagnostic.io" code:code userInfo:nil];return NO;
}
static id diagObject(NSString *leaf) {
    NSData *data=diagStore[leaf];
    return data?[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL]:nil;
}
NSDictionary *STPathsReadDiagnostic(NSString *leaf,NSError **error) {
    if(error)*error=nil;[diagReads addObject:leaf];errno=EDOM;
    T(diagAllowed(leaf),"diag-io-read-whitelist");
    if(diagThrowRead)[NSException raise:@"DiagnosticReadFault" format:@"external diagnostic read failure"];
    if(diagReadError){diagIOError(error,diagReadError);return nil;}
    id value=diagObject(leaf);
    if(!value){diagIOError(error,ENOENT);return nil;}
    if(![value isKindOfClass:NSDictionary.class]){diagIOError(error,EINVAL);return nil;}
    return value;
}
BOOL STPathsUpdateDiagnostic(NSString *leaf,NSDictionary * _Nullable (^transform)(NSDictionary * _Nullable),NSError **error) {
    if(error)*error=nil;[diagUpdates addObject:leaf];errno=EDOM;
    T(diagAllowed(leaf),"diag-io-update-whitelist");
    if(diagThrowUpdate)[NSException raise:@"DiagnosticUpdateFault" format:@"external diagnostic save failure"];
    if(diagUpdateError)return diagIOError(error,diagUpdateError);
    id old=diagObject(leaf);
    if(diagStore[leaf]&&![old isKindOfClass:NSDictionary.class])return diagIOError(error,EINVAL);
    NSDictionary *next=transform(old);
    if(![next isKindOfClass:NSDictionary.class])return diagIOError(error,EINVAL);
    if([next isEqual:old])return YES;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    T(data!=nil,"diag-io-output-plist");diagStore[leaf]=data;diagWrites++;return YES;
}
static void diagIOReset(void) {
    diagStore=[NSMutableDictionary dictionary];diagReads=[NSMutableArray array];
    diagUpdates=[NSMutableArray array];diagServiceTrace=[NSMutableArray array];diagWrites=0;
    diagReadError=diagUpdateError=0;diagThrowRead=diagThrowUpdate=NO;
    diagBootFailure=diagFailStatusSave=NO;diagReadFailureLeaf=nil;
    // Do not manipulate the production recorder's private deduplication state.
}

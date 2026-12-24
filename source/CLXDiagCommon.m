#import "CLXDiagCommon.h"
#import "CLXIPaths.h"
#import <UIKit/UIKit.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <errno.h>
#import <string.h>

@interface NSObject (CLXDiagPSListControllerTable)
- (UITableView *)table;
@end

static volatile int CLXDiagNotificationCount=0;
static volatile int CLXDiagEventCount=0;
static volatile int CLXDiagRootCount=0;
static volatile int CLXDiagManagerCount=0;

typedef struct { int opened,openError,regular,size16,read10,magic,version,state; } CLXDiagMarkerCheck;
static CLXDiagMarkerCheck CLXDiagCheckMarker(void) {
    CLXDiagMarkerCheck r={0};
    NSString *path=CLXIResolveRoot(NULL);
    if (path.length) path=[path stringByAppendingPathComponent:@"var/mobile/Library/Preferences/.com.wkk.copylogx.integrity-state"];
    else path=nil;
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) { r.openError=errno; return r; }
    r.opened=1;
    struct stat st; unsigned char b[10]={0};
    if (fstat(fd,&st)==0 && S_ISREG(st.st_mode)) {
        r.regular=1; r.size16=st.st_size==16;
        ssize_t n=pread(fd,b,sizeof(b),0);
        r.read10=n==(ssize_t)sizeof(b);
        if (r.read10) {
            r.magic=memcmp(b,"CLXSTATE",8)==0;
            r.version=b[8]==1;
            r.state=b[9]==0xa9;
        }
    }
    close(fd);
    return r;
}

os_log_t CLXDiagLogger(void) {
    static os_log_t log; static dispatch_once_t once;
    dispatch_once(&once, ^{ log=os_log_create("com.wkk.copylogx.diag", "runtime"); });
    return log;
}
static NSDictionary *CLXDiagPersistent(void) {
    NSUserDefaults *d=[[NSUserDefaults alloc] initWithSuiteName:@"com.wkk.copylogx.preferences"];
    return [d persistentDomainForName:@"com.wkk.copylogx.preferences"];
}
static void CLXDiagSnapshot(const char *event) {
    NSDictionary *values=CLXDiagPersistent();
    id enabled=values[@"Enabled"]; id methods=values[@"ActivationMethods"];
    id tips=values[@"DisablePasteTips"]; id remote=values[@"IgnoreRemoteReplication"];
    id fine=values[@"FineGrainedClipboardEnabled"];
    BOOL mt=methods && [methods isKindOfClass:NSNumber.class];
    BOOL tt=tips && (CFGetTypeID((__bridge CFTypeRef)tips)==CFBooleanGetTypeID() || [tips isKindOfClass:NSNumber.class]);
    BOOL rt=remote && (CFGetTypeID((__bridge CFTypeRef)remote)==CFBooleanGetTypeID() || [remote isKindOfClass:NSNumber.class]);
    BOOL ft=fine && (CFGetTypeID((__bridge CFTypeRef)fine)==CFBooleanGetTypeID() || [fine isKindOfClass:NSNumber.class]);
    os_log_with_type(CLXDiagLogger(),OS_LOG_TYPE_DEFAULT,
      "event=%{public}s domain_present=%{public}d enabled_type=%{public}d enabled_bool=%{public}d activation_type=%{public}d activation_mask=%{public}lld tips_type=%{public}d tips_bool=%{public}d remote_type=%{public}d remote_bool=%{public}d fine_type=%{public}d fine_bool=%{public}d",
      event,values!=nil,enabled?(int)CFGetTypeID((__bridge CFTypeRef)enabled):0,
      [enabled respondsToSelector:@selector(boolValue)]?[enabled boolValue]:-1,
      methods?(int)CFGetTypeID((__bridge CFTypeRef)methods):0,mt?[methods longLongValue]:-1,
      tips?(int)CFGetTypeID((__bridge CFTypeRef)tips):0,tt?[tips boolValue]:-1,
      remote?(int)CFGetTypeID((__bridge CFTypeRef)remote):0,rt?[remote boolValue]:-1,
      fine?(int)CFGetTypeID((__bridge CFTypeRef)fine):0,ft?[fine boolValue]:-1);
}
static void CLXDiagReceived(CFNotificationCenterRef center, void *observer, CFStringRef name,
                            const void *object, CFDictionaryRef info) {
    (void)center;(void)observer;(void)object;(void)info;
    if (!name || __sync_fetch_and_add(&CLXDiagNotificationCount,1)>=192) return;
    const CFStringRef names[]={CFSTR("com.wkk.copylogx.preferences.reload"),
      CFSTR("com.wkk.copylogx.preferences.activation.reload"),CFSTR("com.wkk.copylogx.preferences.clipboard.reload"),
      CFSTR("com.wkk.copylogx.preferences.panel.reload"),CFSTR("com.wkk.copylogx.preferences.paste-tips.reload"),
      CFSTR("com.wkk.copylogx.integrity.reload"),CFSTR("com.wkk.copylogx.show"),CFSTR("com.wkk.copylogx.toggle"),
      CFSTR("com.wkk.copylogx.hide"),CFSTR("com.wkk.copylogx.helper.paste"),CFSTR("com.wkk.copylogx.helper.probe"),
      CFSTR("com.wkk.copylogx.helper.ready"),CFSTR("com.wkk.copylogx.helper.restore-focus"),CFSTR("com.wkk.copylogx.input-switcher")};
    const char *const labels[]={"preferences.reload","activation.reload","clipboard.reload","panel.reload",
      "paste-tips.reload","integrity.reload","show","toggle","hide","helper.paste","helper.probe",
      "helper.ready","helper.restore-focus","input-switcher"};
    for (NSUInteger i=0;i<sizeof(names)/sizeof(names[0]);i++) if (CFEqual(name,names[i])) {
       CLXDiagSnapshot("darwin_notification_received");
       os_log_with_type(CLXDiagLogger(),OS_LOG_TYPE_DEFAULT,"event=darwin_received name=%{public}s",labels[i]);
       return;
    }
}
void CLXDiagInstallObservers(void) {
    static dispatch_once_t once; dispatch_once(&once, ^{
      CFNotificationName names[]={CFSTR("com.wkk.copylogx.preferences.reload"),
        CFSTR("com.wkk.copylogx.preferences.activation.reload"),CFSTR("com.wkk.copylogx.preferences.clipboard.reload"),
        CFSTR("com.wkk.copylogx.preferences.panel.reload"),CFSTR("com.wkk.copylogx.preferences.paste-tips.reload"),
        CFSTR("com.wkk.copylogx.integrity.reload"),CFSTR("com.wkk.copylogx.show"),CFSTR("com.wkk.copylogx.toggle"),
        CFSTR("com.wkk.copylogx.hide"),CFSTR("com.wkk.copylogx.helper.paste"),CFSTR("com.wkk.copylogx.helper.probe"),
        CFSTR("com.wkk.copylogx.helper.ready"),CFSTR("com.wkk.copylogx.helper.restore-focus"),CFSTR("com.wkk.copylogx.input-switcher")};
      for (NSUInteger i=0;i<sizeof(names)/sizeof(names[0]);i++)
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
          (__bridge const void *)CLXDiagLogger(),CLXDiagReceived,names[i],NULL,
          CFNotificationSuspensionBehaviorDeliverImmediately);
    });
}
void CLXDiagLoaded(void) {
    static volatile int loaded=0;
    if (__sync_fetch_and_add(&loaded,1)>0) return;
    CLXDiagInstallObservers(); os_log_with_type(CLXDiagLogger(),OS_LOG_TYPE_DEFAULT,"event=diag_target_loaded");
    CLXDiagSnapshot("process_launch");
}
void CLXDiagEvent(const char *event) {
    if (__sync_fetch_and_add(&CLXDiagEventCount,1)>=256) return;
    os_log_with_type(CLXDiagLogger(),OS_LOG_TYPE_DEFAULT,"event=%{public}s",event);
}
void CLXDiagManagerState(id _Nullable source) {
    if (__sync_fetch_and_add(&CLXDiagManagerCount,1)>=32) return;
    id enabled=nil,methods=nil,tips=nil,remote=nil,fine=nil;
    if ([source respondsToSelector:@selector(objectForKey:)]) {
        enabled=[source objectForKey:@"Enabled"]; methods=[source objectForKey:@"ActivationMethods"];
        tips=[source objectForKey:@"DisablePasteTips"]; remote=[source objectForKey:@"IgnoreRemoteReplication"];
        fine=[source objectForKey:@"FineGrainedClipboardEnabled"];
    }
    BOOL et=enabled && (CFGetTypeID((__bridge CFTypeRef)enabled)==CFBooleanGetTypeID() || [enabled isKindOfClass:NSNumber.class]);
    BOOL mt=methods && [methods isKindOfClass:NSNumber.class];
    BOOL tt=tips && (CFGetTypeID((__bridge CFTypeRef)tips)==CFBooleanGetTypeID() || [tips isKindOfClass:NSNumber.class]);
    BOOL rt=remote && (CFGetTypeID((__bridge CFTypeRef)remote)==CFBooleanGetTypeID() || [remote isKindOfClass:NSNumber.class]);
    BOOL ft=fine && (CFGetTypeID((__bridge CFTypeRef)fine)==CFBooleanGetTypeID() || [fine isKindOfClass:NSNumber.class]);
    os_log_with_type(CLXDiagLogger(),OS_LOG_TYPE_DEFAULT,
      "event=manager_snapshot preferences_object=%{public}d enabled_type=%{public}d enabled_valid=%{public}d enabled_bool=%{public}d activation_type=%{public}d activation_mask=%{public}lld tips_type=%{public}d tips_bool=%{public}d remote_type=%{public}d remote_bool=%{public}d fine_type=%{public}d fine_bool=%{public}d",
      source!=nil,enabled?(int)CFGetTypeID((__bridge CFTypeRef)enabled):0,et,
      [enabled respondsToSelector:@selector(boolValue)]?[enabled boolValue]:-1,
      methods?(int)CFGetTypeID((__bridge CFTypeRef)methods):0,mt?[methods longLongValue]:-1,
      tips?(int)CFGetTypeID((__bridge CFTypeRef)tips):0,tt?[tips boolValue]:-1,
      remote?(int)CFGetTypeID((__bridge CFTypeRef)remote):0,rt?[remote boolValue]:-1,
      fine?(int)CFGetTypeID((__bridge CFTypeRef)fine):0,ft?[fine boolValue]:-1);
}
void CLXDiagRootState(id controller) {
    if (__sync_fetch_and_add(&CLXDiagRootCount,1)>=16) return;
    UITableView *table=[controller respondsToSelector:@selector(table)]?[controller table]:nil;
    UIBarButtonItem *right=[controller respondsToSelector:@selector(navigationItem)]?[[controller navigationItem] rightBarButtonItem]:nil;
    CLXDiagMarkerCheck marker=CLXDiagCheckMarker();
    os_log_with_type(CLXDiagLogger(),OS_LOG_TYPE_DEFAULT,
      "event=root_visible table_enabled=%{public}d logout_enabled=%{public}d marker_open=%{public}d marker_errno=%{public}d marker_regular=%{public}d marker_size16=%{public}d marker_read10=%{public}d marker_magic=%{public}d marker_version=%{public}d marker_state=%{public}d",
      table?table.isUserInteractionEnabled:-1,right?right.enabled:-1,marker.opened,marker.openError,marker.regular,
      marker.size16,marker.read10,marker.magic,marker.version,marker.state);
    CLXDiagSnapshot("root_visible");
}

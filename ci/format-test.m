// Apple Foundation host only. Never resolves a live plugin domain or writes preferences.
#import "CLXIStore.m"
#import "CLXIPackageGate.m"
#import <stdio.h>
NSString *CLXIResolveRoot(NSError **error) { (void)error; return nil; }
int main(void) {
    @autoreleasepool {
        NSDictionary *seed=@{ @"Enabled":@YES, @"ActivationMethods":@508,
            @"MaximumHistoryCount":@2000, @"PanelHeight":@445.5,
            @"Nested":@{@"Mode":@1}, @"Names":@[@"a", @"b"] };
        for (NSNumber *kind in @[@(NSPropertyListBinaryFormat_v1_0),@(NSPropertyListXMLFormat_v1_0)]) {
            NSData *data=[NSPropertyListSerialization dataWithPropertyList:seed format:kind.unsignedIntegerValue options:0 error:NULL];
            if (!CLXISame(seed,CLXIParsePlist(data))) return 1;
        }
        for (id bad in @[@{}, @[]]) {
            NSData *data=[NSPropertyListSerialization dataWithPropertyList:bad format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
            if (!data.length || CLXIParsePlist(data)) return 2;
        }
        NSData *malformed=[@"not a plist" dataUsingEncoding:NSUTF8StringEncoding];
        if (CLXIParsePlist(malformed)) return 3;
        NSDictionary *local=@{@"Package":@"com.wkk.copylogx", @"Status":@"install ok installed",
            @"Version":@"1.2-6+local.2", @"X-CopylogX-Local":@"CopylogX-local-backup"};
        NSString *text=[NSString stringWithFormat:@"Package: com.wkk.copylogx\nStatus: install ok installed\nVersion: 1.2-6+local.2\nX-CopylogX-Local: CopylogX-local-backup\n\nPackage: other\nStatus: install ok installed\n"];
        if (!CLXIPackageStatusIsExactLocalRelease([text dataUsingEncoding:NSUTF8StringEncoding])) return 4;
        if (CLXIPackageStatusIsExactLocalRelease([[text stringByReplacingOccurrencesOfString:@"CopylogX-local-backup" withString:@"wkk"] dataUsingEncoding:NSUTF8StringEncoding])) return 5;
        (void)local;
        if (CLXIParsePlist([NSMutableData dataWithLength:1048577]) || CLXIParsePlist(NSData.data)) return 6;
        for (int i=0;i<256;i++) {
            CLXIStart r=CLXIClassify(i&1,i&2,i&4,i&8,i&16,i&32,i&64,i&128);
            if (r!=(i==255 ? CLXIFirst : (i==239 ? CLXIMerge : CLXIStop))) return 7;
        }
        puts("Apple Foundation: full plist roundtrip x2, invalid container x2, malformed bytes x1, local package gate x2, policy x256 passed. No iOS UI.");
    }
    return 0;
}

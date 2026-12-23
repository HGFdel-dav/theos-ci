// Apple Foundation host only. Never resolves a live plugin domain or writes preferences.
#import "CLXIStore.m"
#import <stdio.h>
NSString *CLXIResolveRoot(NSError **error) { (void)error; return nil; }
int main(void) {
    @autoreleasepool {
        NSDictionary *seed=@{@"Enabled":@YES,@"ActivationMethods":@508,@"MaximumHistoryCount":@2000,
            @"PanelHeight":@445.5,@"LeadingDisplayMode":@1,@"DisablePasteTips":@NO};
        for (NSNumber *kind in @[@(NSPropertyListBinaryFormat_v1_0),@(NSPropertyListXMLFormat_v1_0)]) {
            NSData *data=[NSPropertyListSerialization dataWithPropertyList:seed format:kind.unsignedIntegerValue options:0 error:NULL];
            if (!CLXISame(seed,CLXIParsePlist(data))) return 1;
        }
        for (id bad in @[@{},@[],@{@"Enabled":@2},@{@"ActivationMethods":@YES},@{@"PanelHeight":@1000},
            @{@"OtherApp":@YES},@{@"ActivationMethods":@512},@{@"MaximumHistoryCount":@10}]) {
            NSData *data=[NSPropertyListSerialization dataWithPropertyList:bad format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
            if (!data.length || CLXIParsePlist(data)) return 2;
        }
        if (CLXIParsePlist([NSMutableData dataWithLength:1048577]) || CLXIParsePlist(NSData.data)) return 3;
        if (!CLXIKeepHigherLimit(500,5000) || CLXIKeepHigherLimit(5000,500)) return 4;
        for (int i=0;i<256;i++) {
            CLXIStart r=CLXIClassify(i&1,i&2,i&4,i&8,i&16,i&32,i&64,i&128);
            if (r!=(i==255 ? CLXIFirst : (i==239 ? CLXIMerge : CLXIStop))) return 5;
        }
        puts("Apple Foundation: raw plist roundtrip x2, invalid x10, restore policy x256, limits x2 passed. No iOS UI.");
    }
    return 0;
}

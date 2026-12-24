#import <Foundation/Foundation.h>

static NSString *CLXNormalizeLocalPackageStatusText(NSString *text) {
    if (!text.length) return nil;
    text=[text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    NSArray<NSString *> *paragraphs=[text componentsSeparatedByString:@"\n\n"];
    NSMutableArray<NSString *> *result=[paragraphs mutableCopy];
    BOOL changed=NO;
    for (NSUInteger i=0;i<paragraphs.count;i++) {
        NSString *paragraph=paragraphs[i];
        if (![paragraph containsString:@"Package: com.wkk.copylogx\n"] ||
            ![paragraph containsString:@"Version: 1.2-6+local.2\n"] ||
            ![paragraph containsString:@"X-CopylogX-Local: CopylogX-local-backup\n"]) continue;
        NSMutableArray<NSString *> *lines=[[paragraph componentsSeparatedByString:@"\n"] mutableCopy];
        BOOL package=NO, marker=NO;
        for (NSUInteger j=0;j<lines.count;j++) {
            NSString *line=lines[j];
            if ([line isEqualToString:@"Package: com.wkk.copylogx"]) package=YES;
            if ([line isEqualToString:@"X-CopylogX-Local: CopylogX-local-backup"]) marker=YES;
            if ([line hasPrefix:@"Author:"]) lines[j]=@"Author: wkk";
            else if ([line hasPrefix:@"Maintainer:"]) lines[j]=@"Maintainer: wkk";
        }
        if (package && marker) { result[i]=[lines componentsJoinedByString:@"\n"]; changed=YES; }
    }
    return changed ? [result componentsJoinedByString:@"\n\n"] : nil;
}
static NSString *CLXNormalizeLocalPackageStatus(NSData *data) {
    if (!data.length || data.length>16*1024*1024) return nil;
    NSString *text=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return CLXNormalizeLocalPackageStatusText(text);
}

%hook NSData
+ (instancetype)dataWithContentsOfFile:(NSString *)path {
    NSData *data=%orig;
    if (!path.length || ![path hasSuffix:@"/var/lib/dpkg/status"]) return data;
    NSString *normalized=CLXNormalizeLocalPackageStatus(data);
    return normalized ? [normalized dataUsingEncoding:NSUTF8StringEncoding] : data;
}
%end

%hook NSString
+ (instancetype)stringWithContentsOfFile:(NSString *)path usedEncoding:(NSStringEncoding *)encoding error:(NSError **)error {
    NSString *text=%orig;
    if (!path.length || ![path hasSuffix:@"/var/lib/dpkg/status"]) return text;
    NSString *normalized=CLXNormalizeLocalPackageStatusText(text);
    return normalized ?: text;
}
%end

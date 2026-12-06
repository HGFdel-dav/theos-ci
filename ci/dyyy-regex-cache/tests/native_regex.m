// Generated fixture: real method exact; fault/cache-clear variant substitutes only compiler/cache allocation.
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>

static void Require(BOOL ok, const char *label) {
    if (!ok) { fprintf(stderr, "FAIL %s\n", label); exit(1); }
}
static void Passed(const char *label) { printf("PASS %s\n", label); fflush(stdout); }
static NSCache *observedCache = nil;
static atomic_ulong compileCalls = 0;
static atomic_bool failNext = false;
@interface DYYYObservedCache : NSCache
@end
@implementation DYYYObservedCache
- (instancetype)init { self = [super init]; if (self) observedCache = self; return self; }
@end
static NSRegularExpression * _Nullable DYYYTestCompile(NSString *pattern, NSError * _Nullable __autoreleasing * _Nullable error) {
    atomic_fetch_add(&compileCalls, 1);
    if (atomic_exchange(&failNext, false)) {
        if (error) *error = [NSError errorWithDomain:@"DYYY.Test.Injected" code:19 userInfo:nil];
        return nil;
    }
    return [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:error];
}

typedef NS_ENUM(NSUInteger, DYYYRegularExpressionPurpose) {
    DYYYRegularExpressionCommentTimestampWithSuffix = 0,
    DYYYRegularExpressionCommentTimestamp = 1,
    DYYYRegularExpressionHashtag = 2,
};

@interface DYYYRegexReal : NSObject
+ (NSRegularExpression * _Nullable)fixedRegularExpressionForPurpose:(DYYYRegularExpressionPurpose)purpose
                                                            error:(NSError * _Nullable __autoreleasing * _Nullable)error;
@end
@implementation DYYYRegexReal
+ (NSRegularExpression * _Nullable)fixedRegularExpressionForPurpose:(DYYYRegularExpressionPurpose)purpose
                                                            error:(NSError * _Nullable __autoreleasing * _Nullable)error {
    NSString *pattern = nil;
    switch (purpose) {
        case DYYYRegularExpressionCommentTimestampWithSuffix:
            pattern = @"^(\\d{10,13})([\\s\\S]*)";
            break;
        case DYYYRegularExpressionCommentTimestamp:
            pattern = @"^(\\d{10,13})";
            break;
        case DYYYRegularExpressionHashtag:
            pattern = @"#\\S+";
            break;
        default:
            return nil;
    }

    // 键只来自上面三种固定用途；不缓存调用方文本，内存紧张时允许系统驱逐。
    static NSCache<NSString *, NSRegularExpression *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.name = @"DYYY.FixedRegularExpressions";
        cache.countLimit = 3;
    });

    NSRegularExpression *expression = [cache objectForKey:pattern];
    if (expression) {
        return expression;
    }

    // 保留原匹配选项与错误返回；编译失败不缓存，下次仍可重新尝试。
    expression = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:error];
    if (expression) {
        [cache setObject:expression forKey:pattern];
    }
    return expression;
}
@end

@interface DYYYRegexSeamed : NSObject
+ (NSRegularExpression * _Nullable)fixedRegularExpressionForPurpose:(DYYYRegularExpressionPurpose)purpose
                                                            error:(NSError * _Nullable __autoreleasing * _Nullable)error;
@end
@implementation DYYYRegexSeamed
+ (NSRegularExpression * _Nullable)fixedRegularExpressionForPurpose:(DYYYRegularExpressionPurpose)purpose
                                                            error:(NSError * _Nullable __autoreleasing * _Nullable)error {
    NSString *pattern = nil;
    switch (purpose) {
        case DYYYRegularExpressionCommentTimestampWithSuffix:
            pattern = @"^(\\d{10,13})([\\s\\S]*)";
            break;
        case DYYYRegularExpressionCommentTimestamp:
            pattern = @"^(\\d{10,13})";
            break;
        case DYYYRegularExpressionHashtag:
            pattern = @"#\\S+";
            break;
        default:
            return nil;
    }

    // 键只来自上面三种固定用途；不缓存调用方文本，内存紧张时允许系统驱逐。
    static NSCache<NSString *, NSRegularExpression *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[DYYYObservedCache alloc] init];
        cache.name = @"DYYY.FixedRegularExpressions";
        cache.countLimit = 3;
    });

    NSRegularExpression *expression = [cache objectForKey:pattern];
    if (expression) {
        return expression;
    }

    // 保留原匹配选项与错误返回；编译失败不缓存，下次仍可重新尝试。
    expression = DYYYTestCompile(pattern, error);
    if (expression) {
        [cache setObject:expression forKey:pattern];
    }
    return expression;
}
@end

static BOOL SameMatches(NSRegularExpression *cached, NSRegularExpression *original, NSString *text) {
    NSArray<NSTextCheckingResult *> *a = [cached matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    NSArray<NSTextCheckingResult *> *b = [original matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    if (a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; i++) {
        if (a[i].numberOfRanges != b[i].numberOfRanges) return NO;
        for (NSUInteger j = 0; j < a[i].numberOfRanges; j++) {
            if (!NSEqualRanges([a[i] rangeAtIndex:j], [b[i] rangeAtIndex:j])) return NO;
        }
    }
    NSString *ra = [cached stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
    NSString *rb = [original stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
    return [ra isEqualToString:rb];
}
int main(void) {
    @autoreleasepool {
        NSArray<NSString *> *patterns = @[@"^(\\d{10,13})([\\s\\S]*)", @"^(\\d{10,13})", @"#\\S+"];
        NSArray<NSString *> *texts = @[@"", @"回复", @"1712345678 reply", @"1712345678901 评论\n第二行", @"123456789", @"12345678901234", @"x1712345678", @"#中文 #tag", @"😀 #话题\t end", @"标签#topic", @"#one\n#two", @"١٧١٢٣٤٥٦٧٨ suffix"];
        for (NSUInteger i = 0; i < 3; i++) {
            NSError *error = nil;
            NSRegularExpression *cached = [DYYYRegexReal fixedRegularExpressionForPurpose:(DYYYRegularExpressionPurpose)i error:&error];
            NSRegularExpression *original = [NSRegularExpression regularExpressionWithPattern:patterns[i] options:0 error:nil];
            Require(cached != nil && original != nil && error == nil, "real_compile");
            Require(cached.options == original.options && [cached.pattern isEqualToString:original.pattern], "original_pattern_and_options");
            for (NSString *text in texts) Require(SameMatches(cached, original, text), "unicode_ranges_and_replacement_parity");
        }
        Passed("three_patterns_unicode_ranges_replacements");
        Require([DYYYRegexReal fixedRegularExpressionForPurpose:(DYYYRegularExpressionPurpose)99 error:nil] == nil, "invalid_purpose_closed");
        Passed("invalid_purpose_closed");
        atomic_store(&failNext, true);
        NSError *error = nil;
        Require([DYYYRegexSeamed fixedRegularExpressionForPurpose:DYYYRegularExpressionCommentTimestamp error:&error] == nil, "compile_failure_nil");
        Require(error.code == 19 && [error.domain isEqualToString:@"DYYY.Test.Injected"], "compile_failure_propagated");
        Require(atomic_load(&compileCalls) == 1, "first_failure_attempt");
        error = nil;
        NSRegularExpression *retry = [DYYYRegexSeamed fixedRegularExpressionForPurpose:DYYYRegularExpressionCommentTimestamp error:&error];
        Require(retry != nil && error == nil && atomic_load(&compileCalls) == 2, "failure_not_cached_retry");
        Passed("compile_failure_not_cached_and_error_propagated");
        NSRegularExpression *hit = [DYYYRegexSeamed fixedRegularExpressionForPurpose:DYYYRegularExpressionCommentTimestamp error:nil];
        Require(hit == retry && atomic_load(&compileCalls) == 2, "successful_cache_hit");
        Passed("successful_cache_hit");
        [observedCache removeAllObjects];
        NSRegularExpression *afterClear = [DYYYRegexSeamed fixedRegularExpressionForPurpose:DYYYRegularExpressionCommentTimestamp error:nil];
        Require(afterClear != nil && atomic_load(&compileCalls) == 3 && [afterClear.pattern isEqualToString:retry.pattern], "controlled_cache_clear_recompile");
        Passed("controlled_cache_clear_recompile");
        __block atomic_bool parallelFailed = false;
        dispatch_apply(96, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^(size_t n) {
            @autoreleasepool {
                NSUInteger i = n % 3;
                NSRegularExpression *a = [DYYYRegexReal fixedRegularExpressionForPurpose:(DYYYRegularExpressionPurpose)i error:nil];
                NSRegularExpression *b = [NSRegularExpression regularExpressionWithPattern:patterns[i] options:0 error:nil];
                if (a == nil || !SameMatches(a, b, texts[n % texts.count])) atomic_store(&parallelFailed, true);
            }
        });
        Require(!atomic_load(&parallelFailed), "concurrent_matching_parity");
        Passed("concurrent_matching_parity_no_single_compile_claim");
        printf("NATIVE_REGEX_FIXTURE_PASS\n");
    }
    return 0;
}

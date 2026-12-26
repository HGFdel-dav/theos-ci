#import "KeyboardPrewarmConfig.h"
#import <stdio.h>
#import <string.h>
// Export the CLI process entry, all helper symbols remain hidden.
__attribute__((visibility("default"))) int main(int argc,char *argv[]) {
    @autoreleasepool {
        NSDictionary *d=kpw_two_config(), *s=kpw_two_status();
        BOOL full=argc<2 || strcmp(argv[1],"-q")!=0;
        puts(kpw_two_diagnose(d,s,full).UTF8String);
        if (!kpw_two_matched(d,s)) return 1;
    }
    return 0;
}

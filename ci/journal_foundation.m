#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <TargetConditionals.h>
#include <assert.h>
#if !TARGET_OS_OSX
#error host fixture only
#endif
#import "LocalSystemKeyboardUnifierJournal.h"
int main(void){@autoreleasepool{
 NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
 NSFileManager *fm=NSFileManager.defaultManager;
 assert([fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:NULL]);
 NSString *path=[dir stringByAppendingPathComponent:@"journal.plist"];
 NSArray *empty=LKUFileJournal(path,nil,NO);
 assert(empty&&empty.count==0);
 NSMutableArray *events=[NSMutableArray array];
 for(unsigned i=0;i<100;i++)[events addObject:@[@(i%41),@(i+1)]];
 assert(LKUFileJournal(path,events,NO).count==96);
 NSArray *rows=LKUFileJournal(path,nil,NO);
 assert(rows.count==96&&[rows[0][1] intValue]==4&&[rows[95][1] intValue]==17);
 assert(LKUConfigSaved==40 && LKUSnapshotReady==41);
 rows=LKUFileJournal(path,@[@[@40,@123],@[@41,@123]],NO);
 assert(rows.count==96 && [rows[94][1] intValue]==40 && [rows[95][1] intValue]==41);
 assert([rows[95][2] intValue]==123);
 assert(!LKUFileJournal(path,@[@[@43,@1]],NO));
 assert(!LKUFileJournal(path,@[@[@42,@(-1)]],NO));
 assert(!LKUFileJournal(path,@[@[@40,@YES]],NO));
 assert(!LKUFileJournal(path,@[@42],NO));
 assert(!LKUFileJournal(path,@[@99],NO));
 assert(!LKUValidRows((@[@[@0,@"reject string"]])));
 assert(!LKUValidRows((@[@[@0,@YES]])));
 assert(!LKUValidRows((@[@[@0,@(-1)]])));
 assert([LKUFileJournal(path,nil,NO) isEqual:rows]);
 NSString *alias=[dir stringByAppendingPathComponent:@"alias"];
 assert(symlink(path.fileSystemRepresentation,alias.fileSystemRepresentation)==0);
 assert(!LKUFileJournal(alias,nil,YES));
 assert([LKUFileJournal(path,nil,NO) isEqual:rows]);
 assert(LKUFileJournal(path,nil,YES));
 assert([LKUFileJournal(path,nil,NO) isEqual:@[]]);
 assert([fm removeItemAtPath:dir error:NULL]);
 puts("PASS journal rotation/readback, malformed events, link refusal and clear; host temp only");
}return 0;}

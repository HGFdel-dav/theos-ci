#pragma once
#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <TargetConditionals.h>
#import <dispatch/dispatch.h>
#include <errno.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>
#include <time.h>

// Shared by Settings and Notes. No string payload, paths or user identifiers.
static inline BOOL LKUValidRows(id rows){
 if(![rows isKindOfClass:NSArray.class]||[rows count]>96)return NO;
 for(id row in rows){
  if(![row isKindOfClass:NSArray.class]||[row count]!=3)return NO;
  for(id v in row)if(![v isKindOfClass:NSNumber.class]||CFGetTypeID((__bridge CFTypeRef)v)==CFBooleanGetTypeID()||CFNumberIsFloatType((__bridge CFNumberRef)v))return NO;
  if([row[0] longLongValue]<0||[row[0] longLongValue]>100000000||[row[1] longLongValue]<0||[row[1] longLongValue]>LKUFileAbsent||[row[2] longLongValue]<0)return NO;
 }
 return YES;
}
// Empty = no receipt. nil = inaccessible/inconsistent, never an implicit success.
static inline NSArray *LKUFileJournal(NSString *path, NSArray *events,BOOL clear){
 BOOL writeMode=clear||events.count;
 int flags=(writeMode?O_RDWR:O_RDONLY)|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK;
 if(events.count)flags|=O_CREAT;
 int fd=open(path.fileSystemRepresentation,flags,0600);
 if(fd<0)return errno==ENOENT&&!events.count?@[]:nil;
 @try{
  struct stat st;
  if(fstat(fd,&st)||!S_ISREG(st.st_mode)||st.st_nlink!=1||st.st_uid!=geteuid()||
     flock(fd,(writeMode?LOCK_EX:LOCK_SH)|LOCK_NB)||fstat(fd,&st)||st.st_size>16384||st.st_size<0)return nil;
  if(clear)return ftruncate(fd,0)==0?@[]:nil;
  NSArray *rows=@[];
  if(st.st_size){
   NSMutableData *bytes=[NSMutableData dataWithLength:(NSUInteger)st.st_size];
   if(pread(fd,bytes.mutableBytes,bytes.length,0)!=st.st_size)return nil;
   rows=[NSPropertyListSerialization propertyListWithData:bytes options:0 format:NULL error:NULL];
   if(!LKUValidRows(rows))return nil;
  }
  if(!events.count)return rows;
  NSMutableArray *next=[rows mutableCopy];
  NSNumber *minute=@(time(NULL)/60);
  for(id item in events){
   if(![item isKindOfClass:NSArray.class] || [item count]!=2)return nil;
   [next addObject:@[minute,item[0],item[1]]];
   if(next.count>96)[next removeObjectAtIndex:0];
  }
  if(!LKUValidRows(next))return nil;
  NSData *data=[NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
  if(!data.length||data.length>16384||pwrite(fd,data.bytes,data.length,0)!=(ssize_t)data.length||ftruncate(fd,(off_t)data.length))return nil;
  return next;
 }@catch(NSException *exception){(void)exception;return nil;}
 @finally{close(fd);}
}
static inline dispatch_queue_t LKUJournalQueue(void){
 static dispatch_once_t once;static dispatch_queue_t queue;
 dispatch_once(&once,^{queue=dispatch_queue_create("com.local.systemkeyboardunifier.diagnostics",DISPATCH_QUEUE_SERIAL);});
 return queue;
}

#if TARGET_OS_IOS
#import "LocalSystemKeyboardUnifierPaths.h"
static inline NSArray *LKUJournal(NSArray *events,BOOL clear){
 NSString *prefs=local_systemkeyboardunifier_preferencesPath();
 if(!prefs.length)return nil;
 NSString *path=[prefs.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"com.local.systemkeyboardunifier.diagnostics019.plist"];
 if(!LKUCheckedFile(path,YES)){LKUResolveRoot(YES);return nil;}
 NSArray *result=LKUFileJournal(path,events,clear);
 if(!result)LKUResolveRoot(YES);
 return result;
}
#endif

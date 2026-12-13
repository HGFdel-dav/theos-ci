#import <Foundation/Foundation.h>
#import "LocalSystemKeyboardUnifierCloudCodec.h"
#include <assert.h>
#include <string.h>
#define Codec LocalSystemKeyboardUnifierCloudCodec
int main(void) { @autoreleasepool {
 assert([[Codec local_systemkeyboardunifier_query:@"NI HAO'ü"] isEqual:@"nihaov"]);
 assert([Codec local_systemkeyboardunifier_query:@"你好"]==nil);
 assert([Codec local_systemkeyboardunifier_query:@" "]==nil);
 assert([Codec local_systemkeyboardunifier_requestForProvider:@"unknown" query:@"ni"]==nil);
 assert([Codec local_systemkeyboardunifier_requestForProvider:@"baidu" query:@"ni&x=1"]==nil);
 NSURLRequest *b=[Codec local_systemkeyboardunifier_requestForProvider:@"baidu" query:@"ni"];
 assert([b.URL.scheme isEqual:@"https"] && [b.URL.host isEqual:@"olimenew.baidu.com"]);
 assert([b.HTTPMethod isEqual:@"GET"] && b.timeoutInterval==4);
 NSURLRequest *s=[Codec local_systemkeyboardunifier_requestForProvider:@"sogou" query:@"ni"];
 const uint8_t request[]={12,0,5,0,0,0,0,1,2,'n','i',13};
 assert([s.HTTPMethod isEqual:@"POST"] && s.HTTPBody.length==sizeof(request));
 assert(!memcmp(s.HTTPBody.bytes,request,sizeof(request)));
 NSString *json=@"{\"status\":\"T\",\"errno\":\"0\",\"result\":[[[\"你好\"]]]}";
 assert([[Codec local_systemkeyboardunifier_wordForProvider:@"baidu" data:[json dataUsingEncoding:NSUTF8StringEncoding]] isEqual:@"你好"]);
 for(NSString *bad in @[@"{}",@"[]",@"null",@"broken",@"{\"status\":\"T\",\"errno\":\"0\",\"result\":[]}"])
  assert([Codec local_systemkeyboardunifier_wordForProvider:@"baidu" data:[bad dataUsingEncoding:NSUTF8StringEncoding]]==nil);
 uint8_t response[26]={0};response[18]=1;response[20]=4;response[22]=0x60;response[23]=0x4f;response[24]=0x7d;response[25]=0x59;
 assert([[Codec local_systemkeyboardunifier_wordForProvider:@"sogou" data:[NSData dataWithBytes:response length:26]] isEqual:@"你好"]);
 for(NSUInteger n=0;n<26;n++) assert([Codec local_systemkeyboardunifier_wordForProvider:@"sogou" data:[NSData dataWithBytes:response length:n]]==nil);
 puts("PASS real Apple Foundation codec requests/JSON/UTF16/invalid/truncated; requests constructed only, never sent");
 } return 0; }

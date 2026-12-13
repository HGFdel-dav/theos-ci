#import "LocalSystemKeyboardUnifierCloudCodec.h"
@implementation LocalSystemKeyboardUnifierCloudCodec
+ (NSString *)local_systemkeyboardunifier_query:(NSString *)input {
 if(![input isKindOfClass:NSString.class]||!input.length||input.length>128)return nil;
 unichar units[128];[input getCharacters:units range:NSMakeRange(0,input.length)];char result[97];
 size_t n=local_systemkeyboardunifier_normalizePinyin(units,input.length,result,sizeof(result));
 return n?[[NSString alloc] initWithBytes:result length:n encoding:NSASCIIStringEncoding]:nil;
}
+ (NSURLRequest *)local_systemkeyboardunifier_requestForProvider:(NSString *)provider query:(NSString *)query {
 if(![[self local_systemkeyboardunifier_query:query] isEqualToString:query])return nil;
 if([provider isEqualToString:@"baidu"]){
  NSString *url=[@"https://olimenew.baidu.com/py?inputtype=py&resultcoding=utf-8&input=" stringByAppendingString:query];
  return [NSURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:4];
 }
 if(![provider isEqualToString:@"sogou"])return nil;
 NSData *ascii=[query dataUsingEncoding:NSASCIIStringEncoding];uint8_t buffer[106];
 size_t n=local_systemkeyboardunifier_sogouRequest(ascii.bytes,ascii.length,buffer,sizeof(buffer));if(!n)return nil;
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://shouji.sogou.com/web_ime/mobile.php?durtot=0&h=000000000000000&r=store_mf_wandoujia&v=3.7"] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:4];
 request.HTTPMethod=@"POST";request.HTTPBody=[NSData dataWithBytes:buffer length:n];return request;
}
+ (NSString *)local_systemkeyboardunifier_wordForProvider:(NSString *)provider data:(NSData *)data {
 if(![data isKindOfClass:NSData.class]||!data.length||data.length>65536)return nil;
 NSString *word=nil;
 if([provider isEqualToString:@"sogou"]){
  uint16_t chars[128];size_t n=0;if(!local_systemkeyboardunifier_sogouWord(data.bytes,data.length,chars,128,&n))return nil;
  word=[NSString stringWithCharacters:chars length:n];
 }else if([provider isEqualToString:@"baidu"]){
  id object=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
  if(![object isKindOfClass:NSDictionary.class]||![object[@"status"] isEqual:@"T"]||![object[@"errno"] isEqual:@"0"])return nil;
  id value=object[@"result"];
  for(NSUInteger i=0;i<3;i++){if(![value isKindOfClass:NSArray.class]||![value count])return nil;value=[value firstObject];}
  if([value isKindOfClass:NSString.class])word=value;
 }
 if(!word.length||word.length>128||[word rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound||
 ![word stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)return nil;
 return word;
}
@end

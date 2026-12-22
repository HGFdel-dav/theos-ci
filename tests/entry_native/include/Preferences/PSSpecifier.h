#import <Foundation/Foundation.h>
@interface PSSpecifier : NSObject
@property(nonatomic,copy) NSString *name;
@property(nonatomic,strong) NSMutableDictionary *values;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

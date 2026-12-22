#import <Foundation/Foundation.h>

// Foundation-only stand-ins for macOS tests of the exact entry factory source.
// They do not simulate UIKit navigation or claim iOS runtime compatibility.
@interface PSListController : NSObject {
@protected
    NSMutableArray *_specifiers;
}
- (NSMutableArray *)specifiers;
- (id)initForContentSize:(NSSize)size;
- (id)bundle; // Test substitute, not UIKit or an installed NSBundle.
@end

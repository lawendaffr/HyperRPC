#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface HRAppIconProvider : NSObject

+ (NSImage *)loadMenuBarIcon;
+ (NSImage *)loadAppIcon;

@end

NS_ASSUME_NONNULL_END

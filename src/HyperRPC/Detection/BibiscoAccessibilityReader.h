#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface HRBibiscoDomSnapshot : NSObject
@property (nonatomic, copy, readonly, nullable) NSString *routePath;
@property (nonatomic, copy, readonly, nullable) NSString *pageHeading;

- (instancetype)initWithRoutePath:(nullable NSString *)routePath
                      pageHeading:(nullable NSString *)pageHeading;
@end

/// Queries Bibisco's Electron/Chromium renderer via macOS Accessibility (AXUIElement)
/// on an isolated serial dispatch queue with strict timeouts so AX calls never block polling.
@interface HRBibiscoAccessibilityReader : NSObject

- (nullable HRBibiscoDomSnapshot *)tryQueryProcess:(pid_t)pid;
- (void)shutdown;

/// Extracts AngularJS hashbang route from Electron file:// URL (e.g. #!/chapters/3/scenes/7/edit?foo=bar).
+ (nullable NSString *)extractAngularHashRouteFromUrl:(nullable NSString *)url;

@end

NS_ASSUME_NONNULL_END

#import <Cocoa/Cocoa.h>
#import "../Configuration/SettingsService.h"
#import "../Services/PresenceOrchestrator.h"

NS_ASSUME_NONNULL_BEGIN

/// Headless macOS menu bar host (LSUIElement — zero Dock icon / Cmd+Tab footprint).
@interface HRMenuBarController : NSObject <NSMenuDelegate>

- (instancetype)initWithSettingsService:(HRSettingsService *)settingsService
                           orchestrator:(HRPresenceOrchestrator *)orchestrator NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)showSettingsWindow;
- (void)shutdown;

@end

NS_ASSUME_NONNULL_END

#import <Cocoa/Cocoa.h>
#import "../Configuration/SettingsService.h"
#import "../Services/PresenceOrchestrator.h"

NS_ASSUME_NONNULL_BEGIN

/// Native macOS Settings window (AppKit, compatible with macOS 10.12 - macOS 26+).
/// Mirroring Windows HyperRPC's 3-tab layout (General & Apps, Status Format, Discord Config)
/// plus a macOS Accessibility permission helper.
@interface HRSettingsWindowController : NSWindowController <NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate>

@property (nonatomic, copy, nullable) void (^onWindowClosed)(void);

- (instancetype)initWithSettingsService:(HRSettingsService *)settingsService
                           orchestrator:(HRPresenceOrchestrator *)orchestrator NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithWindow:(nullable NSWindow *)window NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

- (void)showAndFocus;

@end

NS_ASSUME_NONNULL_END

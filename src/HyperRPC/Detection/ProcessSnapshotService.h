#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface HRTopLevelWindowInfo : NSObject
@property (nonatomic, assign, readonly) uint32_t windowNumber;
@property (nonatomic, assign, readonly) pid_t processId;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *roleOrClass;

- (instancetype)initWithWindowNumber:(uint32_t)windowNumber
                           processId:(pid_t)processId
                               title:(NSString *)title
                         roleOrClass:(NSString *)roleOrClass;
@end

@interface HRProcessMetadata : NSObject
@property (nonatomic, assign, readonly) pid_t processId;
@property (nonatomic, copy, readonly) NSString *executablePath;
@property (nonatomic, copy, readonly) NSString *executableName;
@property (nonatomic, copy, readonly) NSString *bundleIdentifier;
@property (nonatomic, copy, readonly) NSString *bundlePath;
@property (nonatomic, copy, readonly) NSString *productName;

- (instancetype)initWithProcessId:(pid_t)processId
                   executablePath:(NSString *)executablePath
                   executableName:(NSString *)executableName
                 bundleIdentifier:(NSString *)bundleIdentifier
                       bundlePath:(NSString *)bundlePath
                      productName:(NSString *)productName;
@end

@interface HRGuiProcessEntry : NSObject
@property (nonatomic, strong, readonly) HRProcessMetadata *metadata;
@property (nonatomic, copy, readonly) NSArray<HRTopLevelWindowInfo *> *windows;

- (instancetype)initWithMetadata:(HRProcessMetadata *)metadata
                         windows:(NSArray<HRTopLevelWindowInfo *> *)windows;
@end

@interface HRSystemWindowSnapshot : NSObject
@property (nonatomic, assign, readonly) pid_t foregroundProcessId;
@property (nonatomic, copy, readonly) NSArray<HRGuiProcessEntry *> *processes;

- (instancetype)initWithForegroundProcessId:(pid_t)foregroundProcessId
                                  processes:(NSArray<HRGuiProcessEntry *> *)processes;
@end

/// Captures running GUI applications and top-level windows across macOS 10.12 - macOS 26+.
/// Combines NSWorkspace, CGWindowListCopyWindowInfo, proc_pidpath, and Accessibility (AXUIElement)
/// for candidate apps so window titles work seamlessly across both older and newer macOS versions.
@interface HRProcessSnapshotService : NSObject

- (HRSystemWindowSnapshot *)capture;

/// Returns YES if macOS Accessibility permission is granted (needed on macOS 10.15+ for
/// reading window titles without Screen Recording and for Bibisco Electron DOM inspection).
+ (BOOL)isAccessibilityTrusted;

/// Prompts macOS Accessibility permission dialog once (if not already granted).
+ (BOOL)requestAccessibilityIfNeededWithPrompt:(BOOL)prompt;

@end

NS_ASSUME_NONNULL_END

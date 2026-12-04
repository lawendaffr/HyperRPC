#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Manages macOS per-user auto-start via ~/Library/LaunchAgents/com.lawendaffr.hyperrpc.plist.
/// Compatible with all macOS versions from 10.12 Sierra through macOS 15+ without admin elevation.
@interface HRLaunchAgentManager : NSObject

+ (NSString *)plistPath;
+ (BOOL)isStartupEnabled;
+ (BOOL)setStartupEnabled:(BOOL)enable;

/// Exposed for deterministic unit testing with a custom plist path & executable path.
+ (BOOL)isStartupEnabledAtPath:(NSString *)plistPath;
+ (BOOL)setStartupEnabled:(BOOL)enable atPath:(NSString *)plistPath executablePath:(nullable NSString *)executablePath;

@end

NS_ASSUME_NONNULL_END

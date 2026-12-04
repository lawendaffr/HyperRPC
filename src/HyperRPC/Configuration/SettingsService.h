#import <Foundation/Foundation.h>
#import "AppSettings.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const HRSettingsDidChangeNotification;

/// Thread-safe configuration manager that automatically initializes
/// ~/Library/Application Support/HyperRPC/config.json on first run.
@interface HRSettingsService : NSObject

@property (nonatomic, copy, readonly) NSString *configFilePath;
@property (nonatomic, copy, readonly) HRAppSettings *currentSettings;

- (instancetype)initWithConfigFilePath:(nullable NSString *)configFilePath NS_DESIGNATED_INITIALIZER;
- (instancetype)init;

- (void)reload;
- (void)save:(HRAppSettings *)newSettings;
- (void)setApp:(HRAppKind)kind enabled:(BOOL)enabled;

+ (NSString *)defaultAppSupportDirectory;

@end

NS_ASSUME_NONNULL_END

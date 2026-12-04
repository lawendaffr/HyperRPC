#import "SettingsService.h"

NSNotificationName const HRSettingsDidChangeNotification = @"HRSettingsDidChangeNotification";

@interface HRSettingsService ()
@property (nonatomic, strong) NSLock *syncLock;
@property (nonatomic, strong) HRAppSettings *storedSettings;
@end

@implementation HRSettingsService

+ (NSString *)defaultAppSupportDirectory {
    NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = paths.firstObject ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"];
    return [base stringByAppendingPathComponent:@"HyperRPC"];
}

- (instancetype)init {
    return [self initWithConfigFilePath:nil];
}

- (instancetype)initWithConfigFilePath:(nullable NSString *)configFilePath {
    self = [super init];
    if (self) {
        _syncLock = [[NSLock alloc] init];
        _storedSettings = [[HRAppSettings alloc] init];

        if (configFilePath.length > 0) {
            _configFilePath = [configFilePath copy];
        } else {
            NSString *dir = [HRSettingsService defaultAppSupportDirectory];
            [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                      withIntermediateDirectories:YES
                                                       attributes:nil
                                                            error:nil];
            _configFilePath = [dir stringByAppendingPathComponent:@"config.json"];
        }

        [self reload];
    }
    return self;
}

- (HRAppSettings *)currentSettings {
    [self.syncLock lock];
    HRAppSettings *snapshot = [self.storedSettings copy];
    [self.syncLock unlock];
    return snapshot;
}

- (void)reload {
    HRAppSettings *loaded = [self loadOrCreateConfig];
    [self.syncLock lock];
    self.storedSettings = loaded;
    [self.syncLock unlock];
}

- (void)save:(HRAppSettings *)newSettings {
    HRAppSettings *normalized = [newSettings copy];
    [normalized normalize];

    [self writeSettingsToDisk:normalized];

    [self.syncLock lock];
    self.storedSettings = [normalized copy];
    [self.syncLock unlock];

    [[NSNotificationCenter defaultCenter] postNotificationName:HRSettingsDidChangeNotification object:self];
}

- (void)setApp:(HRAppKind)kind enabled:(BOOL)enabled {
    HRAppSettings *updated = self.currentSettings;
    switch (kind) {
        case HRAppKindDaVinciResolve:
            updated.enableDaVinciResolve = enabled;
            break;
        case HRAppKindBibisco:
            updated.enableBibisco = enabled;
            break;
        case HRAppKindWorldPainter:
            updated.enableWorldPainter = enabled;
            break;
    }
    [self save:updated];
}

- (HRAppSettings *)loadOrCreateConfig {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:self.configFilePath]) {
        NSData *data = [NSData dataWithContentsOfFile:self.configFilePath];
        if (data.length > 0) {
            NSError *err = nil;
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
            if (!err && [obj isKindOfClass:[NSDictionary class]]) {
                return [HRAppSettings fromJSONDictionary:(NSDictionary *)obj];
            }
        }
    }

    HRAppSettings *defaults = [[HRAppSettings alloc] init];
    [defaults normalize];
    [self writeSettingsToDisk:defaults];
    return defaults;
}

- (void)writeSettingsToDisk:(HRAppSettings *)settings {
    NSString *dir = [self.configFilePath stringByDeletingLastPathComponent];
    if (dir.length > 0) {
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }

    NSDictionary *dict = [settings toJSONDictionary];
    NSJSONWritingOptions opts = NSJSONWritingPrettyPrinted;
    if (@available(macOS 10.13, *)) {
        opts |= NSJSONWritingSortedKeys;
    }

    NSError *err = nil;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:dict options:opts error:&err];
    if (!err && jsonData) {
        [jsonData writeToFile:self.configFilePath atomically:YES];
    }
}

@end

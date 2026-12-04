#import "LaunchAgentManager.h"

static NSString *const HRLaunchAgentLabel = @"com.lawendaffr.hyperrpc";

@implementation HRLaunchAgentManager

+ (NSString *)plistPath {
    NSString *launchAgentsDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents"];
    return [launchAgentsDir stringByAppendingPathComponent:@"com.lawendaffr.hyperrpc.plist"];
}

+ (BOOL)isStartupEnabled {
    return [self isStartupEnabledAtPath:[self plistPath]];
}

+ (BOOL)isStartupEnabledAtPath:(NSString *)plistPath {
    if (plistPath.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:plistPath]) {
        return NO;
    }

    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return NO;
    }

    NSNumber *runAtLoad = dict[@"RunAtLoad"];
    NSArray *args = dict[@"ProgramArguments"];
    return [runAtLoad isKindOfClass:[NSNumber class]] && runAtLoad.boolValue &&
           [args isKindOfClass:[NSArray class]] && args.count > 0;
}

+ (BOOL)setStartupEnabled:(BOOL)enable {
    NSString *exePath = [[NSBundle mainBundle] executablePath];
    if (exePath.length == 0) {
        NSArray<NSString *> *args = [[NSProcessInfo processInfo] arguments];
        if (args.count > 0) {
            exePath = args[0];
        }
    }
    return [self setStartupEnabled:enable atPath:[self plistPath] executablePath:exePath];
}

+ (BOOL)setStartupEnabled:(BOOL)enable atPath:(NSString *)plistPath executablePath:(nullable NSString *)executablePath {
    NSFileManager *fm = [NSFileManager defaultManager];

    if (!enable) {
        if (![fm fileExistsAtPath:plistPath]) {
            return YES;
        }
        return [fm removeItemAtPath:plistPath error:nil];
    }

    if (executablePath.length == 0) {
        return NO;
    }

    NSString *dir = [plistPath stringByDeletingLastPathComponent];
    if (dir.length > 0) {
        if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]) {
            return NO;
        }
    }

    NSDictionary *plist = @{
        @"Label": HRLaunchAgentLabel,
        @"ProgramArguments": @[executablePath],
        @"RunAtLoad": @YES,
        @"KeepAlive": @NO,
        @"ProcessType": @"Interactive",
    };

    NSError *err = nil;
    NSData *xmlData = [NSPropertyListSerialization dataWithPropertyList:plist
                                                                 format:NSPropertyListXMLFormat_v1_0
                                                                options:0
                                                                  error:&err];
    if (err || !xmlData) {
        return NO;
    }

    return [xmlData writeToFile:plistPath atomically:YES];
}

@end

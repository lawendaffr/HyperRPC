#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Supported creative applications monitored by HyperRPC.
typedef NS_ENUM(NSInteger, HRAppKind) {
    HRAppKindDaVinciResolve = 0,
    HRAppKindBibisco = 1,
    HRAppKindWorldPainter = 2,
};

static inline NSString *HRAppKindToKey(HRAppKind kind) {
    switch (kind) {
        case HRAppKindDaVinciResolve: return @"DaVinciResolve";
        case HRAppKindBibisco:        return @"Bibisco";
        case HRAppKindWorldPainter:   return @"WorldPainter";
    }
    return @"DaVinciResolve";
}

static inline BOOL HRAppKindFromKey(NSString *key, HRAppKind *outKind) {
    if (![key isKindOfClass:[NSString class]]) {
        return NO;
    }
    if ([key caseInsensitiveCompare:@"DaVinciResolve"] == NSOrderedSame) {
        if (outKind) *outKind = HRAppKindDaVinciResolve;
        return YES;
    }
    if ([key caseInsensitiveCompare:@"Bibisco"] == NSOrderedSame) {
        if (outKind) *outKind = HRAppKindBibisco;
        return YES;
    }
    if ([key caseInsensitiveCompare:@"WorldPainter"] == NSOrderedSame) {
        if (outKind) *outKind = HRAppKindWorldPainter;
        return YES;
    }
    return NO;
}

static inline NSString *HRAppKindDisplayName(HRAppKind kind) {
    switch (kind) {
        case HRAppKindDaVinciResolve: return @"DaVinci Resolve";
        case HRAppKindBibisco:        return @"bibisco";
        case HRAppKindWorldPainter:   return @"WorldPainter";
    }
    return @"Unknown";
}

NS_ASSUME_NONNULL_END

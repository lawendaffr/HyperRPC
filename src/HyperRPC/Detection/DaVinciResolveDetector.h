#import <Foundation/Foundation.h>
#import "ActiveAppActivity.h"
#import "ProcessSnapshotService.h"

NS_ASSUME_NONNULL_BEGIN

/// Version-independent detector for Blackmagic Design DaVinci Resolve (Free & Studio, all versions).
@interface HRDaVinciResolveDetector : NSObject <HRAppDetector>

+ (BOOL)isResolveProcess:(HRProcessMetadata *)meta;

/// Parses a DaVinci Resolve top-level window title.
/// Returns YES if the title belongs to Resolve; outProjectName is non-nil when editing a project,
/// or nil when in Project Manager / splash.
+ (BOOL)tryParseWindowTitle:(nullable NSString *)rawTitle projectName:(NSString * _Nullable * _Nullable)outProjectName;

@end

NS_ASSUME_NONNULL_END

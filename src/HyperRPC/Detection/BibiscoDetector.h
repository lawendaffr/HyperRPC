#import <Foundation/Foundation.h>
#import "ActiveAppActivity.h"
#import "ProcessSnapshotService.h"
#import "BibiscoProjectReader.h"
#import "BibiscoAccessibilityReader.h"

NS_ASSUME_NONNULL_BEGIN

/// Version-independent detector for Bibisco (Community & Supporters editions, any macOS app bundle).
/// Combines live Electron Accessibility route/DOM heading inspection with Bibisco's LokiJS project database.
@interface HRBibiscoDetector : NSObject <HRAppDetector>

- (instancetype)initWithProjectReader:(nullable HRBibiscoProjectReader *)projectReader
                  accessibilityReader:(nullable HRBibiscoAccessibilityReader *)axReader NS_DESIGNATED_INITIALIZER;
- (instancetype)init;

+ (BOOL)isBibiscoProcess:(HRProcessMetadata *)meta;
+ (BOOL)isNonProjectRoute:(nullable NSString *)route;

+ (HRActiveAppActivity *)resolveActivityWithPid:(pid_t)pid
                                            dom:(nullable HRBibiscoDomSnapshot *)dom
                                        project:(nullable HRBibiscoProjectData *)project
                                 cachedPageName:(NSString * _Nullable * _Nullable)cachedPageName;

+ (nullable NSString *)resolvePageNameForRoute:(nullable NSString *)route
                                    domHeading:(nullable NSString *)domHeading
                                       project:(HRBibiscoProjectData *)project;

@end

NS_ASSUME_NONNULL_END

#import <Foundation/Foundation.h>
#import "ActiveAppActivity.h"
#import "ProcessSnapshotService.h"

NS_ASSUME_NONNULL_BEGIN

/// Version-independent detector for WorldPainter (macOS install4j .app bundle or direct java process).
/// Parses the exact JFrame title produced by org.pepsoft.worldpainter.App.setTitle.
@interface HRWorldPainterDetector : NSObject <HRAppDetector>

+ (BOOL)isWorldPainterProcess:(HRProcessMetadata *)meta;
+ (BOOL)isJavaHostProcess:(HRProcessMetadata *)meta;

/// Parses WorldPainter JFrame window titles across versions:
/// - 2.x: "WorldPainter - {worldName} - {dimensionName}" (+ optional " [SNAPSHOT]" / " [SAFE MODE]")
/// - 1.x: "WorldPainter - {worldName}"
/// - Idle: "WorldPainter"
+ (BOOL)tryParseWindowTitle:(nullable NSString *)rawTitle
                    mapName:(NSString * _Nullable * _Nullable)outMapName
              dimensionName:(NSString * _Nullable * _Nullable)outDimensionName;

@end

NS_ASSUME_NONNULL_END

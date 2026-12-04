#import "WorldPainterDetector.h"

@implementation HRWorldPainterDetector

- (HRAppKind)kind {
    return HRAppKindWorldPainter;
}

- (nullable HRActiveAppActivity *)detectInSnapshot:(HRSystemWindowSnapshot *)snapshot {
    for (HRGuiProcessEntry *entry in snapshot.processes) {
        BOOL isKnownLauncher = [HRWorldPainterDetector isWorldPainterProcess:entry.metadata];
        BOOL isJavaHost = [HRWorldPainterDetector isJavaHostProcess:entry.metadata];
        if (!isKnownLauncher && !isJavaHost) {
            continue;
        }

        // Prioritize standard main windows (AXStandardWindow / SunAwtFrame) over modal dialogs
        NSArray<HRTopLevelWindowInfo *> *orderedWindows = [entry.windows sortedArrayUsingComparator:^NSComparisonResult(HRTopLevelWindowInfo *a, HRTopLevelWindowInfo *b) {
            BOOL aMain = [a.roleOrClass isEqualToString:@"AXStandardWindow"] || [a.roleOrClass isEqualToString:@"SunAwtFrame"];
            BOOL bMain = [b.roleOrClass isEqualToString:@"AXStandardWindow"] || [b.roleOrClass isEqualToString:@"SunAwtFrame"];
            if (aMain == bMain) return NSOrderedSame;
            return aMain ? NSOrderedAscending : NSOrderedDescending;
        }];

        HRActiveAppActivity *idleCandidate = nil;
        BOOL sawAnyTitledWindow = NO;

        for (HRTopLevelWindowInfo *window in orderedWindows) {
            if (window.title.length > 0) {
                sawAnyTitledWindow = YES;
            }

            NSString *mapName = nil;
            NSString *dimensionName = nil;
            BOOL isWpTitle = [HRWorldPainterDetector tryParseWindowTitle:window.title
                                                                 mapName:&mapName
                                                           dimensionName:&dimensionName];
            if (!isWpTitle) {
                continue;
            }

            if (mapName.length > 0) {
                return [[HRActiveAppActivity alloc] initWithApp:HRAppKindWorldPainter
                                                      processId:entry.metadata.processId
                                                  isEditingItem:YES
                                                    primaryItem:mapName
                                               secondaryContext:dimensionName];
            }

            if (!idleCandidate) {
                idleCandidate = [[HRActiveAppActivity alloc] initWithApp:HRAppKindWorldPainter
                                                               processId:entry.metadata.processId
                                                           isEditingItem:NO
                                                             primaryItem:nil
                                                        secondaryContext:@"Main Window"];
            }
        }

        if (idleCandidate) {
            return idleCandidate;
        }

        // If the dedicated WorldPainter app bundle is running with a visible window whose title
        // cannot be read yet due to macOS 10.15+ permissions, still report it as idle.
        if (isKnownLauncher && !sawAnyTitledWindow && entry.windows.count > 0) {
            return [[HRActiveAppActivity alloc] initWithApp:HRAppKindWorldPainter
                                                  processId:entry.metadata.processId
                                              isEditingItem:NO
                                                primaryItem:nil
                                           secondaryContext:@"Main Window"];
        }
    }

    return nil;
}

+ (BOOL)isWorldPainterProcess:(HRProcessMetadata *)meta {
    NSString *exe = meta.executableName.lowercaseString ?: @"";
    NSString *prod = meta.productName.lowercaseString ?: @"";
    NSString *bid = meta.bundleIdentifier.lowercaseString ?: @"";
    NSString *bpath = meta.bundlePath.lowercaseString ?: @"";
    NSString *epath = meta.executablePath.lowercaseString ?: @"";

    if ([exe containsString:@"uninstall"] ||
        [exe containsString:@"update_"] ||
        [exe hasPrefix:@"wpscript"]) {
        return NO;
    }

    return [exe hasPrefix:@"worldpainter"] ||
           [prod containsString:@"worldpainter"] ||
           [bid containsString:@"worldpainter"] ||
           [bid containsString:@"pepsoft"] ||
           [bpath containsString:@"worldpainter.app"] ||
           [epath containsString:@"worldpainter.app"];
}

+ (BOOL)isJavaHostProcess:(HRProcessMetadata *)meta {
    NSString *exe = meta.executableName.lowercaseString ?: @"";
    return [exe isEqualToString:@"java"] ||
           [exe isEqualToString:@"javaw"] ||
           [exe isEqualToString:@"java.exe"] ||
           [exe isEqualToString:@"javaw.exe"] ||
           [exe isEqualToString:@"javaapplicationstub"];
}

+ (BOOL)tryParseWindowTitle:(nullable NSString *)rawTitle
                    mapName:(NSString * _Nullable * _Nullable)outMapName
              dimensionName:(NSString * _Nullable * _Nullable)outDimensionName {
    if (outMapName) *outMapName = nil;
    if (outDimensionName) *outDimensionName = nil;

    if (![rawTitle isKindOfClass:[NSString class]]) {
        return NO;
    }

    NSString *span = [rawTitle stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (span.length < 12 || ![[span substringToIndex:12] isEqualToString:@"WorldPainter"]) {
        // Case-insensitive prefix check
        if (span.length < 12 || [[span substringToIndex:12] caseInsensitiveCompare:@"WorldPainter"] != NSOrderedSame) {
            return NO;
        }
    }

    // Strip trailing mode badges appended by org.pepsoft.worldpainter.App.setTitle
    BOOL strippedBadge = YES;
    while (strippedBadge) {
        strippedBadge = NO;
        if (span.length >= 11 && [[span substringFromIndex:span.length - 11] caseInsensitiveCompare:@"[SAFE MODE]"] == NSOrderedSame) {
            span = [[span substringToIndex:span.length - 11] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            strippedBadge = YES;
        } else if (span.length >= 10 && [[span substringFromIndex:span.length - 10] caseInsensitiveCompare:@"[SNAPSHOT]"] == NSOrderedSame) {
            span = [[span substringToIndex:span.length - 10] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            strippedBadge = YES;
        } else if ([span hasSuffix:@"[*]"]) {
            span = [[span substringToIndex:span.length - 3] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            strippedBadge = YES;
        } else if ([span hasSuffix:@" *"]) {
            span = [[span substringToIndex:span.length - 2] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            strippedBadge = YES;
        }
    }

    if ([span caseInsensitiveCompare:@"WorldPainter"] == NSOrderedSame) {
        return YES;
    }

    NSString *afterApp = [[span substringFromIndex:12] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (afterApp.length == 0 || [afterApp characterAtIndex:0] != '-') {
        return NO;
    }

    NSString *remainder = [[afterApp substringFromIndex:1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (remainder.length == 0) {
        return YES;
    }

    NSString *mapPart = nil;
    NSString *dimensionPart = nil;

    NSRange lastSep = [remainder rangeOfString:@" - " options:NSBackwardsSearch];
    if (lastSep.location != NSNotFound && lastSep.location > 0) {
        mapPart = [[remainder substringToIndex:lastSep.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *dim = [[remainder substringFromIndex:NSMaxRange(lastSep)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (dim.length > 0) {
            dimensionPart = dim;
        }
    } else {
        mapPart = remainder;
    }

    if (mapPart.length > 6 && [[mapPart substringFromIndex:mapPart.length - 6] caseInsensitiveCompare:@".world"] == NSOrderedSame) {
        mapPart = [[mapPart substringToIndex:mapPart.length - 6] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }

    if (mapPart.length > 0) {
        if (outMapName) *outMapName = mapPart;
        if (outDimensionName) *outDimensionName = dimensionPart;
    }

    return YES;
}

@end

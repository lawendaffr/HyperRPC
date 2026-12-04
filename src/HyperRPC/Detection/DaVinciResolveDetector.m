#import "DaVinciResolveDetector.h"

@implementation HRDaVinciResolveDetector

- (HRAppKind)kind {
    return HRAppKindDaVinciResolve;
}

+ (NSRegularExpression *)resolveProjectTitleRegex {
    static NSRegularExpression *regex = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"^DaVinci\\s+Resolve(?:\\s+Studio)?(?:\\s+by\\s+Blackmagic\\s+Design)?\\s+-\\s+(.+?)$"
                                                          options:NSRegularExpressionCaseInsensitive
                                                            error:nil];
    });
    return regex;
}

- (nullable HRActiveAppActivity *)detectInSnapshot:(HRSystemWindowSnapshot *)snapshot {
    for (HRGuiProcessEntry *entry in snapshot.processes) {
        if (![HRDaVinciResolveDetector isResolveProcess:entry.metadata]) {
            continue;
        }

        HRActiveAppActivity *bestIdle = nil;
        BOOL sawAnyTitledWindow = NO;

        for (HRTopLevelWindowInfo *window in entry.windows) {
            if (window.title.length > 0) {
                sawAnyTitledWindow = YES;
            }

            NSString *projectName = nil;
            BOOL matched = [HRDaVinciResolveDetector tryParseWindowTitle:window.title projectName:&projectName];
            if (!matched) {
                continue;
            }

            if (projectName.length > 0) {
                return [[HRActiveAppActivity alloc] initWithApp:HRAppKindDaVinciResolve
                                                      processId:entry.metadata.processId
                                                  isEditingItem:YES
                                                    primaryItem:projectName
                                               secondaryContext:nil];
            }

            if (!bestIdle) {
                bestIdle = [[HRActiveAppActivity alloc] initWithApp:HRAppKindDaVinciResolve
                                                          processId:entry.metadata.processId
                                                      isEditingItem:NO
                                                        primaryItem:nil
                                                   secondaryContext:@"In Project Manager"];
            }
        }

        if (bestIdle) {
            return bestIdle;
        }

        // On macOS 10.15+ if Resolve is running with visible windows but Accessibility/Screen Recording
        // hasn't been granted yet, titles are empty; still report Resolve as open/idle.
        if (!sawAnyTitledWindow && entry.windows.count > 0) {
            return [[HRActiveAppActivity alloc] initWithApp:HRAppKindDaVinciResolve
                                                  processId:entry.metadata.processId
                                              isEditingItem:NO
                                                primaryItem:nil
                                           secondaryContext:@"In Project Manager"];
        }
    }

    return nil;
}

+ (BOOL)isResolveProcess:(HRProcessMetadata *)meta {
    NSString *exe = meta.executableName ?: @"";
    NSString *prod = meta.productName ?: @"";
    NSString *bid = meta.bundleIdentifier ?: @"";

    // Exclude helper tools & panel daemons
    NSArray<NSString *> *excluded = @[@"welcome", @"panel", @"crash", @"installer", @"capture", @"rendernode", @"dpdecoder", @"fuscript", @"projectserver"];
    NSString *exeLower = exe.lowercaseString;
    NSString *bidLower = bid.lowercaseString;
    for (NSString *bad in excluded) {
        if ([exeLower containsString:bad] || [bidLower containsString:bad]) {
            return NO;
        }
    }

    if ([exe caseInsensitiveCompare:@"Resolve"] == NSOrderedSame ||
        [exe caseInsensitiveCompare:@"Resolve.exe"] == NSOrderedSame) {
        return YES;
    }

    if ([bidLower hasPrefix:@"com.blackmagic-design.davinciresolve"]) {
        return YES;
    }

    if ([prod.lowercaseString hasPrefix:@"davinci resolve"]) {
        return YES;
    }

    return NO;
}

+ (BOOL)tryParseWindowTitle:(nullable NSString *)rawTitle projectName:(NSString * _Nullable * _Nullable)outProjectName {
    if (outProjectName) *outProjectName = nil;
    if (![rawTitle isKindOfClass:[NSString class]]) {
        return NO;
    }

    NSString *title = [rawTitle stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (title.length == 0) {
        return NO;
    }

    NSRegularExpression *regex = [self resolveProjectTitleRegex];
    NSTextCheckingResult *match = [regex firstMatchInString:title options:0 range:NSMakeRange(0, title.length)];
    if (match && match.numberOfRanges >= 2) {
        NSString *captured = [title substringWithRange:[match rangeAtIndex:1]];
        NSString *cleaned = [self cleanProjectName:captured];
        if (cleaned.length > 0 && [cleaned caseInsensitiveCompare:@"Project Manager"] != NSOrderedSame) {
            if (outProjectName) *outProjectName = cleaned;
            return YES;
        }
        return YES;
    }

    if ([title caseInsensitiveCompare:@"Project Manager"] == NSOrderedSame ||
        [title caseInsensitiveCompare:@"DaVinci Resolve"] == NSOrderedSame ||
        [title caseInsensitiveCompare:@"DaVinci Resolve Studio"] == NSOrderedSame) {
        return YES;
    }

    return NO;
}

+ (NSString *)cleanProjectName:(NSString *)value {
    NSString *s = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s hasSuffix:@" [*]"]) {
        s = [[s substringToIndex:s.length - 4] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    } else if ([s hasSuffix:@" *"]) {
        s = [[s substringToIndex:s.length - 2] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    } else if (s.length >= 8 && [[s substringFromIndex:s.length - 8] caseInsensitiveCompare:@"[Edited]"] == NSOrderedSame) {
        s = [[s substringToIndex:s.length - 8] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    return s;
}

@end

#import "ProcessSnapshotService.h"
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ApplicationServices/ApplicationServices.h>
#import <libproc.h>

@implementation HRTopLevelWindowInfo

- (instancetype)initWithWindowNumber:(uint32_t)windowNumber
                           processId:(pid_t)processId
                               title:(NSString *)title
                         roleOrClass:(NSString *)roleOrClass {
    self = [super init];
    if (self) {
        _windowNumber = windowNumber;
        _processId = processId;
        _title = [title copy] ?: @"";
        _roleOrClass = [roleOrClass copy] ?: @"";
    }
    return self;
}

@end

@implementation HRProcessMetadata

- (instancetype)initWithProcessId:(pid_t)processId
                   executablePath:(NSString *)executablePath
                   executableName:(NSString *)executableName
                 bundleIdentifier:(NSString *)bundleIdentifier
                       bundlePath:(NSString *)bundlePath
                      productName:(NSString *)productName {
    self = [super init];
    if (self) {
        _processId = processId;
        _executablePath = [executablePath copy] ?: @"";
        _executableName = [executableName copy] ?: @"";
        _bundleIdentifier = [bundleIdentifier copy] ?: @"";
        _bundlePath = [bundlePath copy] ?: @"";
        _productName = [productName copy] ?: @"";
    }
    return self;
}

@end

@implementation HRGuiProcessEntry

- (instancetype)initWithMetadata:(HRProcessMetadata *)metadata
                         windows:(NSArray<HRTopLevelWindowInfo *> *)windows {
    self = [super init];
    if (self) {
        _metadata = metadata;
        _windows = [windows copy] ?: @[];
    }
    return self;
}

@end

@implementation HRSystemWindowSnapshot

- (instancetype)initWithForegroundProcessId:(pid_t)foregroundProcessId
                                  processes:(NSArray<HRGuiProcessEntry *> *)processes {
    self = [super init];
    if (self) {
        _foregroundProcessId = foregroundProcessId;
        _processes = [processes copy] ?: @[];
    }
    return self;
}

@end

@interface HRProcessSnapshotService ()
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, HRProcessMetadata *> *metadataCache;
@end

@implementation HRProcessSnapshotService

- (instancetype)init {
    self = [super init];
    if (self) {
        _metadataCache = [NSMutableDictionary dictionary];
    }
    return self;
}

+ (BOOL)isAccessibilityTrusted {
    return AXIsProcessTrusted() ? YES : NO;
}

+ (BOOL)requestAccessibilityIfNeededWithPrompt:(BOOL)prompt {
    if (!prompt) {
        return AXIsProcessTrusted() ? YES : NO;
    }
    NSDictionary *options = @{ (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES };
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options) ? YES : NO;
}

- (HRSystemWindowSnapshot *)capture {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    pid_t foregroundPid = workspace.frontmostApplication.processIdentifier;

    // 1. Index running GUI applications from NSWorkspace
    NSMutableDictionary<NSNumber *, NSRunningApplication *> *runningByPid = [NSMutableDictionary dictionary];
    for (NSRunningApplication *app in workspace.runningApplications) {
        if (app.processIdentifier > 0 && !app.terminated) {
            runningByPid[@(app.processIdentifier)] = app;
        }
    }

    // 2. Capture normal-layer windows via CoreGraphics (works without permissions on 10.12-10.14
    //    and provides window ownership/existence on 10.15+)
    NSMutableDictionary<NSNumber *, NSMutableArray<HRTopLevelWindowInfo *> *> *windowsByPid = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSString *> *ownerNameByPid = [NSMutableDictionary dictionary];

    CFArrayRef rawList = CGWindowListCopyWindowInfo(
        kCGWindowListOptionAll | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID);
    if (rawList) {
        NSArray *windowDicts = CFBridgingRelease(rawList);
        for (NSDictionary *info in windowDicts) {
            NSNumber *layerNum = info[(__bridge NSString *)kCGWindowLayer];
            if (layerNum && layerNum.integerValue != 0) {
                continue;
            }

            NSNumber *pidNum = info[(__bridge NSString *)kCGWindowOwnerPID];
            if (!pidNum || pidNum.intValue <= 0) {
                continue;
            }

            NSString *ownerName = info[(__bridge NSString *)kCGWindowOwnerName];
            if ([ownerName isKindOfClass:[NSString class]] && ownerName.length > 0 && !ownerNameByPid[pidNum]) {
                ownerNameByPid[pidNum] = ownerName;
            }

            NSString *title = info[(__bridge NSString *)kCGWindowName];
            if (![title isKindOfClass:[NSString class]]) {
                title = @"";
            }

            NSNumber *winNum = info[(__bridge NSString *)kCGWindowNumber];
            uint32_t wid = winNum ? winNum.unsignedIntValue : 0;

            NSMutableArray<HRTopLevelWindowInfo *> *list = windowsByPid[pidNum];
            if (!list) {
                list = [NSMutableArray array];
                windowsByPid[pidNum] = list;
            }

            [list addObject:[[HRTopLevelWindowInfo alloc] initWithWindowNumber:wid
                                                                     processId:pidNum.intValue
                                                                         title:title
                                                                   roleOrClass:@"CGWindow"]];
        }
    }

    // 3. Union all relevant PIDs (NSWorkspace apps + CGWindowList owners)
    NSMutableSet<NSNumber *> *allPids = [NSMutableSet setWithArray:runningByPid.allKeys];
    [allPids addObjectsFromArray:windowsByPid.allKeys];

    BOOL axTrusted = AXIsProcessTrusted();
    NSMutableArray<HRGuiProcessEntry *> *entries = [NSMutableArray arrayWithCapacity:allPids.count];

    for (NSNumber *pidNum in allPids) {
        pid_t pid = pidNum.intValue;
        NSRunningApplication *app = runningByPid[pidNum];
        NSString *ownerName = ownerNameByPid[pidNum];
        HRProcessMetadata *meta = [self resolveMetadataForPid:pid runningApp:app ownerName:ownerName];
        if (!meta) {
            continue;
        }

        NSMutableArray<HRTopLevelWindowInfo *> *procWindows = windowsByPid[pidNum]
            ? [windowsByPid[pidNum] mutableCopy]
            : [NSMutableArray array];

        // 4. For monitored candidate apps (Resolve, Bibisco, WorldPainter, Java), enrich window titles
        //    via Accessibility API when trusted so titles work on macOS 10.15+ without Screen Recording
        //    and also capture windows across Spaces/fullscreen.
        if (axTrusted && [self isCandidateForAccessibilityQuery:meta]) {
            NSArray<HRTopLevelWindowInfo *> *axWindows = [self queryAXWindowsForPid:pid];
            if (axWindows.count > 0) {
                // Prepend AX windows (which carry exact subroles like AXStandardWindow & live AXTitle)
                NSMutableArray<HRTopLevelWindowInfo *> *merged = [axWindows mutableCopy];
                for (HRTopLevelWindowInfo *cgWin in procWindows) {
                    if (cgWin.title.length > 0) {
                        BOOL duplicate = NO;
                        for (HRTopLevelWindowInfo *axWin in axWindows) {
                            if ([axWin.title isEqualToString:cgWin.title]) {
                                duplicate = YES;
                                break;
                            }
                        }
                        if (!duplicate) {
                            [merged addObject:cgWin];
                        }
                    }
                }
                procWindows = merged;
            }
        }

        if (procWindows.count == 0 && ![self isCandidateForAccessibilityQuery:meta]) {
            continue;
        }

        [entries addObject:[[HRGuiProcessEntry alloc] initWithMetadata:meta windows:procWindows]];
    }

    // Prune exited PIDs from metadata cache
    if (self.metadataCache.count > allPids.count + 32) {
        NSMutableArray<NSNumber *> *stale = [NSMutableArray array];
        for (NSNumber *key in self.metadataCache) {
            if (![allPids containsObject:key]) {
                [stale addObject:key];
            }
        }
        [self.metadataCache removeObjectsForKeys:stale];
    }

    return [[HRSystemWindowSnapshot alloc] initWithForegroundProcessId:foregroundPid processes:entries];
}

- (nullable HRProcessMetadata *)resolveMetadataForPid:(pid_t)pid
                                           runningApp:(nullable NSRunningApplication *)app
                                            ownerName:(nullable NSString *)ownerName {
    NSNumber *key = @(pid);
    HRProcessMetadata *cached = self.metadataCache[key];
    if (cached) {
        return cached;
    }

    NSString *exePath = app.executableURL.path ?: @"";
    if (exePath.length == 0) {
        char pathBuf[PROC_PIDPATHINFO_MAXSIZE];
        int len = proc_pidpath(pid, pathBuf, sizeof(pathBuf));
        if (len > 0) {
            exePath = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:pathBuf length:(NSUInteger)len];
        }
    }

    NSString *exeName = exePath.length > 0 ? exePath.lastPathComponent : (ownerName ?: @"");
    NSString *bundleId = app.bundleIdentifier ?: @"";
    NSString *bundlePath = app.bundleURL.path ?: @"";
    NSString *productName = app.localizedName ?: (ownerName ?: @"");

    if (bundlePath.length > 0 && productName.length == 0) {
        NSBundle *bundle = [NSBundle bundleWithPath:bundlePath];
        NSString *displayName = bundle.infoDictionary[@"CFBundleDisplayName"]
            ?: bundle.infoDictionary[@"CFBundleName"];
        if ([displayName isKindOfClass:[NSString class]] && displayName.length > 0) {
            productName = displayName;
        }
    }

    if (exeName.length == 0 && productName.length == 0 && bundleId.length == 0) {
        return nil;
    }

    HRProcessMetadata *created = [[HRProcessMetadata alloc] initWithProcessId:pid
                                                               executablePath:exePath
                                                               executableName:exeName
                                                             bundleIdentifier:bundleId
                                                                   bundlePath:bundlePath
                                                                  productName:productName];
    self.metadataCache[key] = created;
    return created;
}

- (BOOL)isCandidateForAccessibilityQuery:(HRProcessMetadata *)meta {
    NSString *exe = meta.executableName.lowercaseString;
    NSString *prod = meta.productName.lowercaseString;
    NSString *bid = meta.bundleIdentifier.lowercaseString;
    NSString *bpath = meta.bundlePath.lowercaseString;

    if ([exe isEqualToString:@"resolve"] ||
        [prod containsString:@"davinci resolve"] ||
        [bid containsString:@"davinciresolve"]) {
        return YES;
    }

    if (([exe containsString:@"bibisco"] || [prod containsString:@"bibisco"] || [bid containsString:@"bibisco"]) &&
        ![exe containsString:@"helper"] && ![bid containsString:@"helper"]) {
        return YES;
    }

    if ([exe containsString:@"worldpainter"] ||
        [prod containsString:@"worldpainter"] ||
        [bid containsString:@"worldpainter"] ||
        [bid containsString:@"pepsoft"] ||
        [bpath containsString:@"worldpainter"] ||
        [exe isEqualToString:@"java"] ||
        [exe isEqualToString:@"javaw"] ||
        [exe isEqualToString:@"javaapplicationstub"]) {
        return YES;
    }

    return NO;
}

- (NSArray<HRTopLevelWindowInfo *> *)queryAXWindowsForPid:(pid_t)pid {
    AXUIElementRef appRef = AXUIElementCreateApplication(pid);
    if (!appRef) {
        return @[];
    }

    // Set a short IPC timeout so a hung app can never freeze HyperRPC
    AXUIElementSetMessagingTimeout(appRef, 0.25f);

    CFTypeRef windowsVal = NULL;
    AXError err = AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute, &windowsVal);
    CFRelease(appRef);

    if (err != kAXErrorSuccess || !windowsVal || CFGetTypeID(windowsVal) != CFArrayGetTypeID()) {
        if (windowsVal) CFRelease(windowsVal);
        return @[];
    }

    CFArrayRef axArray = (CFArrayRef)windowsVal;
    CFIndex count = CFArrayGetCount(axArray);
    NSMutableArray<HRTopLevelWindowInfo *> *results = [NSMutableArray arrayWithCapacity:(NSUInteger)count];

    for (CFIndex i = 0; i < count; i++) {
        AXUIElementRef winRef = (AXUIElementRef)CFArrayGetValueAtIndex(axArray, i);
        if (!winRef) continue;

        NSString *title = @"";
        CFTypeRef titleVal = NULL;
        if (AXUIElementCopyAttributeValue(winRef, kAXTitleAttribute, &titleVal) == kAXErrorSuccess && titleVal) {
            if (CFGetTypeID(titleVal) == CFStringGetTypeID()) {
                title = [(__bridge NSString *)titleVal copy];
            }
            CFRelease(titleVal);
        }

        NSString *subrole = @"AXWindow";
        CFTypeRef subroleVal = NULL;
        if (AXUIElementCopyAttributeValue(winRef, kAXSubroleAttribute, &subroleVal) == kAXErrorSuccess && subroleVal) {
            if (CFGetTypeID(subroleVal) == CFStringGetTypeID()) {
                subrole = [(__bridge NSString *)subroleVal copy];
            }
            CFRelease(subroleVal);
        }

        [results addObject:[[HRTopLevelWindowInfo alloc] initWithWindowNumber:0
                                                                    processId:pid
                                                                        title:title
                                                                  roleOrClass:subrole]];
    }

    CFRelease(windowsVal);
    return results;
}

@end

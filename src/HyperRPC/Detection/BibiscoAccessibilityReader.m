#import "BibiscoAccessibilityReader.h"
#import <ApplicationServices/ApplicationServices.h>

@implementation HRBibiscoDomSnapshot

- (instancetype)initWithRoutePath:(nullable NSString *)routePath
                      pageHeading:(nullable NSString *)pageHeading {
    self = [super init];
    if (self) {
        _routePath = [routePath copy];
        _pageHeading = [pageHeading copy];
    }
    return self;
}

@end

@interface HRBibiscoAccessibilityReader ()
@property (nonatomic, strong) dispatch_queue_t workerQueue;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *awakenedPids;
@property (nonatomic, assign) BOOL isShutdown;
@end

@implementation HRBibiscoAccessibilityReader

- (instancetype)init {
    self = [super init];
    if (self) {
        _workerQueue = dispatch_queue_create("com.lawendaffr.hyperrpc.bibisco-ax", DISPATCH_QUEUE_SERIAL);
        _awakenedPids = [NSMutableSet set];
    }
    return self;
}

- (void)shutdown {
    self.isShutdown = YES;
}

- (nullable HRBibiscoDomSnapshot *)tryQueryProcess:(pid_t)pid {
    if (self.isShutdown || pid <= 0 || !AXIsProcessTrusted()) {
        return nil;
    }

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block HRBibiscoDomSnapshot *result = nil;

    dispatch_async(self.workerQueue, ^{
        @autoreleasepool {
            if (!self.isShutdown) {
                result = [self queryCoreForPid:pid];
            }
            dispatch_semaphore_signal(sem);
        }
    });

    dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(450 * NSEC_PER_MSEC));
    if (dispatch_semaphore_wait(sem, timeout) != 0) {
        return nil;
    }

    return result;
}

+ (nullable NSString *)extractAngularHashRouteFromUrl:(nullable NSString *)url {
    if (![url isKindOfClass:[NSString class]]) {
        return nil;
    }

    NSString *trimmed = [url stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return nil;
    }

    NSRange bangRange = [trimmed rangeOfString:@"#!"];
    if (bangRange.location != NSNotFound) {
        NSString *route = [trimmed substringFromIndex:NSMaxRange(bangRange)];
        NSRange queryRange = [route rangeOfString:@"?"];
        if (queryRange.location != NSNotFound) {
            route = [route substringToIndex:queryRange.location];
        }
        route = [route stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *decoded = [route stringByRemovingPercentEncoding];
        return decoded ?: route;
    }

    NSRange hashRange = [trimmed rangeOfString:@"#"];
    if (hashRange.location != NSNotFound) {
        NSString *route = [[trimmed substringFromIndex:NSMaxRange(hashRange)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *decoded = [route stringByRemovingPercentEncoding];
        return decoded ?: route;
    }

    return nil;
}

#pragma mark - Private AX Inspection

- (nullable HRBibiscoDomSnapshot *)queryCoreForPid:(pid_t)pid {
    AXUIElementRef appRef = AXUIElementCreateApplication(pid);
    if (!appRef) {
        return nil;
    }

    AXUIElementSetMessagingTimeout(appRef, 0.25f);

    // Enable Chromium/Electron lazy Accessibility tree once per process
    NSNumber *pidKey = @(pid);
    if (![self.awakenedPids containsObject:pidKey]) {
        AXUIElementSetAttributeValue(appRef, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
        [self.awakenedPids addObject:pidKey];
    }

    CFTypeRef windowsVal = NULL;
    AXError err = AXUIElementCopyAttributeValue(appRef, kAXWindowsAttribute, &windowsVal);
    CFRelease(appRef);

    if (err != kAXErrorSuccess || !windowsVal || CFGetTypeID(windowsVal) != CFArrayGetTypeID()) {
        if (windowsVal) CFRelease(windowsVal);
        return nil;
    }

    HRBibiscoDomSnapshot *snapshot = nil;
    CFArrayRef windows = (CFArrayRef)windowsVal;
    CFIndex count = CFArrayGetCount(windows);

    for (CFIndex i = 0; i < count; i++) {
        AXUIElementRef winRef = (AXUIElementRef)CFArrayGetValueAtIndex(windows, i);
        if (!winRef) continue;

        NSInteger nodeBudget = 160;
        AXUIElementRef webArea = [self findElementWithRole:@"AXWebArea" root:winRef maxDepth:8 budget:&nodeBudget];
        if (!webArea) {
            continue;
        }

        NSString *routePath = nil;
        CFTypeRef urlVal = NULL;
        if (AXUIElementCopyAttributeValue(webArea, kAXURLAttribute, &urlVal) == kAXErrorSuccess && urlVal) {
            if (CFGetTypeID(urlVal) == CFURLGetTypeID()) {
                NSURL *nsUrl = (__bridge NSURL *)urlVal;
                routePath = [HRBibiscoAccessibilityReader extractAngularHashRouteFromUrl:nsUrl.absoluteString];
            } else if (CFGetTypeID(urlVal) == CFStringGetTypeID()) {
                routePath = [HRBibiscoAccessibilityReader extractAngularHashRouteFromUrl:(__bridge NSString *)urlVal];
            }
            CFRelease(urlVal);
        }

        NSString *headingText = nil;
        NSInteger headingBudget = 180;
        AXUIElementRef heading = [self findElementWithRole:@"AXHeading" root:webArea maxDepth:10 budget:&headingBudget];
        if (heading) {
            headingText = [self extractCleanHeadingTitleFromElement:heading];
            CFRelease(heading);
        }

        CFRelease(webArea);

        if (routePath.length > 0 || headingText.length > 0) {
            snapshot = [[HRBibiscoDomSnapshot alloc] initWithRoutePath:routePath pageHeading:headingText];
            break;
        }
    }

    CFRelease(windowsVal);
    return snapshot;
}

- (nullable AXUIElementRef)findElementWithRole:(NSString *)targetRole
                                          root:(AXUIElementRef)element
                                      maxDepth:(NSInteger)maxDepth
                                        budget:(NSInteger *)budget {
    if (!element || maxDepth < 0 || !budget || *budget <= 0) {
        return NULL;
    }
    (*budget)--;

    NSString *role = [self copyStringAttribute:kAXRoleAttribute fromElement:element];
    if (role && [role isEqualToString:targetRole]) {
        CFRetain(element);
        return element;
    }

    if (maxDepth == 0) {
        return NULL;
    }

    CFTypeRef childrenVal = NULL;
    if (AXUIElementCopyAttributeValue(element, kAXChildrenAttribute, &childrenVal) != kAXErrorSuccess || !childrenVal) {
        return NULL;
    }

    AXUIElementRef found = NULL;
    if (CFGetTypeID(childrenVal) == CFArrayGetTypeID()) {
        CFArrayRef children = (CFArrayRef)childrenVal;
        CFIndex count = CFArrayGetCount(children);
        CFIndex limit = count < 40 ? count : 40;
        for (CFIndex i = 0; i < limit && *budget > 0; i++) {
            AXUIElementRef child = (AXUIElementRef)CFArrayGetValueAtIndex(children, i);
            if (!child) continue;
            found = [self findElementWithRole:targetRole root:child maxDepth:maxDepth - 1 budget:budget];
            if (found) break;
        }
    }

    CFRelease(childrenVal);
    return found;
}

- (nullable NSString *)extractCleanHeadingTitleFromElement:(AXUIElementRef)heading {
    NSString *titleMain = [self findTitleMainRecursiveInElement:heading depth:0];
    if (titleMain.length > 0) {
        return titleMain;
    }

    NSString *directTitle = [self copyStringAttribute:kAXTitleAttribute fromElement:heading];
    if (directTitle.length > 0) {
        return [directTitle stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }

    NSString *directVal = [self copyStringAttribute:kAXValueAttribute fromElement:heading];
    if (directVal.length > 0) {
        return [directVal stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }

    return nil;
}

- (nullable NSString *)findTitleMainRecursiveInElement:(AXUIElementRef)parent depth:(NSInteger)depth {
    if (!parent || depth > 5) {
        return nil;
    }

    CFTypeRef childrenVal = NULL;
    if (AXUIElementCopyAttributeValue(parent, kAXChildrenAttribute, &childrenVal) != kAXErrorSuccess || !childrenVal) {
        return nil;
    }

    NSString *result = nil;
    if (CFGetTypeID(childrenVal) == CFArrayGetTypeID()) {
        CFArrayRef children = (CFArrayRef)childrenVal;
        CFIndex count = CFArrayGetCount(children);
        for (CFIndex i = 0; i < count; i++) {
            AXUIElementRef child = (AXUIElementRef)CFArrayGetValueAtIndex(children, i);
            if (!child) continue;

            NSArray<NSString *> *domClasses = [self copyDomClassesFromElement:child];
            BOOL skip = NO;
            BOOL isMainTitle = NO;
            for (NSString *cls in domClasses) {
                if ([cls containsString:@"page-header-buttonbar"] ||
                    [cls containsString:@"bib-gtag"] ||
                    [cls containsString:@"page-header-info"]) {
                    skip = YES;
                    break;
                }
                if ([cls containsString:@"page-header-title-main"]) {
                    isMainTitle = YES;
                }
            }

            if (skip) continue;

            if (isMainTitle) {
                NSString *text = [self collectTextFromElement:child depth:0];
                if (text.length > 0) {
                    result = text;
                    break;
                }
            }

            NSString *nested = [self findTitleMainRecursiveInElement:child depth:depth + 1];
            if (nested.length > 0) {
                result = nested;
                break;
            }
        }
    }

    CFRelease(childrenVal);
    return result;
}

- (nullable NSString *)collectTextFromElement:(AXUIElementRef)element depth:(NSInteger)depth {
    if (!element || depth > 4) return nil;

    NSString *val = [self copyStringAttribute:kAXValueAttribute fromElement:element];
    if (val.length > 0) {
        NSString *trimmed = [val stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length > 0) return trimmed;
    }

    NSString *title = [self copyStringAttribute:kAXTitleAttribute fromElement:element];
    if (title.length > 0) {
        NSString *trimmed = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length > 0) return trimmed;
    }

    CFTypeRef childrenVal = NULL;
    if (AXUIElementCopyAttributeValue(element, kAXChildrenAttribute, &childrenVal) != kAXErrorSuccess || !childrenVal) {
        return nil;
    }

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (CFGetTypeID(childrenVal) == CFArrayGetTypeID()) {
        CFArrayRef children = (CFArrayRef)childrenVal;
        CFIndex count = CFArrayGetCount(children);
        for (CFIndex i = 0; i < count; i++) {
            AXUIElementRef child = (AXUIElementRef)CFArrayGetValueAtIndex(children, i);
            NSString *sub = [self collectTextFromElement:child depth:depth + 1];
            if (sub.length > 0) {
                [parts addObject:sub];
            }
        }
    }
    CFRelease(childrenVal);

    if (parts.count == 0) return nil;
    return [parts componentsJoinedByString:@" "];
}

- (nullable NSString *)copyStringAttribute:(CFStringRef)attr fromElement:(AXUIElementRef)element {
    CFTypeRef val = NULL;
    if (AXUIElementCopyAttributeValue(element, attr, &val) != kAXErrorSuccess || !val) {
        return nil;
    }
    NSString *str = nil;
    if (CFGetTypeID(val) == CFStringGetTypeID()) {
        str = [(__bridge NSString *)val copy];
    }
    CFRelease(val);
    return str;
}

- (NSArray<NSString *> *)copyDomClassesFromElement:(AXUIElementRef)element {
    CFTypeRef val = NULL;
    if (AXUIElementCopyAttributeValue(element, CFSTR("AXDOMClassList"), &val) != kAXErrorSuccess || !val) {
        return @[];
    }
    NSMutableArray<NSString *> *classes = [NSMutableArray array];
    if (CFGetTypeID(val) == CFArrayGetTypeID()) {
        CFArrayRef arr = (CFArrayRef)val;
        CFIndex count = CFArrayGetCount(arr);
        for (CFIndex i = 0; i < count; i++) {
            CFTypeRef item = CFArrayGetValueAtIndex(arr, i);
            if (item && CFGetTypeID(item) == CFStringGetTypeID()) {
                [classes addObject:[(__bridge NSString *)item copy]];
            }
        }
    }
    CFRelease(val);
    return classes;
}

@end

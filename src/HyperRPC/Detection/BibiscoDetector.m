#import "BibiscoDetector.h"

@interface HRBibiscoDetector ()
@property (nonatomic, strong) HRBibiscoProjectReader *projectReader;
@property (nonatomic, strong) HRBibiscoAccessibilityReader *axReader;
@property (nonatomic, copy, nullable) NSString *lastKnownPageName;
@end

@implementation HRBibiscoDetector

- (instancetype)init {
    return [self initWithProjectReader:nil accessibilityReader:nil];
}

- (instancetype)initWithProjectReader:(nullable HRBibiscoProjectReader *)projectReader
                  accessibilityReader:(nullable HRBibiscoAccessibilityReader *)axReader {
    self = [super init];
    if (self) {
        _projectReader = projectReader ?: [[HRBibiscoProjectReader alloc] init];
        _axReader = axReader ?: [[HRBibiscoAccessibilityReader alloc] init];
    }
    return self;
}

- (HRAppKind)kind {
    return HRAppKindBibisco;
}

- (void)shutdown {
    [self.axReader shutdown];
}

+ (NSRegularExpression *)bibiscoExeRegex {
    static NSRegularExpression *rx = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        rx = [NSRegularExpression regularExpressionWithPattern:@"^bibisco(?:[-_.\\s].*)?(?:\\.exe)?$"
                                                       options:NSRegularExpressionCaseInsensitive
                                                         error:nil];
    });
    return rx;
}

- (nullable HRActiveAppActivity *)detectInSnapshot:(HRSystemWindowSnapshot *)snapshot {
    HRGuiProcessEntry *bibiscoProc = nil;

    for (HRGuiProcessEntry *entry in snapshot.processes) {
        if (![HRBibiscoDetector isBibiscoProcess:entry.metadata]) {
            continue;
        }
        if (entry.windows.count > 0) {
            bibiscoProc = entry;
            break;
        }
    }

    if (!bibiscoProc) {
        self.lastKnownPageName = nil;
        return nil;
    }

    HRBibiscoDomSnapshot *dom = [self.axReader tryQueryProcess:bibiscoProc.metadata.processId];
    HRBibiscoProjectData *project = [self.projectReader tryGetActiveProject];

    NSString *cached = self.lastKnownPageName;
    HRActiveAppActivity *activity = [HRBibiscoDetector resolveActivityWithPid:bibiscoProc.metadata.processId
                                                                          dom:dom
                                                                      project:project
                                                               cachedPageName:&cached];
    self.lastKnownPageName = cached;
    return activity;
}

+ (BOOL)isBibiscoProcess:(HRProcessMetadata *)meta {
    NSString *exe = meta.executableName ?: @"";
    NSString *prod = meta.productName ?: @"";
    NSString *bid = meta.bundleIdentifier ?: @"";

    NSString *exeLower = exe.lowercaseString;
    NSString *bidLower = bid.lowercaseString;

    if ([exeLower containsString:@"uninstall"] ||
        [exeLower containsString:@"helper"] ||
        [bidLower containsString:@"helper"]) {
        return NO;
    }

    NSRegularExpression *rx = [self bibiscoExeRegex];
    if (exe.length > 0 && [rx firstMatchInString:exe options:0 range:NSMakeRange(0, exe.length)] != nil) {
        return YES;
    }

    if ([prod caseInsensitiveCompare:@"bibisco"] == NSOrderedSame) {
        return YES;
    }

    if ([bidLower containsString:@"bibisco"]) {
        return YES;
    }

    return NO;
}

+ (BOOL)isNonProjectRoute:(nullable NSString *)route {
    if (route.length == 0) {
        return NO;
    }
    NSString *clean = [route stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/ \t\r\n"]].lowercaseString;
    static NSSet<NSString *> *nonProjectRoutes = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        nonProjectRoutes = [NSSet setWithArray:@[
            @"start",
            @"openproject",
            @"createproject",
            @"importproject",
            @"settings",
            @"info",
            @"license",
            @"loading",
            @"welcome",
        ]];
    });
    return [nonProjectRoutes containsObject:clean];
}

+ (HRActiveAppActivity *)resolveActivityWithPid:(pid_t)pid
                                            dom:(nullable HRBibiscoDomSnapshot *)dom
                                        project:(nullable HRBibiscoProjectData *)project
                                 cachedPageName:(NSString * _Nullable * _Nullable)cachedPageName {
    NSString *route = dom.routePath;

    if ([self isNonProjectRoute:route] || !project) {
        if (cachedPageName) *cachedPageName = nil;
        return [[HRActiveAppActivity alloc] initWithApp:HRAppKindBibisco
                                              processId:pid
                                          isEditingItem:NO
                                            primaryItem:nil
                                       secondaryContext:@"Selecting a project"];
    }

    NSString *resolvedPage = [self resolvePageNameForRoute:route domHeading:dom.pageHeading project:project];
    if (resolvedPage.length > 0 && cachedPageName) {
        *cachedPageName = resolvedPage;
    }

    NSString *finalPage = (cachedPageName && [*cachedPageName length] > 0)
        ? *cachedPageName
        : (resolvedPage.length > 0 ? resolvedPage : @"Project Overview");

    return [[HRActiveAppActivity alloc] initWithApp:HRAppKindBibisco
                                          processId:pid
                                      isEditingItem:YES
                                        primaryItem:finalPage
                                   secondaryContext:project.projectName];
}

+ (BOOL)parseIntString:(NSString *)str value:(NSInteger *)outVal {
    if (str.length == 0) return NO;
    NSScanner *scanner = [NSScanner scannerWithString:str];
    NSInteger val = 0;
    if ([scanner scanInteger:&val] && scanner.isAtEnd) {
        if (outVal) *outVal = val;
        return YES;
    }
    return NO;
}

+ (NSString *)nonEmptyOr:(nullable NSString *)candidate fallback:(NSString *)fallback {
    if (candidate.length > 0) {
        NSString *t = [candidate stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length > 0) return t;
    }
    return fallback;
}

+ (NSString *)formatIdentifier:(NSString *)raw {
    if (raw.length == 0) return @"Page";
    NSString *first = [[raw substringToIndex:1] uppercaseString];
    return [first stringByAppendingString:[raw substringFromIndex:1]];
}

+ (nullable NSString *)resolvePageNameForRoute:(nullable NSString *)route
                                    domHeading:(nullable NSString *)domHeading
                                       project:(HRBibiscoProjectData *)project {
    NSString *trimmedRoute = [route stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/ \t\r\n"]];
    if (trimmedRoute.length > 0) {
        NSMutableArray<NSString *> *segs = [NSMutableArray array];
        for (NSString *part in [trimmedRoute componentsSeparatedByString:@"/"]) {
            if (part.length > 0) [segs addObject:part];
        }

        // Scene inside chapter or timeline
        NSInteger chaptersIdx = NSNotFound;
        for (NSUInteger i = 0; i < segs.count; i++) {
            if ([segs[i] caseInsensitiveCompare:@"chapters"] == NSOrderedSame) {
                chaptersIdx = (NSInteger)i;
                break;
            }
        }

        if (chaptersIdx != NSNotFound && (NSUInteger)(chaptersIdx + 1) < segs.count) {
            NSString *nextSeg = segs[(NSUInteger)(chaptersIdx + 1)];
            if ([nextSeg caseInsensitiveCompare:@"read"] == NSOrderedSame &&
                (NSUInteger)(chaptersIdx + 2) < segs.count) {
                NSInteger readCid = 0;
                if ([self parseIntString:segs[(NSUInteger)(chaptersIdx + 2)] value:&readCid]) {
                    NSString *readChapTitle = project.chapters[@(readCid)];
                    if (readChapTitle.length > 0) return readChapTitle;
                }
            }

            if ([nextSeg caseInsensitiveCompare:@"outline"] == NSOrderedSame) {
                return [self nonEmptyOr:domHeading fallback:@"Chapters Outline"];
            }

            NSInteger cid = 0;
            if ([self parseIntString:nextSeg value:&cid]) {
                NSInteger scenesIdx = NSNotFound;
                for (NSUInteger i = (NSUInteger)(chaptersIdx + 2); i < segs.count; i++) {
                    if ([segs[i] caseInsensitiveCompare:@"scenes"] == NSOrderedSame) {
                        scenesIdx = (NSInteger)i;
                        break;
                    }
                }

                if (scenesIdx != NSNotFound && (NSUInteger)(scenesIdx + 1) < segs.count) {
                    NSInteger sid = 0;
                    if ([self parseIntString:segs[(NSUInteger)(scenesIdx + 1)] value:&sid]) {
                        NSString *sceneName = project.scenes[@(sid)];
                        if (sceneName.length > 0) {
                            NSString *parentChap = project.chapters[@(cid)];
                            return parentChap.length > 0
                                ? [NSString stringWithFormat:@"%@ \u2014 %@", parentChap, sceneName]
                                : sceneName;
                        }
                    }
                }

                if ((NSUInteger)(chaptersIdx + 3) < segs.count &&
                    [segs[(NSUInteger)(chaptersIdx + 2)] caseInsensitiveCompare:@"chapterinfos"] == NSOrderedSame) {
                    NSString *infoType = [self formatIdentifier:segs[(NSUInteger)(chaptersIdx + 3)]];
                    NSString *chapName = project.chapters[@(cid)];
                    return chapName.length > 0
                        ? [NSString stringWithFormat:@"%@ (%@)", chapName, infoType]
                        : infoType;
                }

                NSString *chapterTitle = project.chapters[@(cid)];
                if (chapterTitle.length > 0) return chapterTitle;
            }
        }

        if (segs.count >= 2) {
            NSInteger itemId = 0;
            if ([self parseIntString:segs[1] value:&itemId]) {
                NSString *kind = segs[0].lowercaseString;
                NSString *entityName = nil;
                if ([kind isEqualToString:@"maincharacters"]) entityName = project.mainCharacters[@(itemId)];
                else if ([kind isEqualToString:@"secondarycharacters"]) entityName = project.secondaryCharacters[@(itemId)];
                else if ([kind isEqualToString:@"locations"]) entityName = project.locations[@(itemId)];
                else if ([kind isEqualToString:@"objects"]) entityName = project.objects[@(itemId)];
                else if ([kind isEqualToString:@"strands"]) entityName = project.strands[@(itemId)];
                else if ([kind isEqualToString:@"notes"]) entityName = project.notes[@(itemId)];
                else if ([kind isEqualToString:@"groups"]) entityName = project.groups[@(itemId)];
                else if ([kind isEqualToString:@"mindmaps"] || [kind isEqualToString:@"relations"]) entityName = project.mindMaps[@(itemId)];
                else if ([kind isEqualToString:@"bookmatter"]) entityName = project.bookMatter[@(itemId)];

                if (entityName.length > 0) return entityName;
            }
        }

        if (segs.count >= 2 && [segs[0] caseInsensitiveCompare:@"architectureitems"] == NSOrderedSame) {
            NSString *sub = segs[1].lowercaseString;
            NSString *fallback = nil;
            if ([sub isEqualToString:@"premise"]) fallback = @"Premise";
            else if ([sub isEqualToString:@"fabula"]) fallback = @"Fabula";
            else if ([sub isEqualToString:@"setting"]) fallback = @"Setting";
            else if ([sub isEqualToString:@"globalnotes"]) fallback = @"Global Notes";
            else fallback = [self formatIdentifier:segs[1]];
            return [self nonEmptyOr:domHeading fallback:fallback];
        }

        if (segs.count >= 1) {
            NSString *top = segs[0].lowercaseString;
            if ([top isEqualToString:@"projecthome"] ||
                [top isEqualToString:@"projectwelcome"] ||
                [top isEqualToString:@"project"]) {
                return @"Project Overview";
            }

            if (domHeading.length > 0) {
                NSString *trimmedHeading = [domHeading stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (trimmedHeading.length > 0) return trimmedHeading;
            }

            if ([top isEqualToString:@"architecture"]) return @"Architecture";
            if ([top isEqualToString:@"chapters"]) return @"Chapters";
            if ([top isEqualToString:@"characters"]) return @"Characters";
            if ([top isEqualToString:@"locations"]) return @"Locations";
            if ([top isEqualToString:@"objects"]) return @"Objects";
            if ([top isEqualToString:@"groups"]) return @"Groups";
            if ([top isEqualToString:@"notes"]) return @"Notes";
            if ([top isEqualToString:@"mindmaps"] || [top isEqualToString:@"relations"]) return @"Mind Maps";
            if ([top isEqualToString:@"timeline"]) return @"Timeline";
            if ([top isEqualToString:@"analysis"]) return @"Analysis";
            if ([top isEqualToString:@"search"]) return @"Search";
            if ([top hasPrefix:@"export"]) return @"Export";
            if ([top isEqualToString:@"bookmatter"]) return @"Book Matter";
            if ([top isEqualToString:@"guides"]) return @"Guides";
            if ([top isEqualToString:@"academy"]) return @"Academy";
            return [self formatIdentifier:top];
        }
    }

    if (domHeading.length > 0) {
        NSString *trimmed = [domHeading stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length > 0) {
            return [trimmed caseInsensitiveCompare:project.projectName] == NSOrderedSame
                ? @"Project Overview"
                : trimmed;
        }
    }

    return nil;
}

@end

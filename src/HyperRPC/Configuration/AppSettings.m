#import "AppSettings.h"

NSString *const HRDefaultResolveLogoUrl = @"https://upload.wikimedia.org/wikipedia/commons/4/4d/DaVinci_Resolve_Studio.png";
NSString *const HRDefaultBibiscoLogoUrl = @"https://raw.githubusercontent.com/andreafeccomandi/bibisco/master/bibisco/app/images/bibisco-circle-hr.png";
NSString *const HRDefaultWorldPainterLogoUrl = @"https://raw.githubusercontent.com/Captain-Chaos/WorldPainter/master/WorldPainter/WPGUI/src/main/resources/org/pepsoft/worldpainter/icons/shovel-icon.png";

static NSString *HRTrimmedString(NSString *value) {
    if (![value isKindOfClass:[NSString class]]) {
        return @"";
    }
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@implementation HRAppSettings

- (instancetype)init {
    self = [super init];
    if (self) {
        _discordClientId = @"";
        _resolveImage = @"";
        _bibiscoImage = @"";
        _worldPainterImage = @"";

        _enableDaVinciResolve = YES;
        _enableBibisco = YES;
        _enableWorldPainter = YES;

        _pollingIntervalMs = 3000;
        _preferForegroundApp = YES;
        _showIdleWhenNoProject = YES;
        _resetTimerOnProjectSwitch = NO;
        _worldPainterShowDimension = NO;

        _resolveDetailsTemplate = @"editing {project}";
        _resolveStateTemplate = @"in DaVinci Resolve";
        _bibiscoDetailsTemplate = @"editing {page}";
        _bibiscoStateTemplate = @"Project: {project} \u2022 bibisco";
        _worldPainterDetailsTemplate = @"editing {map}";
        _worldPainterStateTemplate = @"in WorldPainter";

        _priorityOrder = @[
            @(HRAppKindDaVinciResolve),
            @(HRAppKindBibisco),
            @(HRAppKindWorldPainter),
        ];
    }
    return self;
}

- (BOOL)hasClientId {
    return HRTrimmedString(self.discordClientId).length > 0;
}

- (BOOL)isAppEnabled:(HRAppKind)kind {
    switch (kind) {
        case HRAppKindDaVinciResolve: return self.enableDaVinciResolve;
        case HRAppKindBibisco:        return self.enableBibisco;
        case HRAppKindWorldPainter:   return self.enableWorldPainter;
    }
    return NO;
}

- (NSString *)largeImageForApp:(HRAppKind)kind {
    switch (kind) {
        case HRAppKindDaVinciResolve: {
            NSString *custom = HRTrimmedString(self.resolveImage);
            return custom.length > 0 ? custom : HRDefaultResolveLogoUrl;
        }
        case HRAppKindBibisco: {
            NSString *custom = HRTrimmedString(self.bibiscoImage);
            return custom.length > 0 ? custom : HRDefaultBibiscoLogoUrl;
        }
        case HRAppKindWorldPainter: {
            NSString *custom = HRTrimmedString(self.worldPainterImage);
            return custom.length > 0 ? custom : HRDefaultWorldPainterLogoUrl;
        }
    }
    return HRDefaultResolveLogoUrl;
}

- (void)normalize {
    self.discordClientId = HRTrimmedString(self.discordClientId);
    self.resolveImage = HRTrimmedString(self.resolveImage);
    self.bibiscoImage = HRTrimmedString(self.bibiscoImage);
    self.worldPainterImage = HRTrimmedString(self.worldPainterImage);

    if (self.pollingIntervalMs < 1000) {
        self.pollingIntervalMs = 1000;
    } else if (self.pollingIntervalMs > 30000) {
        self.pollingIntervalMs = 30000;
    }

    if (HRTrimmedString(self.resolveDetailsTemplate).length == 0) {
        self.resolveDetailsTemplate = @"editing {project}";
    }
    if (HRTrimmedString(self.resolveStateTemplate).length == 0) {
        self.resolveStateTemplate = @"in DaVinci Resolve";
    }
    if (HRTrimmedString(self.bibiscoDetailsTemplate).length == 0) {
        self.bibiscoDetailsTemplate = @"editing {page}";
    }
    if (HRTrimmedString(self.bibiscoStateTemplate).length == 0) {
        self.bibiscoStateTemplate = @"Project: {project} \u2022 bibisco";
    }
    if (HRTrimmedString(self.worldPainterDetailsTemplate).length == 0) {
        self.worldPainterDetailsTemplate = @"editing {map}";
    }
    if (HRTrimmedString(self.worldPainterStateTemplate).length == 0) {
        self.worldPainterStateTemplate = @"in WorldPainter";
    }

    NSMutableArray<NSNumber *> *cleanedOrder = [NSMutableArray array];
    for (NSNumber *num in self.priorityOrder) {
        if ([num isKindOfClass:[NSNumber class]]) {
            NSInteger v = num.integerValue;
            if ((v == HRAppKindDaVinciResolve || v == HRAppKindBibisco || v == HRAppKindWorldPainter) &&
                ![cleanedOrder containsObject:@(v)]) {
                [cleanedOrder addObject:@(v)];
            }
        }
    }

    NSArray<NSNumber *> *allKinds = @[
        @(HRAppKindDaVinciResolve),
        @(HRAppKindBibisco),
        @(HRAppKindWorldPainter),
    ];
    for (NSNumber *kindNum in allKinds) {
        if (![cleanedOrder containsObject:kindNum]) {
            [cleanedOrder addObject:kindNum];
        }
    }
    self.priorityOrder = cleanedOrder;
}

- (id)copyWithZone:(nullable NSZone *)zone {
    HRAppSettings *copy = [[HRAppSettings allocWithZone:zone] init];
    copy.discordClientId = self.discordClientId;
    copy.resolveImage = self.resolveImage;
    copy.bibiscoImage = self.bibiscoImage;
    copy.worldPainterImage = self.worldPainterImage;
    copy.enableDaVinciResolve = self.enableDaVinciResolve;
    copy.enableBibisco = self.enableBibisco;
    copy.enableWorldPainter = self.enableWorldPainter;
    copy.pollingIntervalMs = self.pollingIntervalMs;
    copy.preferForegroundApp = self.preferForegroundApp;
    copy.showIdleWhenNoProject = self.showIdleWhenNoProject;
    copy.resetTimerOnProjectSwitch = self.resetTimerOnProjectSwitch;
    copy.worldPainterShowDimension = self.worldPainterShowDimension;
    copy.resolveDetailsTemplate = self.resolveDetailsTemplate;
    copy.resolveStateTemplate = self.resolveStateTemplate;
    copy.bibiscoDetailsTemplate = self.bibiscoDetailsTemplate;
    copy.bibiscoStateTemplate = self.bibiscoStateTemplate;
    copy.worldPainterDetailsTemplate = self.worldPainterDetailsTemplate;
    copy.worldPainterStateTemplate = self.worldPainterStateTemplate;
    copy.priorityOrder = [self.priorityOrder copy];
    return copy;
}

- (NSDictionary<NSString *, id> *)toJSONDictionary {
    NSMutableArray<NSString *> *priorityStrings = [NSMutableArray arrayWithCapacity:self.priorityOrder.count];
    for (NSNumber *num in self.priorityOrder) {
        [priorityStrings addObject:HRAppKindToKey((HRAppKind)num.integerValue)];
    }

    return @{
        @"DiscordClientId": self.discordClientId ?: @"",
        @"ResolveImage": self.resolveImage ?: @"",
        @"BibiscoImage": self.bibiscoImage ?: @"",
        @"WorldPainterImage": self.worldPainterImage ?: @"",
        @"EnableDaVinciResolve": @(self.enableDaVinciResolve),
        @"EnableBibisco": @(self.enableBibisco),
        @"EnableWorldPainter": @(self.enableWorldPainter),
        @"PollingIntervalMs": @(self.pollingIntervalMs),
        @"PreferForegroundApp": @(self.preferForegroundApp),
        @"ShowIdleWhenNoProject": @(self.showIdleWhenNoProject),
        @"ResetTimerOnProjectSwitch": @(self.resetTimerOnProjectSwitch),
        @"WorldPainterShowDimension": @(self.worldPainterShowDimension),
        @"ResolveDetailsTemplate": self.resolveDetailsTemplate ?: @"",
        @"ResolveStateTemplate": self.resolveStateTemplate ?: @"",
        @"BibiscoDetailsTemplate": self.bibiscoDetailsTemplate ?: @"",
        @"BibiscoStateTemplate": self.bibiscoStateTemplate ?: @"",
        @"WorldPainterDetailsTemplate": self.worldPainterDetailsTemplate ?: @"",
        @"WorldPainterStateTemplate": self.worldPainterStateTemplate ?: @"",
        @"PriorityOrder": priorityStrings,
    };
}

+ (instancetype)fromJSONDictionary:(NSDictionary<NSString *, id> *)dict {
    HRAppSettings *s = [[HRAppSettings alloc] init];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return s;
    }

    id val = nil;
    if ((val = dict[@"DiscordClientId"]) && [val isKindOfClass:[NSString class]]) s.discordClientId = val;
    if ((val = dict[@"ResolveImage"]) && [val isKindOfClass:[NSString class]]) s.resolveImage = val;
    if ((val = dict[@"BibiscoImage"]) && [val isKindOfClass:[NSString class]]) s.bibiscoImage = val;
    if ((val = dict[@"WorldPainterImage"]) && [val isKindOfClass:[NSString class]]) s.worldPainterImage = val;

    if ((val = dict[@"EnableDaVinciResolve"]) && [val isKindOfClass:[NSNumber class]]) s.enableDaVinciResolve = [val boolValue];
    if ((val = dict[@"EnableBibisco"]) && [val isKindOfClass:[NSNumber class]]) s.enableBibisco = [val boolValue];
    if ((val = dict[@"EnableWorldPainter"]) && [val isKindOfClass:[NSNumber class]]) s.enableWorldPainter = [val boolValue];

    if ((val = dict[@"PollingIntervalMs"]) && [val isKindOfClass:[NSNumber class]]) s.pollingIntervalMs = [val integerValue];
    if ((val = dict[@"PreferForegroundApp"]) && [val isKindOfClass:[NSNumber class]]) s.preferForegroundApp = [val boolValue];
    if ((val = dict[@"ShowIdleWhenNoProject"]) && [val isKindOfClass:[NSNumber class]]) s.showIdleWhenNoProject = [val boolValue];
    if ((val = dict[@"ResetTimerOnProjectSwitch"]) && [val isKindOfClass:[NSNumber class]]) s.resetTimerOnProjectSwitch = [val boolValue];
    if ((val = dict[@"WorldPainterShowDimension"]) && [val isKindOfClass:[NSNumber class]]) s.worldPainterShowDimension = [val boolValue];

    if ((val = dict[@"ResolveDetailsTemplate"]) && [val isKindOfClass:[NSString class]]) s.resolveDetailsTemplate = val;
    if ((val = dict[@"ResolveStateTemplate"]) && [val isKindOfClass:[NSString class]]) s.resolveStateTemplate = val;
    if ((val = dict[@"BibiscoDetailsTemplate"]) && [val isKindOfClass:[NSString class]]) s.bibiscoDetailsTemplate = val;
    if ((val = dict[@"BibiscoStateTemplate"]) && [val isKindOfClass:[NSString class]]) s.bibiscoStateTemplate = val;
    if ((val = dict[@"WorldPainterDetailsTemplate"]) && [val isKindOfClass:[NSString class]]) s.worldPainterDetailsTemplate = val;
    if ((val = dict[@"WorldPainterStateTemplate"]) && [val isKindOfClass:[NSString class]]) s.worldPainterStateTemplate = val;

    if ((val = dict[@"PriorityOrder"]) && [val isKindOfClass:[NSArray class]]) {
        NSMutableArray<NSNumber *> *parsed = [NSMutableArray array];
        for (id item in (NSArray *)val) {
            if ([item isKindOfClass:[NSString class]]) {
                HRAppKind kind = HRAppKindDaVinciResolve;
                if (HRAppKindFromKey((NSString *)item, &kind)) {
                    [parsed addObject:@(kind)];
                }
            } else if ([item isKindOfClass:[NSNumber class]]) {
                [parsed addObject:(NSNumber *)item];
            }
        }
        s.priorityOrder = parsed;
    }

    [s normalize];
    return s;
}

@end

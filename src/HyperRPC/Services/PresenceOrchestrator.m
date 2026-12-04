#import "PresenceOrchestrator.h"
#import "../Detection/ProcessSnapshotService.h"
#import "../Detection/DaVinciResolveDetector.h"
#import "../Detection/BibiscoDetector.h"
#import "../Detection/WorldPainterDetector.h"
#import "../Discord/DiscordIpcClient.h"

NSNotificationName const HROrchestratorStatusDidChangeNotification = @"HROrchestratorStatusDidChangeNotification";

@implementation HROrchestratorStatus

- (instancetype)initWithState:(HRRpcConnectionState)state
                 hasActiveApp:(BOOL)hasActiveApp
                    activeApp:(HRAppKind)activeApp
                     headline:(NSString *)headline
                      subline:(nullable NSString *)subline {
    self = [super init];
    if (self) {
        _state = state;
        _hasActiveApp = hasActiveApp;
        _activeApp = activeApp;
        _headline = [headline copy];
        _subline = [subline copy];
    }
    return self;
}

- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[HROrchestratorStatus class]]) return NO;
    HROrchestratorStatus *o = (HROrchestratorStatus *)object;
    BOOL subEqual = (self.subline == o.subline) || [self.subline isEqualToString:o.subline];
    return self.state == o.state &&
           self.hasActiveApp == o.hasActiveApp &&
           self.activeApp == o.activeApp &&
           [self.headline isEqualToString:o.headline] &&
           subEqual;
}

@end

@interface HRPublishedActivityKey : NSObject
@property (nonatomic, copy) NSString *clientId;
@property (nonatomic, assign) HRAppKind app;
@property (nonatomic, assign) pid_t pid;
@property (nonatomic, copy) NSString *details;
@property (nonatomic, copy, nullable) NSString *state;
@property (nonatomic, copy) NSString *largeImage;
@property (nonatomic, assign) int64_t startEpoch;
@end

@implementation HRPublishedActivityKey

- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:[HRPublishedActivityKey class]]) return NO;
    HRPublishedActivityKey *o = (HRPublishedActivityKey *)object;
    BOOL stateEq = (self.state == o.state) || [self.state isEqualToString:o.state];
    return [self.clientId isEqualToString:o.clientId] &&
           self.app == o.app &&
           self.pid == o.pid &&
           [self.details isEqualToString:o.details] &&
           stateEq &&
           [self.largeImage isEqualToString:o.largeImage] &&
           self.startEpoch == o.startEpoch;
}

@end

@interface HRPresenceOrchestrator ()
@property (nonatomic, strong) HRSettingsService *settingsService;
@property (nonatomic, strong) HRProcessSnapshotService *snapshotService;
@property (nonatomic, strong) HRDiscordIpcClient *discordClient;
@property (nonatomic, strong) NSDictionary<NSNumber *, id<HRAppDetector>> *detectors;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *appStartTimestamps;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *lastPrimaryItems;

@property (nonatomic, strong) dispatch_queue_t loopQueue;
@property (nonatomic, strong) dispatch_semaphore_t wakeSemaphore;
@property (nonatomic, strong) dispatch_semaphore_t stoppedSemaphore;
@property (nonatomic, strong) NSLock *statusLock;

@property (atomic, assign) BOOL running;
@property (atomic, assign) BOOL stopRequested;
@property (atomic, assign) BOOL pausedFlag;
@property (nonatomic, assign) BOOL hasLastForegroundApp;
@property (nonatomic, assign) HRAppKind lastForegroundApp;
@property (nonatomic, strong, nullable) HRPublishedActivityKey *lastPublishedKey;
@property (nonatomic, strong) HROrchestratorStatus *storedStatus;
@end

@implementation HRPresenceOrchestrator

- (instancetype)initWithSettingsService:(HRSettingsService *)settingsService {
    self = [super init];
    if (self) {
        _settingsService = settingsService;
        _snapshotService = [[HRProcessSnapshotService alloc] init];
        _discordClient = [[HRDiscordIpcClient alloc] init];
        _detectors = @{
            @(HRAppKindDaVinciResolve): [[HRDaVinciResolveDetector alloc] init],
            @(HRAppKindBibisco): [[HRBibiscoDetector alloc] init],
            @(HRAppKindWorldPainter): [[HRWorldPainterDetector alloc] init],
        };
        _appStartTimestamps = [NSMutableDictionary dictionary];
        _lastPrimaryItems = [NSMutableDictionary dictionary];

        _loopQueue = dispatch_queue_create("com.lawendaffr.hyperrpc.orchestrator", DISPATCH_QUEUE_SERIAL);
        _wakeSemaphore = dispatch_semaphore_create(0);
        _stoppedSemaphore = dispatch_semaphore_create(0);
        _statusLock = [[NSLock alloc] init];

        _storedStatus = [[HROrchestratorStatus alloc] initWithState:HRRpcConnectionStateIdle
                                                       hasActiveApp:NO
                                                          activeApp:HRAppKindDaVinciResolve
                                                           headline:@"Waiting for supported apps..."
                                                            subline:nil];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onConfigurationChanged:)
                                                     name:HRSettingsDidChangeNotification
                                                   object:_settingsService];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (HROrchestratorStatus *)currentStatus {
    [self.statusLock lock];
    HROrchestratorStatus *s = self.storedStatus;
    [self.statusLock unlock];
    return s;
}

- (BOOL)isPaused {
    return self.pausedFlag;
}

- (void)setIsPaused:(BOOL)isPaused {
    if (self.pausedFlag == isPaused) {
        return;
    }
    self.pausedFlag = isPaused;
    [self triggerImmediateRefresh];
}

- (void)start {
    if (self.running) return;
    self.running = YES;
    self.stopRequested = NO;

    dispatch_async(self.loopQueue, ^{
        [self runLoop];
    });
}

- (void)stopAndClear {
    if (!self.running) {
        [self.discordClient clearActivity];
        return;
    }

    self.stopRequested = YES;
    [self triggerImmediateRefresh];

    dispatch_time_t waitTime = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC));
    dispatch_semaphore_wait(self.stoppedSemaphore, waitTime);

    [self.discordClient clearActivity];
    for (id<HRAppDetector> det in self.detectors.allValues) {
        if ([det respondsToSelector:@selector(shutdown)]) {
            [det shutdown];
        }
    }
    self.running = NO;
}

- (void)triggerImmediateRefresh {
    dispatch_semaphore_signal(self.wakeSemaphore);
}

- (void)onConfigurationChanged:(NSNotification *)note {
    (void)note;
    dispatch_async(self.loopQueue, ^{
        self.lastPublishedKey = nil;
    });
    [self triggerImmediateRefresh];
}

- (void)runLoop {
    while (!self.stopRequested) {
        NSInteger intervalMs = 3000;
        @autoreleasepool {
            @try {
                HRAppSettings *settings = self.settingsService.currentSettings;
                intervalMs = settings.pollingIntervalMs;
                [self evaluateTickWithSettings:settings];
            } @catch (NSException *ex) {
                (void)ex;
            }
        }

        if (self.stopRequested) break;

        dispatch_time_t delay = dispatch_time(DISPATCH_TIME_NOW, (int64_t)intervalMs * (int64_t)NSEC_PER_MSEC);
        dispatch_semaphore_wait(self.wakeSemaphore, delay);
    }

    [self.discordClient clearActivity];
    dispatch_semaphore_signal(self.stoppedSemaphore);
}

- (void)evaluateTickWithSettings:(HRAppSettings *)settings {
    if (self.pausedFlag) {
        if (self.lastPublishedKey != nil || self.discordClient.isConnected) {
            [self.discordClient clearActivity];
            self.lastPublishedKey = nil;
        }
        [self updateStatus:[[HROrchestratorStatus alloc] initWithState:HRRpcConnectionStatePaused
                                                          hasActiveApp:NO
                                                             activeApp:HRAppKindDaVinciResolve
                                                              headline:@"Rich Presence paused"
                                                               subline:nil]];
        return;
    }

    HRSystemWindowSnapshot *snapshot = [self.snapshotService capture];
    NSMutableDictionary<NSNumber *, HRActiveAppActivity *> *detected = [NSMutableDictionary dictionary];

    for (NSNumber *kindNum in self.detectors) {
        HRAppKind kind = (HRAppKind)kindNum.integerValue;
        id<HRAppDetector> detector = self.detectors[kindNum];

        if (![settings isAppEnabled:kind]) {
            [self.appStartTimestamps removeObjectForKey:kindNum];
            [self.lastPrimaryItems removeObjectForKey:kindNum];
            continue;
        }

        HRActiveAppActivity *activity = [detector detectInSnapshot:snapshot];
        if (!activity) {
            [self.appStartTimestamps removeObjectForKey:kindNum];
            [self.lastPrimaryItems removeObjectForKey:kindNum];
            continue;
        }

        if (!activity.isEditingItem && !settings.showIdleWhenNoProject) {
            continue;
        }

        [self updateAppTimerForKind:kind
                        primaryItem:activity.primaryItem
                  resetOnItemChange:settings.resetTimerOnProjectSwitch];
        detected[kindNum] = activity;
    }

    if (detected.count == 0) {
        self.hasLastForegroundApp = NO;
        if (self.lastPublishedKey != nil || self.discordClient.isConnected) {
            [self.discordClient clearActivity];
            self.lastPublishedKey = nil;
        }

        NSString *idleSub = settings.hasClientId
            ? @"Monitoring DaVinci Resolve, Bibisco & WorldPainter"
            : @"Tip: Set your Discord Application ID in Settings";

        [self updateStatus:[[HROrchestratorStatus alloc] initWithState:HRRpcConnectionStateIdle
                                                          hasActiveApp:NO
                                                             activeApp:HRAppKindDaVinciResolve
                                                              headline:@"Waiting for supported apps..."
                                                               subline:idleSub]];
        return;
    }

    HRActiveAppActivity *chosen = [self selectWinningActivityFromDetected:detected
                                                            foregroundPid:snapshot.foregroundProcessId
                                                                 settings:settings];
    NSString *clientId = [settings.discordClientId stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *details = @"";
    NSString *state = nil;
    [HRPresenceOrchestrator formatActivityText:chosen settings:settings details:&details state:&state];

    NSString *appDisplayName = HRAppKindDisplayName(chosen.app);

    if (clientId.length == 0) {
        if (self.lastPublishedKey != nil || self.discordClient.isConnected) {
            [self.discordClient clearActivity];
            self.lastPublishedKey = nil;
        }

        [self updateStatus:[[HROrchestratorStatus alloc] initWithState:HRRpcConnectionStateMissingClientId
                                                          hasActiveApp:YES
                                                             activeApp:chosen.app
                                                              headline:[NSString stringWithFormat:@"Detected %@ (Set Application ID in Settings)", appDisplayName]
                                                               subline:details]];
        return;
    }

    NSNumber *tsNum = self.appStartTimestamps[@(chosen.app)];
    int64_t startEpoch = tsNum ? tsNum.longLongValue : (int64_t)[[NSDate date] timeIntervalSince1970];
    NSString *largeImage = [settings largeImageForApp:chosen.app];

    HRPublishedActivityKey *currentKey = [[HRPublishedActivityKey alloc] init];
    currentKey.clientId = clientId;
    currentKey.app = chosen.app;
    currentKey.pid = chosen.processId;
    currentKey.details = details;
    currentKey.state = state;
    currentKey.largeImage = largeImage;
    currentKey.startEpoch = startEpoch;

    if (self.discordClient.isConnected && self.lastPublishedKey && [self.lastPublishedKey isEqual:currentKey]) {
        return;
    }

    HRDiscordAssets *assets = [[HRDiscordAssets alloc] init];
    assets.largeImage = largeImage;
    assets.largeText = appDisplayName;

    HRDiscordActivityPayload *payload = [[HRDiscordActivityPayload alloc] init];
    payload.details = [HRDiscordActivityPayload sanitizeDiscordText:details];
    payload.state = [HRDiscordActivityPayload sanitizeDiscordText:state];
    payload.startTimestamp = startEpoch;
    payload.hasStartTimestamp = YES;
    payload.assets = assets;
    payload.instance = NO;

    BOOL ok = [self.discordClient setActivityWithClientId:clientId targetPid:chosen.processId activity:payload];
    if (ok) {
        self.lastPublishedKey = currentKey;
        NSString *summaryLine = state.length > 0
            ? [NSString stringWithFormat:@"%@ \u2022 %@", details, state]
            : details;
        [self updateStatus:[[HROrchestratorStatus alloc] initWithState:HRRpcConnectionStateActive
                                                          hasActiveApp:YES
                                                             activeApp:chosen.app
                                                              headline:[NSString stringWithFormat:@"%@: %@", appDisplayName, details]
                                                               subline:summaryLine]];
    } else {
        self.lastPublishedKey = nil;
        [self updateStatus:[[HROrchestratorStatus alloc] initWithState:HRRpcConnectionStateDiscordUnavailable
                                                          hasActiveApp:YES
                                                             activeApp:chosen.app
                                                              headline:[NSString stringWithFormat:@"Detected %@ (Waiting for Discord desktop...)", appDisplayName]
                                                               subline:details]];
    }
}

- (void)updateAppTimerForKind:(HRAppKind)kind primaryItem:(nullable NSString *)primaryItem resetOnItemChange:(BOOL)resetOnItemChange {
    NSNumber *key = @(kind);
    int64_t now = (int64_t)[[NSDate date] timeIntervalSince1970];

    if (!self.appStartTimestamps[key]) {
        self.appStartTimestamps[key] = @(now);
        if (primaryItem) self.lastPrimaryItems[key] = primaryItem;
        else [self.lastPrimaryItems removeObjectForKey:key];
        return;
    }

    if (resetOnItemChange) {
        NSString *prev = self.lastPrimaryItems[key];
        BOOL same = (prev == primaryItem) || (prev && primaryItem && [prev isEqualToString:primaryItem]);
        if (!same) {
            self.appStartTimestamps[key] = @(now);
        }
    }

    if (primaryItem) self.lastPrimaryItems[key] = primaryItem;
    else [self.lastPrimaryItems removeObjectForKey:key];
}

- (HRActiveAppActivity *)selectWinningActivityFromDetected:(NSDictionary<NSNumber *, HRActiveAppActivity *> *)detected
                                             foregroundPid:(pid_t)foregroundPid
                                                  settings:(HRAppSettings *)settings {
    if (settings.preferForegroundApp) {
        for (NSNumber *kindNum in detected) {
            HRActiveAppActivity *act = detected[kindNum];
            if (act.processId == foregroundPid) {
                self.hasLastForegroundApp = YES;
                self.lastForegroundApp = (HRAppKind)kindNum.integerValue;
                return act;
            }
        }

        if (self.hasLastForegroundApp) {
            HRActiveAppActivity *sticky = detected[@(self.lastForegroundApp)];
            if (sticky) {
                return sticky;
            }
        }
    }

    for (NSNumber *priorityKind in settings.priorityOrder) {
        HRActiveAppActivity *match = detected[priorityKind];
        if (match) {
            return match;
        }
    }

    return detected.allValues.firstObject;
}

static NSString *HRReplaceCaseInsensitive(NSString *source, NSString *target, NSString *replacement) {
    if (!source) return @"";
    return [source stringByReplacingOccurrencesOfString:target
                                             withString:replacement ?: @""
                                                options:NSCaseInsensitiveSearch
                                                  range:NSMakeRange(0, source.length)];
}

+ (void)formatActivityText:(HRActiveAppActivity *)activity
                  settings:(HRAppSettings *)settings
                   details:(NSString * _Nonnull * _Nonnull)outDetails
                     state:(NSString * _Nullable * _Nullable)outState {
    NSString *appName = HRAppKindDisplayName(activity.app);

    if (!activity.isEditingItem || activity.primaryItem.length == 0) {
        NSString *idleLabel = activity.secondaryContext.length > 0 ? activity.secondaryContext : @"Idle";
        *outDetails = idleLabel;
        if (outState) *outState = [NSString stringWithFormat:@"in %@", appName];
        return;
    }

    switch (activity.app) {
        case HRAppKindDaVinciResolve: {
            NSString *d = HRReplaceCaseInsensitive(settings.resolveDetailsTemplate, @"{project}", activity.primaryItem);
            d = HRReplaceCaseInsensitive(d, @"{app}", appName);
            NSString *s = HRReplaceCaseInsensitive(settings.resolveStateTemplate, @"{project}", activity.primaryItem);
            s = HRReplaceCaseInsensitive(s, @"{app}", appName);
            *outDetails = d;
            if (outState) *outState = s;
            return;
        }
        case HRAppKindBibisco: {
            NSString *d = HRReplaceCaseInsensitive(settings.bibiscoDetailsTemplate, @"{page}", activity.primaryItem);
            d = HRReplaceCaseInsensitive(d, @"{project}", activity.secondaryContext ?: @"");
            d = HRReplaceCaseInsensitive(d, @"{app}", appName);

            NSString *s = nil;
            if (activity.secondaryContext.length > 0) {
                s = HRReplaceCaseInsensitive(settings.bibiscoStateTemplate, @"{project}", activity.secondaryContext);
                s = HRReplaceCaseInsensitive(s, @"{page}", activity.primaryItem);
                s = HRReplaceCaseInsensitive(s, @"{app}", appName);
            } else {
                s = [NSString stringWithFormat:@"in %@", appName];
            }
            *outDetails = d;
            if (outState) *outState = s;
            return;
        }
        case HRAppKindWorldPainter: {
            NSString *d = HRReplaceCaseInsensitive(settings.worldPainterDetailsTemplate, @"{map}", activity.primaryItem);
            d = HRReplaceCaseInsensitive(d, @"{app}", appName);

            NSString *s = nil;
            if (settings.worldPainterShowDimension && activity.secondaryContext.length > 0) {
                s = [NSString stringWithFormat:@"%@ \u2022 %@", appName, activity.secondaryContext];
            } else {
                s = HRReplaceCaseInsensitive(settings.worldPainterStateTemplate, @"{map}", activity.primaryItem);
                s = HRReplaceCaseInsensitive(s, @"{app}", appName);
            }
            *outDetails = d;
            if (outState) *outState = s;
            return;
        }
    }

    *outDetails = [NSString stringWithFormat:@"editing %@", activity.primaryItem];
    if (outState) *outState = [NSString stringWithFormat:@"in %@", appName];
}

- (void)updateStatus:(HROrchestratorStatus *)next {
    [self.statusLock lock];
    if ([self.storedStatus isEqual:next]) {
        [self.statusLock unlock];
        return;
    }
    self.storedStatus = next;
    [self.statusLock unlock];

    [[NSNotificationCenter defaultCenter] postNotificationName:HROrchestratorStatusDidChangeNotification
                                                        object:self
                                                      userInfo:@{ @"status": next }];
}

@end

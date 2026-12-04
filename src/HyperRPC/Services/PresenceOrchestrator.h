#import <Foundation/Foundation.h>
#import "../Configuration/SettingsService.h"
#import "../Detection/ActiveAppActivity.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, HRRpcConnectionState) {
    HRRpcConnectionStateIdle = 0,
    HRRpcConnectionStatePaused,
    HRRpcConnectionStateMissingClientId,
    HRRpcConnectionStateDiscordUnavailable,
    HRRpcConnectionStateActive,
};

extern NSNotificationName const HROrchestratorStatusDidChangeNotification;

@interface HROrchestratorStatus : NSObject
@property (nonatomic, assign, readonly) HRRpcConnectionState state;
@property (nonatomic, assign, readonly) BOOL hasActiveApp;
@property (nonatomic, assign, readonly) HRAppKind activeApp;
@property (nonatomic, copy, readonly) NSString *headline;
@property (nonatomic, copy, readonly, nullable) NSString *subline;

- (instancetype)initWithState:(HRRpcConnectionState)state
                 hasActiveApp:(BOOL)hasActiveApp
                    activeApp:(HRAppKind)activeApp
                     headline:(NSString *)headline
                      subline:(nullable NSString *)subline;
@end

/// Coordinates periodic lightweight app detection, foreground tracking, elapsed timers,
/// and deduplicated Discord IPC Rich Presence updates.
@interface HRPresenceOrchestrator : NSObject

@property (nonatomic, strong, readonly) HROrchestratorStatus *currentStatus;
@property (nonatomic, assign) BOOL isPaused;

- (instancetype)initWithSettingsService:(HRSettingsService *)settingsService NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)start;
- (void)stopAndClear;
- (void)triggerImmediateRefresh;

+ (void)formatActivityText:(HRActiveAppActivity *)activity
                  settings:(HRAppSettings *)settings
                   details:(NSString * _Nonnull * _Nonnull)outDetails
                     state:(NSString * _Nullable * _Nullable)outState;

@end

NS_ASSUME_NONNULL_END

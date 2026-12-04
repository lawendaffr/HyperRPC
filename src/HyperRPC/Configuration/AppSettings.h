#import <Foundation/Foundation.h>
#import "../Detection/AppKind.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString *const HRDefaultResolveLogoUrl;
extern NSString *const HRDefaultBibiscoLogoUrl;
extern NSString *const HRDefaultWorldPainterLogoUrl;

/// Application configuration automatically created and persisted at
/// ~/Library/Application Support/HyperRPC/config.json.
/// Uses the same JSON schema as Windows HyperRPC and a single Discord Application ID.
@interface HRAppSettings : NSObject <NSCopying>

@property (nonatomic, copy) NSString *discordClientId;

@property (nonatomic, copy) NSString *resolveImage;
@property (nonatomic, copy) NSString *bibiscoImage;
@property (nonatomic, copy) NSString *worldPainterImage;

@property (nonatomic, assign) BOOL enableDaVinciResolve;
@property (nonatomic, assign) BOOL enableBibisco;
@property (nonatomic, assign) BOOL enableWorldPainter;

@property (nonatomic, assign) NSInteger pollingIntervalMs;
@property (nonatomic, assign) BOOL preferForegroundApp;
@property (nonatomic, assign) BOOL showIdleWhenNoProject;
@property (nonatomic, assign) BOOL resetTimerOnProjectSwitch;
@property (nonatomic, assign) BOOL worldPainterShowDimension;

@property (nonatomic, copy) NSString *resolveDetailsTemplate;
@property (nonatomic, copy) NSString *resolveStateTemplate;
@property (nonatomic, copy) NSString *bibiscoDetailsTemplate;
@property (nonatomic, copy) NSString *bibiscoStateTemplate;
@property (nonatomic, copy) NSString *worldPainterDetailsTemplate;
@property (nonatomic, copy) NSString *worldPainterStateTemplate;

/// Array of NSNumber wrapping HRAppKind.
@property (nonatomic, copy) NSArray<NSNumber *> *priorityOrder;

@property (nonatomic, readonly) BOOL hasClientId;

- (BOOL)isAppEnabled:(HRAppKind)kind;
- (NSString *)largeImageForApp:(HRAppKind)kind;
- (void)normalize;

- (NSDictionary<NSString *, id> *)toJSONDictionary;
+ (instancetype)fromJSONDictionary:(NSDictionary<NSString *, id> *)dict;

@end

NS_ASSUME_NONNULL_END

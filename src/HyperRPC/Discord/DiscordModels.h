#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(int32_t, HRDiscordOpcode) {
    HRDiscordOpcodeHandshake = 0,
    HRDiscordOpcodeFrame     = 1,
    HRDiscordOpcodeClose     = 2,
    HRDiscordOpcodePing      = 3,
    HRDiscordOpcodePong      = 4,
};

@interface HRDiscordAssets : NSObject
@property (nonatomic, copy, nullable) NSString *largeImage;
@property (nonatomic, copy, nullable) NSString *largeText;
@property (nonatomic, copy, nullable) NSString *smallImage;
@property (nonatomic, copy, nullable) NSString *smallText;

- (NSDictionary<NSString *, id> *)toJSONDictionary;
@end

@interface HRDiscordActivityPayload : NSObject
@property (nonatomic, copy, nullable) NSString *details;
@property (nonatomic, copy, nullable) NSString *state;
@property (nonatomic, assign) int64_t startTimestamp;
@property (nonatomic, assign) BOOL hasStartTimestamp;
@property (nonatomic, strong, nullable) HRDiscordAssets *assets;
@property (nonatomic, assign) BOOL instance;

- (NSDictionary<NSString *, id> *)toJSONDictionary;

/// Trims whitespace, ensures >= 2 chars (Discord rejects 1-char strings), and truncates at 128 chars.
+ (nullable NSString *)sanitizeDiscordText:(nullable NSString *)value;
@end

NS_ASSUME_NONNULL_END

#import "DiscordModels.h"

@implementation HRDiscordAssets

- (NSDictionary<NSString *, id> *)toJSONDictionary {
    NSMutableDictionary<NSString *, id> *dict = [NSMutableDictionary dictionary];
    if (self.largeImage.length > 0) dict[@"large_image"] = self.largeImage;
    if (self.largeText.length > 0)  dict[@"large_text"]  = self.largeText;
    if (self.smallImage.length > 0) dict[@"small_image"] = self.smallImage;
    if (self.smallText.length > 0)  dict[@"small_text"]  = self.smallText;
    return dict;
}

@end

@implementation HRDiscordActivityPayload

+ (nullable NSString *)sanitizeDiscordText:(nullable NSString *)value {
    if (![value isKindOfClass:[NSString class]]) {
        return nil;
    }

    NSString *trimmed = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return nil;
    }

    if (trimmed.length == 1) {
        return [trimmed stringByAppendingString:@" "];
    }

    if (trimmed.length > 128) {
        NSRange range = [trimmed rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 125)];
        NSString *prefix = [trimmed substringWithRange:range];
        if (prefix.length > 125) {
            prefix = [trimmed substringToIndex:125];
        }
        return [prefix stringByAppendingString:@"..."];
    }

    return trimmed;
}

- (NSDictionary<NSString *, id> *)toJSONDictionary {
    NSMutableDictionary<NSString *, id> *dict = [NSMutableDictionary dictionary];
    if (self.details.length > 0) {
        dict[@"details"] = self.details;
    }
    if (self.state.length > 0) {
        dict[@"state"] = self.state;
    }
    if (self.hasStartTimestamp && self.startTimestamp > 0) {
        dict[@"timestamps"] = @{ @"start": @(self.startTimestamp) };
    }
    if (self.assets) {
        NSDictionary *assetsDict = [self.assets toJSONDictionary];
        if (assetsDict.count > 0) {
            dict[@"assets"] = assetsDict;
        }
    }
    dict[@"instance"] = @(self.instance);
    return dict;
}

@end

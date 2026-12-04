#import <Foundation/Foundation.h>
#import "AppKind.h"

NS_ASSUME_NONNULL_BEGIN

@class HRSystemWindowSnapshot;

/// Represents the live state extracted from a running creative application.
@interface HRActiveAppActivity : NSObject

@property (nonatomic, assign, readonly) HRAppKind app;
@property (nonatomic, assign, readonly) pid_t processId;
@property (nonatomic, assign, readonly) BOOL isEditingItem;
@property (nonatomic, copy, readonly, nullable) NSString *primaryItem;
@property (nonatomic, copy, readonly, nullable) NSString *secondaryContext;

- (instancetype)initWithApp:(HRAppKind)app
                  processId:(pid_t)processId
              isEditingItem:(BOOL)isEditingItem
                primaryItem:(nullable NSString *)primaryItem
           secondaryContext:(nullable NSString *)secondaryContext NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

@protocol HRAppDetector <NSObject>
@property (nonatomic, readonly) HRAppKind kind;
- (nullable HRActiveAppActivity *)detectInSnapshot:(HRSystemWindowSnapshot *)snapshot;
@optional
- (void)shutdown;
@end

NS_ASSUME_NONNULL_END

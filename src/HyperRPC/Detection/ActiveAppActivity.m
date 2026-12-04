#import "ActiveAppActivity.h"

@implementation HRActiveAppActivity

- (instancetype)initWithApp:(HRAppKind)app
                  processId:(pid_t)processId
              isEditingItem:(BOOL)isEditingItem
                primaryItem:(nullable NSString *)primaryItem
           secondaryContext:(nullable NSString *)secondaryContext {
    self = [super init];
    if (self) {
        _app = app;
        _processId = processId;
        _isEditingItem = isEditingItem;
        _primaryItem = [primaryItem copy];
        _secondaryContext = [secondaryContext copy];
    }
    return self;
}

@end

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface HRBibiscoProjectData : NSObject
@property (nonatomic, copy) NSString *projectId;
@property (nonatomic, copy) NSString *projectName;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *chapters;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *scenes;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *mainCharacters;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *secondaryCharacters;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *locations;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *objects;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *strands;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *notes;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *groups;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *mindMaps;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *bookMatter;

- (instancetype)initWithProjectId:(NSString *)projectId projectName:(NSString *)projectName;
@end

/// Reads Bibisco's active session log and LokiJS project JSON files using non-locking reads
/// and timestamp caching so zero disk I/O occurs when files have not changed.
@interface HRBibiscoProjectReader : NSObject

- (instancetype)initWithAppDataDirectory:(nullable NSString *)bibiscoAppDataDir NS_DESIGNATED_INITIALIZER;
- (instancetype)init;

- (nullable HRBibiscoProjectData *)tryGetActiveProject;

+ (void)parseLogForActiveProject:(NSString *)logContent
                       projectId:(NSString * _Nullable * _Nullable)outProjectId
                          dbPath:(NSString * _Nullable * _Nullable)outDbPath
                           title:(NSString * _Nullable * _Nullable)outTitle;

+ (nullable HRBibiscoProjectData *)parseProjectJson:(NSString *)json fallbackId:(NSString *)fallbackId;

@end

NS_ASSUME_NONNULL_END

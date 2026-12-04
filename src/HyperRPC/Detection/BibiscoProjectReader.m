#import "BibiscoProjectReader.h"

@implementation HRBibiscoProjectData

- (instancetype)initWithProjectId:(NSString *)projectId projectName:(NSString *)projectName {
    self = [super init];
    if (self) {
        _projectId = [projectId copy];
        _projectName = [projectName copy];
        _chapters = [NSMutableDictionary dictionary];
        _scenes = [NSMutableDictionary dictionary];
        _mainCharacters = [NSMutableDictionary dictionary];
        _secondaryCharacters = [NSMutableDictionary dictionary];
        _locations = [NSMutableDictionary dictionary];
        _objects = [NSMutableDictionary dictionary];
        _strands = [NSMutableDictionary dictionary];
        _notes = [NSMutableDictionary dictionary];
        _groups = [NSMutableDictionary dictionary];
        _mindMaps = [NSMutableDictionary dictionary];
        _bookMatter = [NSMutableDictionary dictionary];
    }
    return self;
}

@end

@interface HRBibiscoProjectReader ()
@property (nonatomic, copy) NSString *bibiscoAppDataDir;

@property (nonatomic, strong, nullable) NSDate *cachedBibiscoJsonMtime;
@property (nonatomic, copy, nullable) NSString *cachedProjectsDirectory;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *cachedProjectNamesById;

@property (nonatomic, assign) unsigned long long cachedLogLength;
@property (nonatomic, strong, nullable) NSDate *cachedLogMtime;
@property (nonatomic, copy, nullable) NSString *cachedLogPath;
@property (nonatomic, copy, nullable) NSString *cachedActiveProjectId;
@property (nonatomic, copy, nullable) NSString *cachedActiveDbPath;
@property (nonatomic, copy, nullable) NSString *cachedLogProjectTitle;

@property (nonatomic, copy, nullable) NSString *cachedProjectDbFile;
@property (nonatomic, strong, nullable) NSDate *cachedProjectDbMtime;
@property (nonatomic, strong, nullable) HRBibiscoProjectData *cachedProjectData;
@end

@implementation HRBibiscoProjectReader

- (instancetype)init {
    return [self initWithAppDataDirectory:nil];
}

- (instancetype)initWithAppDataDirectory:(nullable NSString *)bibiscoAppDataDir {
    self = [super init];
    if (self) {
        if (bibiscoAppDataDir.length > 0) {
            _bibiscoAppDataDir = [bibiscoAppDataDir copy];
        } else {
            NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
            NSString *base = paths.firstObject ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"];
            _bibiscoAppDataDir = [base stringByAppendingPathComponent:@"bibisco"];
        }
        _cachedProjectNamesById = [NSMutableDictionary dictionary];
        _cachedLogLength = ULLONG_MAX;
    }
    return self;
}

+ (NSRegularExpression *)loadedProjectRegex {
    static NSRegularExpression *rx = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        rx = [NSRegularExpression regularExpressionWithPattern:@"Loaded project:\\s*([^\\s/\\\\]+)\\s*-\\s*title:\\s*(.+?)\\s*-\\s*Firebase project id:"
                                                       options:0
                                                         error:nil];
    });
    return rx;
}

+ (NSRegularExpression *)databaseLoadedOrCreatedRegex {
    static NSRegularExpression *rx = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        rx = [NSRegularExpression regularExpressionWithPattern:@"Database\\s+(.+?[/\\\\]([^\\s/\\\\]+)\\.json)\\s+(?:loaded|created)!"
                                                       options:0
                                                         error:nil];
    });
    return rx;
}

+ (NSRegularExpression *)openProjectRegex {
    static NSRegularExpression *rx = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        rx = [NSRegularExpression regularExpressionWithPattern:@"Open project\\s+([^\\s/\\\\]+)"
                                                       options:0
                                                         error:nil];
    });
    return rx;
}

- (nullable HRBibiscoProjectData *)tryGetActiveProject {
    [self refreshGlobalBibiscoJsonIfNeeded];
    [self refreshActiveProjectFromLogIfNeeded];

    if (self.cachedActiveProjectId.length == 0) {
        return nil;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dbFile = self.cachedActiveDbPath;
    if ((dbFile.length == 0 || ![fm fileExistsAtPath:dbFile]) && self.cachedProjectsDirectory.length > 0) {
        NSString *projDir = [self.cachedProjectsDirectory stringByAppendingPathComponent:self.cachedActiveProjectId];
        dbFile = [projDir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.json", self.cachedActiveProjectId]];
    }

    if (dbFile.length > 0 && [fm fileExistsAtPath:dbFile]) {
        HRBibiscoProjectData *parsed = [self loadProjectDatabaseIfChanged:dbFile fallbackProjectId:self.cachedActiveProjectId];
        if (parsed) {
            return parsed;
        }
    }

    NSString *fallbackName = self.cachedLogProjectTitle
        ?: self.cachedProjectNamesById[self.cachedActiveProjectId.lowercaseString]
        ?: self.cachedActiveProjectId;

    return [[HRBibiscoProjectData alloc] initWithProjectId:self.cachedActiveProjectId
                                               projectName:fallbackName];
}

+ (void)parseLogForActiveProject:(NSString *)logContent
                       projectId:(NSString * _Nullable * _Nullable)outProjectId
                          dbPath:(NSString * _Nullable * _Nullable)outDbPath
                           title:(NSString * _Nullable * _Nullable)outTitle {
    if (outProjectId) *outProjectId = nil;
    if (outDbPath) *outDbPath = nil;
    if (outTitle) *outTitle = nil;

    if (logContent.length == 0) {
        return;
    }

    NSRange lastStartup = [logContent rangeOfString:@"*** Electron version:" options:NSBackwardsSearch];
    NSString *relevant = (lastStartup.location != NSNotFound)
        ? [logContent substringFromIndex:lastStartup.location]
        : logContent;

    NSRegularExpression *loadedRx = [self loadedProjectRegex];
    NSRegularExpression *dbRx = [self databaseLoadedOrCreatedRegex];
    NSRegularExpression *openRx = [self openProjectRegex];

    __block NSString *activeId = nil;
    __block NSString *dbPath = nil;
    __block NSString *title = nil;

    [relevant enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        (void)stop;
        if (line.length == 0) return;

        if ([line containsString:@"ProjectService: close project"]) {
            activeId = nil;
            dbPath = nil;
            title = nil;
            return;
        }

        NSRange fullRange = NSMakeRange(0, line.length);

        NSTextCheckingResult *loadedMatch = [loadedRx firstMatchInString:line options:0 range:fullRange];
        if (loadedMatch && loadedMatch.numberOfRanges >= 3) {
            activeId = [[line substringWithRange:[loadedMatch rangeAtIndex:1]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            title = [[line substringWithRange:[loadedMatch rangeAtIndex:2]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            return;
        }

        NSTextCheckingResult *dbMatch = [dbRx firstMatchInString:line options:0 range:fullRange];
        if (dbMatch && dbMatch.numberOfRanges >= 3) {
            NSString *candidatePath = [[line substringWithRange:[dbMatch rangeAtIndex:1]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSString *candidateId = [[line substringWithRange:[dbMatch rangeAtIndex:2]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (!activeId || [activeId caseInsensitiveCompare:candidateId] == NSOrderedSame) {
                activeId = candidateId;
                dbPath = candidatePath;
            }
            return;
        }

        NSTextCheckingResult *openMatch = [openRx firstMatchInString:line options:0 range:fullRange];
        if (openMatch && openMatch.numberOfRanges >= 2) {
            activeId = [[line substringWithRange:[openMatch rangeAtIndex:1]] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }];

    if (outProjectId) *outProjectId = activeId;
    if (outDbPath) *outDbPath = dbPath;
    if (outTitle) *outTitle = title;
}

+ (nullable HRBibiscoProjectData *)parseProjectJson:(NSString *)json fallbackId:(NSString *)fallbackId {
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return nil;

    NSError *err = nil;
    id rootObj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (err || ![rootObj isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    NSArray *collections = rootObj[@"collections"];
    if (![collections isKindOfClass:[NSArray class]]) {
        return nil;
    }

    NSString *projectId = fallbackId;
    NSString *projectName = @"";

    // First pass: extract project collection metadata
    for (id colObj in collections) {
        if (![colObj isKindOfClass:[NSDictionary class]]) continue;
        NSString *colName = colObj[@"name"];
        if (![colName isKindOfClass:[NSString class]] || ![colName isEqualToString:@"project"]) {
            continue;
        }
        NSArray *dataArr = colObj[@"data"];
        if ([dataArr isKindOfClass:[NSArray class]] && dataArr.count > 0 && [dataArr[0] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *info = dataArr[0];
            if ([info[@"id"] isKindOfClass:[NSString class]] && [info[@"id"] length] > 0) {
                projectId = info[@"id"];
            }
            if ([info[@"name"] isKindOfClass:[NSString class]]) {
                projectName = [info[@"name"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            }
        }
        break;
    }

    if (projectName.length == 0) {
        return nil;
    }

    HRBibiscoProjectData *result = [[HRBibiscoProjectData alloc] initWithProjectId:projectId projectName:projectName];

    // Second pass: index named entities by $loki id
    for (id colObj in collections) {
        if (![colObj isKindOfClass:[NSDictionary class]]) continue;
        NSString *colName = colObj[@"name"];
        NSArray *dataArr = colObj[@"data"];
        if (![colName isKindOfClass:[NSString class]] || ![dataArr isKindOfClass:[NSArray class]]) {
            continue;
        }

        if ([colName isEqualToString:@"chapters"]) {
            [self populateNamedItems:dataArr target:result.chapters primaryField:@"title" secondaryField:nil fallbackPrefix:@"Chapter"];
        } else if ([colName isEqualToString:@"scenes"]) {
            [self populateNamedItems:dataArr target:result.scenes primaryField:@"title" secondaryField:nil fallbackPrefix:@"Scene"];
        } else if ([colName isEqualToString:@"maincharacters"]) {
            [self populateNamedItems:dataArr target:result.mainCharacters primaryField:@"name" secondaryField:nil fallbackPrefix:nil];
        } else if ([colName isEqualToString:@"secondarycharacters"]) {
            [self populateNamedItems:dataArr target:result.secondaryCharacters primaryField:@"name" secondaryField:nil fallbackPrefix:nil];
        } else if ([colName isEqualToString:@"locations"]) {
            [self populateLocations:dataArr target:result.locations];
        } else if ([colName isEqualToString:@"objects"]) {
            [self populateNamedItems:dataArr target:result.objects primaryField:@"name" secondaryField:nil fallbackPrefix:nil];
        } else if ([colName isEqualToString:@"strands"]) {
            [self populateNamedItems:dataArr target:result.strands primaryField:@"name" secondaryField:nil fallbackPrefix:nil];
        } else if ([colName isEqualToString:@"notes"]) {
            [self populateNamedItems:dataArr target:result.notes primaryField:@"name" secondaryField:@"title" fallbackPrefix:nil];
        } else if ([colName isEqualToString:@"groups"]) {
            [self populateNamedItems:dataArr target:result.groups primaryField:@"name" secondaryField:nil fallbackPrefix:nil];
        } else if ([colName isEqualToString:@"mindmaps"]) {
            [self populateNamedItems:dataArr target:result.mindMaps primaryField:@"name" secondaryField:nil fallbackPrefix:nil];
        } else if ([colName isEqualToString:@"bookmatter"]) {
            [self populateNamedItems:dataArr target:result.bookMatter primaryField:@"title" secondaryField:@"name" fallbackPrefix:nil];
        }
    }

    return result;
}

+ (void)populateNamedItems:(NSArray *)dataArr
                    target:(NSMutableDictionary<NSNumber *, NSString *> *)target
              primaryField:(NSString *)primaryField
            secondaryField:(nullable NSString *)secondaryField
            fallbackPrefix:(nullable NSString *)fallbackPrefix {
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (id itemObj in dataArr) {
        if (![itemObj isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *item = itemObj;
        NSNumber *lokiId = item[@"$loki"];
        if (![lokiId isKindOfClass:[NSNumber class]]) continue;

        NSString *label = nil;
        if ([item[primaryField] isKindOfClass:[NSString class]]) {
            label = [item[primaryField] stringByTrimmingCharactersInSet:ws];
        }
        if (label.length == 0 && secondaryField && [item[secondaryField] isKindOfClass:[NSString class]]) {
            label = [item[secondaryField] stringByTrimmingCharactersInSet:ws];
        }
        if (label.length == 0 && fallbackPrefix) {
            NSNumber *posNum = [item[@"position"] isKindOfClass:[NSNumber class]] ? item[@"position"] : lokiId;
            label = [NSString stringWithFormat:@"%@ #%@", fallbackPrefix, posNum];
        }
        if (label.length > 0) {
            target[@(lokiId.integerValue)] = label;
        }
    }
}

+ (void)populateLocations:(NSArray *)dataArr target:(NSMutableDictionary<NSNumber *, NSString *> *)target {
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (id itemObj in dataArr) {
        if (![itemObj isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *item = itemObj;
        NSNumber *lokiId = item[@"$loki"];
        if (![lokiId isKindOfClass:[NSNumber class]]) continue;

        NSString *loc = [item[@"location"] isKindOfClass:[NSString class]] ? [item[@"location"] stringByTrimmingCharactersInSet:ws] : nil;
        NSString *city = [item[@"city"] isKindOfClass:[NSString class]] ? [item[@"city"] stringByTrimmingCharactersInSet:ws] : nil;
        NSString *name = [item[@"name"] isKindOfClass:[NSString class]] ? [item[@"name"] stringByTrimmingCharactersInSet:ws] : nil;

        NSString *combined = nil;
        if (loc.length > 0 && city.length > 0) {
            combined = [NSString stringWithFormat:@"%@ (%@)", loc, city];
        } else if (loc.length > 0) {
            combined = loc;
        } else if (name.length > 0) {
            combined = name;
        } else if (city.length > 0) {
            combined = city;
        }

        if (combined.length > 0) {
            target[@(lokiId.integerValue)] = combined;
        }
    }
}

#pragma mark - Private Cached File I/O

- (void)refreshGlobalBibiscoJsonIfNeeded {
    NSString *jsonPath = [self.bibiscoAppDataDir stringByAppendingPathComponent:@"bibisco.json"];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attrs = [fm attributesOfItemAtPath:jsonPath error:nil];
    if (!attrs) return;

    NSDate *mtime = attrs[NSFileModificationDate];
    if (mtime && self.cachedBibiscoJsonMtime && [mtime isEqualToDate:self.cachedBibiscoJsonMtime] && self.cachedProjectsDirectory) {
        return;
    }

    NSData *data = [NSData dataWithContentsOfFile:jsonPath options:0 error:nil];
    if (!data) return;

    id rootObj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![rootObj isKindOfClass:[NSDictionary class]]) return;

    NSArray *collections = rootObj[@"collections"];
    if (![collections isKindOfClass:[NSArray class]]) return;

    NSMutableDictionary<NSString *, NSString *> *projectMap = [NSMutableDictionary dictionary];
    NSString *projectsDir = nil;

    for (id colObj in collections) {
        if (![colObj isKindOfClass:[NSDictionary class]]) continue;
        NSString *colName = colObj[@"name"];
        NSArray *dataArr = colObj[@"data"];
        if (![colName isKindOfClass:[NSString class]] || ![dataArr isKindOfClass:[NSArray class]]) continue;

        if ([colName isEqualToString:@"properties"]) {
            for (id propObj in dataArr) {
                if (![propObj isKindOfClass:[NSDictionary class]]) continue;
                if ([propObj[@"name"] isEqualToString:@"projectsDirectory"] && [propObj[@"value"] isKindOfClass:[NSString class]]) {
                    projectsDir = propObj[@"value"];
                }
            }
        } else if ([colName isEqualToString:@"projects"]) {
            for (id projObj in dataArr) {
                if (![projObj isKindOfClass:[NSDictionary class]]) continue;
                NSString *pid = projObj[@"id"];
                NSString *pname = projObj[@"name"];
                if ([pid isKindOfClass:[NSString class]] && pid.length > 0 && [pname isKindOfClass:[NSString class]]) {
                    NSString *trimmed = [pname stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    if (trimmed.length > 0) {
                        projectMap[pid.lowercaseString] = trimmed;
                    }
                }
            }
        }
    }

    self.cachedProjectsDirectory = projectsDir;
    self.cachedProjectNamesById = projectMap;
    self.cachedBibiscoJsonMtime = mtime;
}

- (nullable NSString *)resolveBibiscoLogPath {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *primary = [[self.bibiscoAppDataDir stringByAppendingPathComponent:@"logs"] stringByAppendingPathComponent:@"bibisco.log"];
    if ([fm fileExistsAtPath:primary]) {
        return primary;
    }

    NSString *macLogs = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/bibisco/bibisco.log"];
    if ([fm fileExistsAtPath:macLogs]) {
        return macLogs;
    }
    return nil;
}

- (void)refreshActiveProjectFromLogIfNeeded {
    NSString *logPath = [self resolveBibiscoLogPath];
    if (!logPath) return;

    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:logPath error:nil];
    if (!attrs) return;

    unsigned long long fileLen = [attrs[NSFileSize] unsignedLongLongValue];
    NSDate *mtime = attrs[NSFileModificationDate];

    if ([logPath isEqualToString:self.cachedLogPath] &&
        fileLen == self.cachedLogLength &&
        mtime && self.cachedLogMtime && [mtime isEqualToDate:self.cachedLogMtime]) {
        return;
    }

    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:logPath];
    if (!fh) return;

    @try {
        const unsigned long long maxTailBytes = 256 * 1024;
        if (fileLen > maxTailBytes) {
            [fh seekToFileOffset:fileLen - maxTailBytes];
        }
        NSData *tailData = [fh readDataToEndOfFile];
        [fh closeFile];

        NSString *tailText = [[NSString alloc] initWithData:tailData encoding:NSUTF8StringEncoding];
        if (!tailText) {
            tailText = [[NSString alloc] initWithData:tailData encoding:NSISOLatin1StringEncoding];
        }
        if (!tailText) return;

        NSString *activeId = nil;
        NSString *dbPath = nil;
        NSString *title = nil;
        [HRBibiscoProjectReader parseLogForActiveProject:tailText projectId:&activeId dbPath:&dbPath title:&title];

        self.cachedActiveProjectId = activeId;
        self.cachedActiveDbPath = dbPath;
        self.cachedLogProjectTitle = title;
        self.cachedLogPath = logPath;
        self.cachedLogLength = fileLen;
        self.cachedLogMtime = mtime;
    } @catch (NSException *ex) {
        (void)ex;
    }
}

- (nullable HRBibiscoProjectData *)loadProjectDatabaseIfChanged:(NSString *)dbFilePath fallbackProjectId:(NSString *)fallbackId {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:dbFilePath error:nil];
    if (!attrs) return self.cachedProjectData;

    NSDate *mtime = attrs[NSFileModificationDate];
    if (self.cachedProjectData &&
        [self.cachedProjectDbFile isEqualToString:dbFilePath] &&
        mtime && self.cachedProjectDbMtime && [mtime isEqualToDate:self.cachedProjectDbMtime]) {
        return self.cachedProjectData;
    }

    NSData *data = [NSData dataWithContentsOfFile:dbFilePath options:0 error:nil];
    if (!data) return self.cachedProjectData;

    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!json) return self.cachedProjectData;

    HRBibiscoProjectData *parsed = [HRBibiscoProjectReader parseProjectJson:json fallbackId:fallbackId];
    if (parsed) {
        self.cachedProjectDbFile = dbFilePath;
        self.cachedProjectDbMtime = mtime;
        self.cachedProjectData = parsed;
        return parsed;
    }

    return self.cachedProjectData;
}

@end

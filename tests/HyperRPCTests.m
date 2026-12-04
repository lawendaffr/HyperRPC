#import <Foundation/Foundation.h>
#import <sys/socket.h>
#import <sys/un.h>
#import <unistd.h>
#import <signal.h>

#import "../src/HyperRPC/Configuration/AppSettings.h"
#import "../src/HyperRPC/Configuration/SettingsService.h"
#import "../src/HyperRPC/Configuration/LaunchAgentManager.h"
#import "../src/HyperRPC/Detection/AppKind.h"
#import "../src/HyperRPC/Detection/ActiveAppActivity.h"
#import "../src/HyperRPC/Detection/ProcessSnapshotService.h"
#import "../src/HyperRPC/Detection/DaVinciResolveDetector.h"
#import "../src/HyperRPC/Detection/WorldPainterDetector.h"
#import "../src/HyperRPC/Detection/BibiscoProjectReader.h"
#import "../src/HyperRPC/Detection/BibiscoAccessibilityReader.h"
#import "../src/HyperRPC/Detection/BibiscoDetector.h"
#import "../src/HyperRPC/Discord/DiscordModels.h"
#import "../src/HyperRPC/Discord/DiscordIpcClient.h"
#import "../src/HyperRPC/Services/PresenceOrchestrator.h"

static int gTestsRun = 0;
static int gTestsFailed = 0;

#define HR_ASSERT(cond, msg, ...) do { \
    if (!(cond)) { \
        fprintf(stderr, "  [FAIL] %s:%d: " msg "\n", __FILE__, __LINE__, ##__VA_ARGS__); \
        gTestsFailed++; \
        return; \
    } \
} while (0)

#define HR_ASSERT_EQ_STR(expected, actual) do { \
    NSString *_e = (expected); \
    NSString *_a = (actual); \
    BOOL _eq = (_e == _a) || (_e && _a && [_e isEqualToString:_a]); \
    if (!_eq) { \
        fprintf(stderr, "  [FAIL] %s:%d: expected '%s', got '%s'\n", __FILE__, __LINE__, \
                _e ? _e.UTF8String : "(nil)", _a ? _a.UTF8String : "(nil)"); \
        gTestsFailed++; \
        return; \
    } \
} while (0)

#define RUN_TEST(fn) do { \
    gTestsRun++; \
    int _before = gTestsFailed; \
    fn(); \
    if (gTestsFailed == _before) { \
        printf("  [PASS] %s\n", #fn); \
    } \
} while (0)

#pragma mark - DaVinci Resolve Tests

static void testDaVinciResolveWindowTitleParsing(void) {
    NSArray<NSArray<NSString *> *> *cases = @[
        @[@"DaVinci Resolve - Music Video Final", @"Music Video Final"],
        @[@"DaVinci Resolve Studio - Documentary Cut v4", @"Documentary Cut v4"],
        @[@"DaVinci Resolve by Blackmagic Design - Legacy Timeline", @"Legacy Timeline"],
        @[@"DaVinci Resolve Studio - Commercial - 30s *", @"Commercial - 30s"],
        @[@"DaVinci Resolve - Short Film [Edited]", @"Short Film"],
        @[@"DaVinci Resolve - Graded Cut [*]", @"Graded Cut"],
    ];

    for (NSArray<NSString *> *pair in cases) {
        NSString *project = nil;
        BOOL matched = [HRDaVinciResolveDetector tryParseWindowTitle:pair[0] projectName:&project];
        HR_ASSERT(matched, "Expected match for '%s'", pair[0].UTF8String);
        HR_ASSERT_EQ_STR(pair[1], project);
    }

    NSArray<NSString *> *idleTitles = @[@"Project Manager", @"DaVinci Resolve", @"DaVinci Resolve Studio"];
    for (NSString *idle in idleTitles) {
        NSString *project = @"non-nil";
        BOOL matched = [HRDaVinciResolveDetector tryParseWindowTitle:idle projectName:&project];
        HR_ASSERT(matched, "Expected idle match for '%s'", idle.UTF8String);
        HR_ASSERT(project == nil, "Expected nil project for idle title '%s'", idle.UTF8String);
    }
}

static void testDaVinciResolveProcessMatching(void) {
    HRProcessMetadata *macResolve = [[HRProcessMetadata alloc] initWithProcessId:100
                                                                  executablePath:@"/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/MacOS/Resolve"
                                                                  executableName:@"Resolve"
                                                                bundleIdentifier:@"com.blackmagic-design.DaVinciResolve"
                                                                      bundlePath:@"/Applications/DaVinci Resolve/DaVinci Resolve.app"
                                                                     productName:@"DaVinci Resolve"];
    HRProcessMetadata *renamedStudio = [[HRProcessMetadata alloc] initWithProcessId:101
                                                                     executablePath:@"/Applications/ResolveStudio22.app/Contents/MacOS/ResolveStudio22"
                                                                     executableName:@"ResolveStudio22"
                                                                   bundleIdentifier:@"com.blackmagic-design.DaVinciResolve"
                                                                         bundlePath:@"/Applications/ResolveStudio22.app"
                                                                        productName:@"DaVinci Resolve Studio"];
    HRProcessMetadata *panelHelper = [[HRProcessMetadata alloc] initWithProcessId:102
                                                                   executablePath:@"/Library/Application Support/Blackmagic Design/DaVinci Resolve/bmdpaneld"
                                                                   executableName:@"bmdpaneld"
                                                                 bundleIdentifier:@"com.blackmagic-design.DaVinciPanelDaemon"
                                                                       bundlePath:@""
                                                                      productName:@"DaVinci Control Panels"];
    HRProcessMetadata *welcomeApp = [[HRProcessMetadata alloc] initWithProcessId:103
                                                                  executablePath:@"/Applications/DaVinci Resolve/DaVinci Resolve Welcome.app/Contents/MacOS/DaVinci Resolve Welcome"
                                                                  executableName:@"DaVinci Resolve Welcome"
                                                                bundleIdentifier:@"com.blackmagic-design.DaVinciResolveWelcome"
                                                                      bundlePath:@""
                                                                     productName:@"DaVinci Resolve"];

    HR_ASSERT([HRDaVinciResolveDetector isResolveProcess:macResolve], "macOS Resolve should match");
    HR_ASSERT([HRDaVinciResolveDetector isResolveProcess:renamedStudio], "Renamed Studio should match");
    HR_ASSERT(![HRDaVinciResolveDetector isResolveProcess:panelHelper], "Panel daemon must not match");
    HR_ASSERT(![HRDaVinciResolveDetector isResolveProcess:welcomeApp], "Welcome helper must not match");
}

#pragma mark - WorldPainter Tests

static void testWorldPainterWindowTitleParsing(void) {
    NSString *map = nil, *dim = nil;

    HR_ASSERT([HRWorldPainterDetector tryParseWindowTitle:@"WorldPainter - Eldoria Continent - Surface" mapName:&map dimensionName:&dim], "Eldoria");
    HR_ASSERT_EQ_STR(@"Eldoria Continent", map);
    HR_ASSERT_EQ_STR(@"Surface", dim);

    HR_ASSERT([HRWorldPainterDetector tryParseWindowTitle:@"WorldPainter - Skyblock - Season 2 - Nether" mapName:&map dimensionName:&dim], "Skyblock");
    HR_ASSERT_EQ_STR(@"Skyblock - Season 2", map);
    HR_ASSERT_EQ_STR(@"Nether", dim);

    HR_ASSERT([HRWorldPainterDetector tryParseWindowTitle:@"WorldPainter -Nordic Fjords.world - Surface [SNAPSHOT]" mapName:&map dimensionName:&dim], "Nordic");
    HR_ASSERT_EQ_STR(@"Nordic Fjords", map);
    HR_ASSERT_EQ_STR(@"Surface", dim);

    HR_ASSERT([HRWorldPainterDetector tryParseWindowTitle:@"WorldPainter - Volcano Island - End [SNAPSHOT] [SAFE MODE]" mapName:&map dimensionName:&dim], "Volcano");
    HR_ASSERT_EQ_STR(@"Volcano Island", map);
    HR_ASSERT_EQ_STR(@"End", dim);

    HR_ASSERT([HRWorldPainterDetector tryParseWindowTitle:@"WorldPainter - LegacyMap" mapName:&map dimensionName:&dim], "Legacy");
    HR_ASSERT_EQ_STR(@"LegacyMap", map);
    HR_ASSERT(dim == nil, "LegacyMap should have nil dimension");

    NSArray<NSString *> *idleTitles = @[@"WorldPainter", @"WorldPainter [SAFE MODE]", @"WorldPainter [SNAPSHOT]"];
    for (NSString *idle in idleTitles) {
        HR_ASSERT([HRWorldPainterDetector tryParseWindowTitle:idle mapName:&map dimensionName:&dim], "Idle WP");
        HR_ASSERT(map == nil, "Idle WP map should be nil");
        HR_ASSERT(dim == nil, "Idle WP dim should be nil");
    }
}

static void testWorldPainterProcessMatching(void) {
    HRProcessMetadata *macWp = [[HRProcessMetadata alloc] initWithProcessId:200
                                                             executablePath:@"/Applications/WorldPainter.app/Contents/MacOS/JavaApplicationStub"
                                                             executableName:@"JavaApplicationStub"
                                                           bundleIdentifier:@"com.install4j.1234-5678"
                                                                 bundlePath:@"/Applications/WorldPainter.app"
                                                                productName:@"WorldPainter"];
    HRProcessMetadata *updater = [[HRProcessMetadata alloc] initWithProcessId:201
                                                               executablePath:@"/Applications/WorldPainter.app/Contents/Resources/.install4j/update_worldpainter"
                                                               executableName:@"update_worldpainter"
                                                             bundleIdentifier:@""
                                                                   bundlePath:@""
                                                                  productName:@"WorldPainter"];
    HRProcessMetadata *cliScript = [[HRProcessMetadata alloc] initWithProcessId:202
                                                                 executablePath:@"/Applications/WorldPainter.app/Contents/MacOS/wpscript"
                                                                 executableName:@"wpscript"
                                                               bundleIdentifier:@""
                                                                     bundlePath:@""
                                                                    productName:@"WorldPainter"];

    HR_ASSERT([HRWorldPainterDetector isWorldPainterProcess:macWp], "macOS WorldPainter.app should match");
    HR_ASSERT(![HRWorldPainterDetector isWorldPainterProcess:updater], "Updater must not match");
    HR_ASSERT(![HRWorldPainterDetector isWorldPainterProcess:cliScript], "wpscript CLI must not match");
}

#pragma mark - Bibisco Tests

static void testBibiscoProcessMatching(void) {
    HRProcessMetadata *macApp = [[HRProcessMetadata alloc] initWithProcessId:300
                                                              executablePath:@"/Applications/bibisco.app/Contents/MacOS/bibisco"
                                                              executableName:@"bibisco"
                                                            bundleIdentifier:@"com.bibisco.bibisco"
                                                                  bundlePath:@"/Applications/bibisco.app"
                                                                 productName:@"bibisco"];
    HRProcessMetadata *versioned = [[HRProcessMetadata alloc] initWithProcessId:301
                                                                 executablePath:@"/Applications/bibisco-6.0.1.app/Contents/MacOS/bibisco-6.0.1"
                                                                 executableName:@"bibisco-6.0.1"
                                                               bundleIdentifier:@"com.electron.bibisco"
                                                                     bundlePath:@""
                                                                    productName:@"CE"];
    HRProcessMetadata *helper = [[HRProcessMetadata alloc] initWithProcessId:302
                                                              executablePath:@"/Applications/bibisco.app/Contents/Frameworks/bibisco Helper (Renderer).app/Contents/MacOS/bibisco Helper (Renderer)"
                                                              executableName:@"bibisco Helper (Renderer)"
                                                            bundleIdentifier:@"com.bibisco.bibisco.helper.renderer"
                                                                  bundlePath:@""
                                                                 productName:@"bibisco Helper"];
    HRProcessMetadata *safari = [[HRProcessMetadata alloc] initWithProcessId:303
                                                              executablePath:@"/Applications/Safari.app/Contents/MacOS/Safari"
                                                              executableName:@"Safari"
                                                            bundleIdentifier:@"com.apple.Safari"
                                                                  bundlePath:@""
                                                                 productName:@"Safari"];

    HR_ASSERT([HRBibiscoDetector isBibiscoProcess:macApp], "macOS bibisco should match");
    HR_ASSERT([HRBibiscoDetector isBibiscoProcess:versioned], "Versioned bibisco should match");
    HR_ASSERT(![HRBibiscoDetector isBibiscoProcess:helper], "Electron Helper must be excluded");
    HR_ASSERT(![HRBibiscoDetector isBibiscoProcess:safari], "Safari must not match");
}

static void testBibiscoRouteAndLogAndLokiExtraction(void) {
    NSString *url = @"file:///Applications/bibisco.app/Contents/Resources/app/src/index.html#!/chapters/3/scenes/7/edit?foo=bar";
    NSString *route = [HRBibiscoAccessibilityReader extractAngularHashRouteFromUrl:url];
    HR_ASSERT_EQ_STR(@"/chapters/3/scenes/7/edit", route);

    NSString *logSample =
        @"2026-12-02 10:00:00:000 INFO *** Electron version: 31.7.7\n"
        @"2026-12-02 10:01:00:000 INFO Loaded project: old-uuid-111 - title: Old Crash Book - Firebase project id: undefined\n"
        @"2026-12-03 15:48:30:667 INFO *** Electron version: 31.7.7\n"
        @"2026-12-03 15:50:10:000 INFO Database /Users/writer/Documents/Bibisco/proj-abc-222/proj-abc-222.json loaded!\n"
        @"2026-12-03 15:50:10:050 INFO Loaded project: proj-abc-222 - title: The Glass Horizon - Firebase project id: undefined\n";

    NSString *id1 = nil, *dbPath1 = nil, *title1 = nil;
    [HRBibiscoProjectReader parseLogForActiveProject:logSample projectId:&id1 dbPath:&dbPath1 title:&title1];
    HR_ASSERT_EQ_STR(@"proj-abc-222", id1);
    HR_ASSERT_EQ_STR(@"/Users/writer/Documents/Bibisco/proj-abc-222/proj-abc-222.json", dbPath1);
    HR_ASSERT_EQ_STR(@"The Glass Horizon", title1);

    NSString *closedLog = [logSample stringByAppendingString:@"\n2026-12-03 16:00:00:000 INFO ProjectService: close project - Auto backup on exit: true"];
    NSString *id2 = @"non-nil";
    [HRBibiscoProjectReader parseLogForActiveProject:closedLog projectId:&id2 dbPath:nil title:nil];
    HR_ASSERT(id2 == nil, "Closed project should produce nil id");

    NSString *sampleLokiJson =
        @"{"
        @"  \"collections\": ["
        @"    {\"name\": \"project\", \"data\": [{\"id\": \"proj-abc-222\", \"name\": \"The Glass Horizon\", \"$loki\": 1}]},"
        @"    {\"name\": \"chapters\", \"data\": [{\"title\": \"Act I: Arrival\", \"position\": 1, \"$loki\": 2}]},"
        @"    {\"name\": \"scenes\", \"data\": [{\"title\": \"Midnight Harbor\", \"chapterid\": 2, \"position\": 1, \"$loki\": 5}]},"
        @"    {\"name\": \"maincharacters\", \"data\": [{\"name\": \"Elena Vance\", \"$loki\": 3}]}"
        @"  ]"
        @"}";

    HRBibiscoProjectData *project = [HRBibiscoProjectReader parseProjectJson:sampleLokiJson fallbackId:@"proj-abc-222"];
    HR_ASSERT(project != nil, "Parsed project should not be nil");
    HR_ASSERT_EQ_STR(@"The Glass Horizon", project.projectName);

    NSString *cache = nil;
    HRBibiscoDomSnapshot *sceneDom = [[HRBibiscoDomSnapshot alloc] initWithRoutePath:@"/chapters/2/scenes/5/edit" pageHeading:@"#1 Midnight Harbor"];
    HRActiveAppActivity *sceneAct = [HRBibiscoDetector resolveActivityWithPid:4200 dom:sceneDom project:project cachedPageName:&cache];
    HR_ASSERT(sceneAct.isEditingItem, "Scene should be editing");
    HR_ASSERT_EQ_STR(@"Act I: Arrival \u2014 Midnight Harbor", sceneAct.primaryItem);
    HR_ASSERT_EQ_STR(@"The Glass Horizon", sceneAct.secondaryContext);

    HRBibiscoDomSnapshot *charDom = [[HRBibiscoDomSnapshot alloc] initWithRoutePath:@"/maincharacters/3/interview" pageHeading:@"Elena Vance"];
    HRActiveAppActivity *charAct = [HRBibiscoDetector resolveActivityWithPid:4200 dom:charDom project:project cachedPageName:&cache];
    HR_ASSERT_EQ_STR(@"Elena Vance", charAct.primaryItem);
    HR_ASSERT_EQ_STR(@"The Glass Horizon", charAct.secondaryContext);

    HRBibiscoDomSnapshot *menuDom = [[HRBibiscoDomSnapshot alloc] initWithRoutePath:@"/openproject" pageHeading:nil];
    HRActiveAppActivity *menuAct = [HRBibiscoDetector resolveActivityWithPid:4200 dom:menuDom project:project cachedPageName:&cache];
    HR_ASSERT(!menuAct.isEditingItem, "Menu route should not be editing");
}

#pragma mark - Config, LaunchAgent, Formatting, and Discord IPC Tests

static void testSettingsServicePersistenceAndNormalization(void) {
    NSString *tempDir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hyperrpc_test_%@", [NSUUID UUID].UUIDString]];
    NSString *configPath = [tempDir stringByAppendingPathComponent:@"config.json"];

    @try {
        HRSettingsService *service = [[HRSettingsService alloc] initWithConfigFilePath:configPath];
        HR_ASSERT([[NSFileManager defaultManager] fileExistsAtPath:configPath], "config.json should be auto-created");
        HR_ASSERT(!service.currentSettings.hasClientId, "Initial clientId should be empty");

        HRAppSettings *updated = service.currentSettings;
        updated.discordClientId = @"  1234567890123456789  ";
        updated.pollingIntervalMs = 5000;
        [service save:updated];

        HRSettingsService *reloaded = [[HRSettingsService alloc] initWithConfigFilePath:configPath];
        HR_ASSERT(reloaded.currentSettings.hasClientId, "Reloaded should have clientId");
        HR_ASSERT_EQ_STR(@"1234567890123456789", reloaded.currentSettings.discordClientId);
        HR_ASSERT(reloaded.currentSettings.pollingIntervalMs == 5000, "Polling interval should persist");
    } @finally {
        [[NSFileManager defaultManager] removeItemAtPath:tempDir error:nil];
    }
}

static void testLaunchAgentPlistLifecycle(void) {
    NSString *tempDir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hyperrpc_la_%@", [NSUUID UUID].UUIDString]];
    NSString *plistPath = [tempDir stringByAppendingPathComponent:@"com.lawendaffr.hyperrpc.plist"];

    @try {
        HR_ASSERT(![HRLaunchAgentManager isStartupEnabledAtPath:plistPath], "Should start disabled");
        HR_ASSERT([HRLaunchAgentManager setStartupEnabled:YES atPath:plistPath executablePath:@"/Applications/HyperRPC.app/Contents/MacOS/HyperRPC"], "Enable should succeed");
        HR_ASSERT([HRLaunchAgentManager isStartupEnabledAtPath:plistPath], "Should be enabled after write");
        HR_ASSERT([HRLaunchAgentManager setStartupEnabled:NO atPath:plistPath executablePath:nil], "Disable should succeed");
        HR_ASSERT(![HRLaunchAgentManager isStartupEnabledAtPath:plistPath], "Should be disabled after delete");
    } @finally {
        [[NSFileManager defaultManager] removeItemAtPath:tempDir error:nil];
    }
}

static void testFormatActivityText(void) {
    HRAppSettings *settings = [[HRAppSettings alloc] init];
    NSString *details = @"";
    NSString *state = nil;

    HRActiveAppActivity *resAct = [[HRActiveAppActivity alloc] initWithApp:HRAppKindDaVinciResolve processId:10 isEditingItem:YES primaryItem:@"Reel 2026" secondaryContext:nil];
    [HRPresenceOrchestrator formatActivityText:resAct settings:settings details:&details state:&state];
    HR_ASSERT_EQ_STR(@"editing Reel 2026", details);
    HR_ASSERT_EQ_STR(@"in DaVinci Resolve", state);

    HRActiveAppActivity *bibAct = [[HRActiveAppActivity alloc] initWithApp:HRAppKindBibisco processId:20 isEditingItem:YES primaryItem:@"Chapter 4" secondaryContext:@"Starfall"];
    [HRPresenceOrchestrator formatActivityText:bibAct settings:settings details:&details state:&state];
    HR_ASSERT_EQ_STR(@"editing Chapter 4", details);
    HR_ASSERT_EQ_STR(@"Project: Starfall \u2022 bibisco", state);

    HRActiveAppActivity *wpAct = [[HRActiveAppActivity alloc] initWithApp:HRAppKindWorldPainter processId:30 isEditingItem:YES primaryItem:@"Avalon Archipelago" secondaryContext:@"Surface"];
    [HRPresenceOrchestrator formatActivityText:wpAct settings:settings details:&details state:&state];
    HR_ASSERT_EQ_STR(@"editing Avalon Archipelago", details);
    HR_ASSERT_EQ_STR(@"in WorldPainter", state);

    settings.worldPainterShowDimension = YES;
    [HRPresenceOrchestrator formatActivityText:wpAct settings:settings details:&details state:&state];
    HR_ASSERT_EQ_STR(@"WorldPainter \u2022 Surface", state);
}

static void testDiscordIpcFramingAndSanitization(void) {
    NSData *json = [@"{\"v\":1,\"client_id\":\"12345\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *encoded = [HRDiscordIpcClient encodeFrameWithOpcode:HRDiscordOpcodeHandshake payload:json];

    HR_ASSERT(encoded.length == 8 + json.length, "Frame length should be 8 + payload");
    HRDiscordOpcode op = HRDiscordOpcodeClose;
    int32_t len = 0;
    BOOL ok = [HRDiscordIpcClient tryDecodeHeader:[encoded subdataWithRange:NSMakeRange(0, 8)] opcode:&op payloadLength:&len];
    HR_ASSERT(ok, "Header decode should succeed");
    HR_ASSERT(op == HRDiscordOpcodeHandshake, "Opcode should be Handshake");
    HR_ASSERT(len == (int32_t)json.length, "Length should match");

    HR_ASSERT_EQ_STR(@"A ", [HRDiscordActivityPayload sanitizeDiscordText:@"A"]);
    HR_ASSERT([HRDiscordActivityPayload sanitizeDiscordText:@"   "] == nil, "Whitespace should sanitize to nil");

    NSString *longStr = [@"" stringByPaddingToLength:160 withString:@"x" startingAtIndex:0];
    NSString *sanitized = [HRDiscordActivityPayload sanitizeDiscordText:longStr];
    HR_ASSERT(sanitized.length == 128 && [sanitized hasSuffix:@"..."], "Long text should truncate to 128 chars with ellipsis");
}

static void testDiscordIpcUnixSocketLoopback(void) {
    NSString *tempDir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hr_ipc_%@", [[NSUUID UUID].UUIDString substringToIndex:8]]];
    [[NSFileManager defaultManager] createDirectoryAtPath:tempDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *sockPath = [tempDir stringByAppendingPathComponent:@"discord-ipc-0"];

    int serverFd = socket(AF_UNIX, SOCK_STREAM, 0);
    HR_ASSERT(serverFd >= 0, "Failed to create AF_UNIX server socket");

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, sockPath.fileSystemRepresentation, sizeof(addr.sun_path) - 1);

    int bindRc = bind(serverFd, (struct sockaddr *)&addr, sizeof(addr));
    HR_ASSERT(bindRc == 0, "Failed to bind AF_UNIX socket");
    HR_ASSERT(listen(serverFd, 2) == 0, "Failed to listen on AF_UNIX socket");

    const char *oldXdg = getenv("XDG_RUNTIME_DIR");
    NSString *savedXdg = oldXdg ? [NSString stringWithUTF8String:oldXdg] : nil;
    setenv("XDG_RUNTIME_DIR", tempDir.fileSystemRepresentation, 1);

    __block BOOL receivedHandshake = NO;
    __block BOOL receivedSetActivity = NO;
    __block BOOL receivedClearActivity = NO;
    dispatch_semaphore_t serverDone = dispatch_semaphore_create(0);

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        int clientFd = accept(serverFd, NULL, NULL);
        if (clientFd >= 0) {
            for (int frameIdx = 0; frameIdx < 3; frameIdx++) {
                uint8_t hdr[8];
                ssize_t n = recv(clientFd, hdr, 8, MSG_WAITALL);
                if (n != 8) break;

                HRDiscordOpcode op = HRDiscordOpcodeClose;
                int32_t len = 0;
                if (![HRDiscordIpcClient tryDecodeHeader:[NSData dataWithBytes:hdr length:8] opcode:&op payloadLength:&len]) break;

                NSMutableData *body = [NSMutableData dataWithLength:(NSUInteger)len];
                if (len > 0 && recv(clientFd, body.mutableBytes, (size_t)len, MSG_WAITALL) != len) break;

                NSString *jsonStr = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
                if (op == HRDiscordOpcodeHandshake && [jsonStr containsString:@"999888777"]) {
                    receivedHandshake = YES;
                    NSData *readyResp = [HRDiscordIpcClient encodeFrameWithOpcode:HRDiscordOpcodeFrame
                                                                          payload:[@"{\"cmd\":\"DISPATCH\",\"evt\":\"READY\"}" dataUsingEncoding:NSUTF8StringEncoding]];
                    send(clientFd, readyResp.bytes, readyResp.length, 0);
                } else if (op == HRDiscordOpcodeFrame && [jsonStr containsString:@"editing Test Reel"]) {
                    receivedSetActivity = YES;
                    NSData *okResp = [HRDiscordIpcClient encodeFrameWithOpcode:HRDiscordOpcodeFrame
                                                                       payload:[@"{\"cmd\":\"SET_ACTIVITY\",\"evt\":null}" dataUsingEncoding:NSUTF8StringEncoding]];
                    send(clientFd, okResp.bytes, okResp.length, 0);
                } else if (op == HRDiscordOpcodeFrame && [jsonStr containsString:@"\"activity\":null"]) {
                    receivedClearActivity = YES;
                    NSData *okResp = [HRDiscordIpcClient encodeFrameWithOpcode:HRDiscordOpcodeFrame
                                                                       payload:[@"{\"cmd\":\"SET_ACTIVITY\",\"evt\":null}" dataUsingEncoding:NSUTF8StringEncoding]];
                    send(clientFd, okResp.bytes, okResp.length, 0);
                }
            }
            close(clientFd);
        }
        dispatch_semaphore_signal(serverDone);
    });

    HRDiscordIpcClient *client = [[HRDiscordIpcClient alloc] init];
    HRDiscordActivityPayload *payload = [[HRDiscordActivityPayload alloc] init];
    payload.details = @"editing Test Reel";
    payload.state = @"in DaVinci Resolve";
    payload.hasStartTimestamp = YES;
    payload.startTimestamp = 1700000000;

    BOOL sent = [client setActivityWithClientId:@"999888777" targetPid:1234 activity:payload];
    BOOL connectedAfterSet = client.isConnected;
    [client clearActivity];

    dispatch_semaphore_wait(serverDone, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)));
    close(serverFd);

    if (savedXdg) setenv("XDG_RUNTIME_DIR", savedXdg.UTF8String, 1);
    else unsetenv("XDG_RUNTIME_DIR");
    [[NSFileManager defaultManager] removeItemAtPath:tempDir error:nil];

    HR_ASSERT(sent, "setActivityWithClientId should succeed over loopback AF_UNIX socket");
    HR_ASSERT(connectedAfterSet, "Client should remain connected after setActivity");
    HR_ASSERT(receivedHandshake, "Server should receive Handshake frame with client_id");
    HR_ASSERT(receivedSetActivity, "Server should receive SET_ACTIVITY frame with details");
    HR_ASSERT(receivedClearActivity, "Server should receive SET_ACTIVITY clear frame");
}

static void testProcessSnapshotServiceLiveCapture(void) {
    HRProcessSnapshotService *svc = [[HRProcessSnapshotService alloc] init];
    HRSystemWindowSnapshot *snap = [svc capture];
    HR_ASSERT(snap != nil, "Snapshot should not be nil");
    HR_ASSERT(snap.processes != nil, "Snapshot processes should not be nil");
}

int main(int argc, const char *argv[]) {
    (void)argc;
    (void)argv;
    signal(SIGPIPE, SIG_IGN);

    @autoreleasepool {
        printf("Running HyperRPC macOS Unit Tests...\n");
        RUN_TEST(testDaVinciResolveWindowTitleParsing);
        RUN_TEST(testDaVinciResolveProcessMatching);
        RUN_TEST(testWorldPainterWindowTitleParsing);
        RUN_TEST(testWorldPainterProcessMatching);
        RUN_TEST(testBibiscoProcessMatching);
        RUN_TEST(testBibiscoRouteAndLogAndLokiExtraction);
        RUN_TEST(testSettingsServicePersistenceAndNormalization);
        RUN_TEST(testLaunchAgentPlistLifecycle);
        RUN_TEST(testFormatActivityText);
        RUN_TEST(testDiscordIpcFramingAndSanitization);
        RUN_TEST(testDiscordIpcUnixSocketLoopback);
        RUN_TEST(testProcessSnapshotServiceLiveCapture);

        printf("\nSummary: %d tests run, %d failed.\n", gTestsRun, gTestsFailed);
        return gTestsFailed == 0 ? 0 : 1;
    }
}

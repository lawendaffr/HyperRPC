#import "SettingsWindowController.h"
#import "../Configuration/LaunchAgentManager.h"
#import "../Detection/ProcessSnapshotService.h"

static const NSInteger HRStateOn = 1;
static const NSInteger HRStateOff = 0;

@interface HRFlippedView : NSView
@end

@implementation HRFlippedView
- (BOOL)isFlipped {
    return YES;
}
@end

@interface HRSettingsWindowController ()
@property (nonatomic, strong) HRSettingsService *settingsService;
@property (nonatomic, strong) HRPresenceOrchestrator *orchestrator;

@property (nonatomic, strong) NSTextField *liveStatusBanner;

// Tab 1: General & Apps
@property (nonatomic, strong) NSButton *chkResolve;
@property (nonatomic, strong) NSButton *chkBibisco;
@property (nonatomic, strong) NSButton *chkWorldPainter;
@property (nonatomic, strong) NSTableView *priorityTable;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *priorityItems;
@property (nonatomic, strong) NSButton *chkPreferForeground;
@property (nonatomic, strong) NSTextField *txtPollSeconds;
@property (nonatomic, strong) NSStepper *stpPollSeconds;
@property (nonatomic, strong) NSButton *chkShowIdle;
@property (nonatomic, strong) NSButton *chkResetTimer;
@property (nonatomic, strong) NSButton *chkWpDimension;
@property (nonatomic, strong) NSButton *chkRunOnStartup;
@property (nonatomic, strong) NSTextField *lblAccessibilityStatus;
@property (nonatomic, strong) NSButton *btnOpenAccessibility;

// Tab 2: Status Format
@property (nonatomic, strong) NSTextField *txtResolveDetails;
@property (nonatomic, strong) NSTextField *txtResolveState;
@property (nonatomic, strong) NSTextField *txtBibiscoDetails;
@property (nonatomic, strong) NSTextField *txtBibiscoState;
@property (nonatomic, strong) NSTextField *txtWpDetails;
@property (nonatomic, strong) NSTextField *txtWpState;

// Tab 3: Discord Config
@property (nonatomic, strong) NSTextField *txtClientId;
@property (nonatomic, strong) NSTextField *txtImageResolve;
@property (nonatomic, strong) NSTextField *txtImageBibisco;
@property (nonatomic, strong) NSTextField *txtImageWp;
@end

@implementation HRSettingsWindowController

- (instancetype)initWithSettingsService:(HRSettingsService *)settingsService
                           orchestrator:(HRPresenceOrchestrator *)orchestrator {
    NSRect frame = NSMakeRect(0, 0, 580, 560);
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable;
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:style
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = @"HyperRPC \u2014 Settings";
    window.releasedWhenClosed = NO;

    self = [super initWithWindow:window];
    if (self) {
        _settingsService = settingsService;
        _orchestrator = orchestrator;
        _priorityItems = [NSMutableArray array];

        window.delegate = self;
        [self buildUI];
        [self loadCurrentValues];
        [self updateBannerWithStatus:_orchestrator.currentStatus];
        [self refreshAccessibilityStatus];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onOrchestratorStatusChanged:)
                                                     name:HROrchestratorStatusDidChangeNotification
                                                   object:_orchestrator];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onApplicationDidBecomeActive:)
                                                     name:NSApplicationDidBecomeActiveNotification
                                                   object:nil];

        [window center];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)showAndFocus {
    [self refreshAccessibilityStatus];
    [self updateBannerWithStatus:self.orchestrator.currentStatus];
    [NSApp activateIgnoringOtherApps:YES];
    [self.window makeKeyAndOrderFront:nil];
    [self.window orderFrontRegardless];
}

#pragma mark - UI Construction

- (void)buildUI {
    NSRect bounds = self.window.contentView.bounds;
    HRFlippedView *root = [[HRFlippedView alloc] initWithFrame:bounds];
    self.window.contentView = root;

    // Top live status banner
    NSBox *bannerBox = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, bounds.size.width, 38)];
    bannerBox.boxType = NSBoxCustom;
    bannerBox.borderType = NSNoBorder;
    bannerBox.fillColor = [NSColor controlBackgroundColor];
    bannerBox.contentViewMargins = NSZeroSize;
    [root addSubview:bannerBox];

    self.liveStatusBanner = [NSTextField labelWithString:@""];
    self.liveStatusBanner.frame = NSMakeRect(16, 9, bounds.size.width - 32, 20);
    self.liveStatusBanner.font = [NSFont boldSystemFontOfSize:12.5];
    self.liveStatusBanner.textColor = [NSColor labelColor];
    self.liveStatusBanner.lineBreakMode = NSLineBreakByTruncatingTail;
    [bannerBox addSubview:self.liveStatusBanner];

    NSBox *bannerDivider = [[NSBox alloc] initWithFrame:NSMakeRect(0, 38, bounds.size.width, 1)];
    bannerDivider.boxType = NSBoxSeparator;
    [root addSubview:bannerDivider];

    // Tab view
    NSTabView *tabView = [[NSTabView alloc] initWithFrame:NSMakeRect(14, 48, bounds.size.width - 28, 456)];
    [root addSubview:tabView];

    [tabView addTabViewItem:[self buildGeneralTabItem]];
    [tabView addTabViewItem:[self buildTemplatesTabItem]];
    [tabView addTabViewItem:[self buildDiscordTabItem]];

    // Bottom dialog buttons
    NSButton *btnSave = [NSButton buttonWithTitle:@"Save & Apply" target:self action:@selector(onSaveClicked:)];
    btnSave.frame = NSMakeRect(bounds.size.width - 132, 514, 118, 32);
    btnSave.keyEquivalent = @"\r";
    [root addSubview:btnSave];

    NSButton *btnCancel = [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(onCancelClicked:)];
    btnCancel.frame = NSMakeRect(bounds.size.width - 226, 514, 86, 32);
    btnCancel.keyEquivalent = @"\033";
    [root addSubview:btnCancel];
}

- (NSTabViewItem *)buildGeneralTabItem {
    NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:@"general"];
    item.label = @"General & Apps";

    HRFlippedView *view = [[HRFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 530, 412)];
    item.view = view;

    // Group 1: Monitored Applications & Priority
    NSBox *grpApps = [[NSBox alloc] initWithFrame:NSMakeRect(12, 8, 506, 170)];
    grpApps.title = @"Monitored Applications & Priority";
    HRFlippedView *appsContent = [[HRFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 500, 148)];
    grpApps.contentView = appsContent;
    [view addSubview:grpApps];

    self.chkResolve = [NSButton checkboxWithTitle:@"DaVinci Resolve" target:nil action:nil];
    self.chkResolve.frame = NSMakeRect(14, 12, 200, 22);
    [appsContent addSubview:self.chkResolve];

    self.chkBibisco = [NSButton checkboxWithTitle:@"Bibisco" target:nil action:nil];
    self.chkBibisco.frame = NSMakeRect(14, 40, 200, 22);
    [appsContent addSubview:self.chkBibisco];

    self.chkWorldPainter = [NSButton checkboxWithTitle:@"WorldPainter" target:nil action:nil];
    self.chkWorldPainter.frame = NSMakeRect(14, 68, 200, 22);
    [appsContent addSubview:self.chkWorldPainter];

    self.chkPreferForeground = [NSButton checkboxWithTitle:@"Prefer currently focused window when multiple apps are open" target:nil action:nil];
    self.chkPreferForeground.frame = NSMakeRect(14, 108, 472, 22);
    [appsContent addSubview:self.chkPreferForeground];

    NSTextField *lblPrio = [NSTextField labelWithString:@"Fallback Priority:"];
    lblPrio.frame = NSMakeRect(240, 10, 160, 18);
    [appsContent addSubview:lblPrio];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(240, 30, 170, 68)];
    scroll.hasVerticalScroller = NO;
    scroll.borderType = NSBezelBorder;

    self.priorityTable = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 168, 66)];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"App"];
    col.width = 160;
    [self.priorityTable addTableColumn:col];
    self.priorityTable.headerView = nil;
    self.priorityTable.rowHeight = 20;
    self.priorityTable.allowsMultipleSelection = NO;
    self.priorityTable.allowsEmptySelection = NO;
    self.priorityTable.dataSource = self;
    self.priorityTable.delegate = self;
    scroll.documentView = self.priorityTable;
    [appsContent addSubview:scroll];

    NSButton *btnUp = [NSButton buttonWithTitle:@"\u25B2" target:self action:@selector(onMovePriorityUp:)];
    btnUp.frame = NSMakeRect(418, 29, 64, 30);
    [appsContent addSubview:btnUp];

    NSButton *btnDown = [NSButton buttonWithTitle:@"\u25BC" target:self action:@selector(onMovePriorityDown:)];
    btnDown.frame = NSMakeRect(418, 65, 64, 30);
    [appsContent addSubview:btnDown];

    // Group 2: Background Behavior
    NSBox *grpBehavior = [[NSBox alloc] initWithFrame:NSMakeRect(12, 186, 506, 214)];
    grpBehavior.title = @"Background Behavior";
    HRFlippedView *behContent = [[HRFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 500, 192)];
    grpBehavior.contentView = behContent;
    [view addSubview:grpBehavior];

    NSTextField *lblPoll = [NSTextField labelWithString:@"Refresh interval (seconds):"];
    lblPoll.frame = NSMakeRect(14, 14, 185, 20);
    [behContent addSubview:lblPoll];

    self.txtPollSeconds = [[NSTextField alloc] initWithFrame:NSMakeRect(204, 12, 54, 22)];
    self.txtPollSeconds.alignment = NSTextAlignmentRight;
    NSNumberFormatter *fmt = [[NSNumberFormatter alloc] init];
    fmt.numberStyle = NSNumberFormatterNoStyle;
    fmt.minimum = @(1);
    fmt.maximum = @(30);
    self.txtPollSeconds.formatter = fmt;
    self.txtPollSeconds.target = self;
    self.txtPollSeconds.action = @selector(onPollTextChanged:);
    [behContent addSubview:self.txtPollSeconds];

    self.stpPollSeconds = [[NSStepper alloc] initWithFrame:NSMakeRect(262, 11, 19, 24)];
    self.stpPollSeconds.minValue = 1;
    self.stpPollSeconds.maxValue = 30;
    self.stpPollSeconds.increment = 1;
    self.stpPollSeconds.valueWraps = NO;
    self.stpPollSeconds.target = self;
    self.stpPollSeconds.action = @selector(onPollStepperChanged:);
    [behContent addSubview:self.stpPollSeconds];

    self.chkShowIdle = [NSButton checkboxWithTitle:@"Show idle status when an app is open without an active project/map" target:nil action:nil];
    self.chkShowIdle.frame = NSMakeRect(14, 44, 474, 22);
    [behContent addSubview:self.chkShowIdle];

    self.chkResetTimer = [NSButton checkboxWithTitle:@"Reset elapsed timer when switching between projects or maps" target:nil action:nil];
    self.chkResetTimer.frame = NSMakeRect(14, 70, 474, 22);
    [behContent addSubview:self.chkResetTimer];

    self.chkWpDimension = [NSButton checkboxWithTitle:@"Display active dimension in WorldPainter (Surface / Nether / End)" target:nil action:nil];
    self.chkWpDimension.frame = NSMakeRect(14, 96, 474, 22);
    [behContent addSubview:self.chkWpDimension];

    self.chkRunOnStartup = [NSButton checkboxWithTitle:@"Launch HyperRPC automatically in the background at macOS login" target:nil action:nil];
    self.chkRunOnStartup.frame = NSMakeRect(14, 122, 474, 22);
    [behContent addSubview:self.chkRunOnStartup];

    // macOS Accessibility status helper row
    self.lblAccessibilityStatus = [NSTextField labelWithString:@""];
    self.lblAccessibilityStatus.frame = NSMakeRect(14, 156, 305, 20);
    self.lblAccessibilityStatus.font = [NSFont systemFontOfSize:11.5];
    self.lblAccessibilityStatus.textColor = [NSColor secondaryLabelColor];
    [behContent addSubview:self.lblAccessibilityStatus];

    self.btnOpenAccessibility = [NSButton buttonWithTitle:@"Accessibility Settings..." target:self action:@selector(onOpenAccessibilityClicked:)];
    self.btnOpenAccessibility.frame = NSMakeRect(322, 151, 166, 26);
    self.btnOpenAccessibility.controlSize = NSControlSizeSmall;
    self.btnOpenAccessibility.font = [NSFont systemFontOfSize:11.5];
    [behContent addSubview:self.btnOpenAccessibility];

    return item;
}

- (NSTabViewItem *)buildTemplatesTabItem {
    NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:@"templates"];
    item.label = @"Status Format";

    HRFlippedView *view = [[HRFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 530, 412)];
    item.view = view;

    NSBox *grpTemplates = [[NSBox alloc] initWithFrame:NSMakeRect(12, 8, 506, 386)];
    grpTemplates.title = @"Discord Rich Presence Text Templates";
    HRFlippedView *content = [[HRFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 500, 364)];
    grpTemplates.contentView = content;
    [view addSubview:grpTemplates];

    self.txtResolveDetails = [self addCompactRowTo:content label:@"Resolve Line 1 ({project}):" y:18 placeholder:nil];
    self.txtResolveState   = [self addCompactRowTo:content label:@"Resolve Line 2 ({app}):" y:54 placeholder:nil];
    self.txtBibiscoDetails = [self addCompactRowTo:content label:@"Bibisco Line 1 ({page}):" y:104 placeholder:nil];
    self.txtBibiscoState   = [self addCompactRowTo:content label:@"Bibisco Line 2 ({project}):" y:140 placeholder:nil];
    self.txtWpDetails      = [self addCompactRowTo:content label:@"WorldPainter Line 1 ({map}):" y:190 placeholder:nil];
    self.txtWpState        = [self addCompactRowTo:content label:@"WorldPainter Line 2 ({app}):" y:226 placeholder:nil];

    NSButton *btnReset = [NSButton buttonWithTitle:@"Restore Default Templates" target:self action:@selector(onRestoreTemplatesClicked:)];
    btnReset.frame = NSMakeRect(14, 286, 200, 30);
    [content addSubview:btnReset];

    return item;
}

- (NSTabViewItem *)buildDiscordTabItem {
    NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:@"discord"];
    item.label = @"Discord Config";

    HRFlippedView *view = [[HRFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 530, 412)];
    item.view = view;

    NSTextField *lblNote = [NSTextField wrappingLabelWithString:
        @"All settings are stored automatically in ~/Library/Application Support/HyperRPC/config.json.\n"
        @"Paste your single Discord Application ID from discord.com/developers/applications:"];
    lblNote.frame = NSMakeRect(14, 14, 502, 42);
    lblNote.textColor = [NSColor secondaryLabelColor];
    lblNote.font = [NSFont systemFontOfSize:12.0];
    [view addSubview:lblNote];

    self.txtClientId = [self addCompactRowTo:view label:@"Discord Application ID:" y:70 placeholder:@"e.g. 1234567890123456789"];

    NSTextField *lblLogos = [NSTextField labelWithString:@"Optional Custom Logo Overrides (leave blank for built-in official logos):"];
    lblLogos.frame = NSMakeRect(14, 128, 502, 20);
    lblLogos.textColor = [NSColor secondaryLabelColor];
    lblLogos.font = [NSFont systemFontOfSize:12.0];
    [view addSubview:lblLogos];

    self.txtImageResolve = [self addCompactRowTo:view label:@"DaVinci Resolve Logo:" y:156 placeholder:@"Blank = official DaVinci Resolve logo"];
    self.txtImageBibisco = [self addCompactRowTo:view label:@"Bibisco Logo:" y:194 placeholder:@"Blank = official Bibisco logo"];
    self.txtImageWp      = [self addCompactRowTo:view label:@"WorldPainter Logo:" y:232 placeholder:@"Blank = official WorldPainter logo"];

    NSButton *btnPortal = [NSButton buttonWithTitle:@"Open Discord Developer Portal" target:self action:@selector(onOpenPortalClicked:)];
    btnPortal.frame = NSMakeRect(14, 300, 224, 30);
    [view addSubview:btnPortal];

    NSButton *btnConfig = [NSButton buttonWithTitle:@"Open config.json" target:self action:@selector(onOpenConfigClicked:)];
    btnConfig.frame = NSMakeRect(246, 300, 140, 30);
    [view addSubview:btnConfig];

    NSButton *btnFolder = [NSButton buttonWithTitle:@"Config Folder" target:self action:@selector(onOpenFolderClicked:)];
    btnFolder.frame = NSMakeRect(394, 300, 118, 30);
    [view addSubview:btnFolder];

    return item;
}

- (NSTextField *)addCompactRowTo:(NSView *)parent label:(NSString *)labelText y:(CGFloat)y placeholder:(nullable NSString *)placeholder {
    NSTextField *lbl = [NSTextField labelWithString:labelText];
    lbl.frame = NSMakeRect(14, y + 3, 194, 20);
    [parent addSubview:lbl];

    NSTextField *txt = [[NSTextField alloc] initWithFrame:NSMakeRect(212, y, 276, 24)];
    if (placeholder.length > 0) {
        txt.placeholderString = placeholder;
    }
    txt.usesSingleLineMode = YES;
    [parent addSubview:txt];
    return txt;
}

#pragma mark - Data Binding

- (void)loadCurrentValues {
    HRAppSettings *s = self.settingsService.currentSettings;

    self.chkResolve.state = s.enableDaVinciResolve ? HRStateOn : HRStateOff;
    self.chkBibisco.state = s.enableBibisco ? HRStateOn : HRStateOff;
    self.chkWorldPainter.state = s.enableWorldPainter ? HRStateOn : HRStateOff;
    self.chkPreferForeground.state = s.preferForegroundApp ? HRStateOn : HRStateOff;
    self.chkShowIdle.state = s.showIdleWhenNoProject ? HRStateOn : HRStateOff;
    self.chkResetTimer.state = s.resetTimerOnProjectSwitch ? HRStateOn : HRStateOff;
    self.chkWpDimension.state = s.worldPainterShowDimension ? HRStateOn : HRStateOff;
    self.chkRunOnStartup.state = [HRLaunchAgentManager isStartupEnabled] ? HRStateOn : HRStateOff;

    NSInteger secs = s.pollingIntervalMs / 1000;
    if (secs < 1) secs = 1;
    if (secs > 30) secs = 30;
    self.txtPollSeconds.integerValue = secs;
    self.stpPollSeconds.integerValue = secs;

    [self.priorityItems removeAllObjects];
    [self.priorityItems addObjectsFromArray:s.priorityOrder];
    [self.priorityTable reloadData];
    if (self.priorityItems.count > 0) {
        [self.priorityTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    }

    self.txtResolveDetails.stringValue = s.resolveDetailsTemplate ?: @"";
    self.txtResolveState.stringValue = s.resolveStateTemplate ?: @"";
    self.txtBibiscoDetails.stringValue = s.bibiscoDetailsTemplate ?: @"";
    self.txtBibiscoState.stringValue = s.bibiscoStateTemplate ?: @"";
    self.txtWpDetails.stringValue = s.worldPainterDetailsTemplate ?: @"";
    self.txtWpState.stringValue = s.worldPainterStateTemplate ?: @"";

    self.txtClientId.stringValue = s.discordClientId ?: @"";
    self.txtImageResolve.stringValue = s.resolveImage ?: @"";
    self.txtImageBibisco.stringValue = s.bibiscoImage ?: @"";
    self.txtImageWp.stringValue = s.worldPainterImage ?: @"";
}

- (void)refreshAccessibilityStatus {
    BOOL trusted = [HRProcessSnapshotService isAccessibilityTrusted];
    if (trusted) {
        self.lblAccessibilityStatus.stringValue = @"\u2713 macOS Accessibility permission granted";
        self.btnOpenAccessibility.hidden = YES;
    } else {
        self.lblAccessibilityStatus.stringValue = @"\u26A0 Accessibility needed for window titles & Bibisco";
        self.btnOpenAccessibility.hidden = NO;
    }
}

- (void)updateBannerWithStatus:(HROrchestratorStatus *)status {
    NSString *prefix = @"\u25CB ";
    switch (status.state) {
        case HRRpcConnectionStateActive:
            prefix = @"\u25CF Live on Discord \u2014 ";
            break;
        case HRRpcConnectionStatePaused:
            prefix = @"\u23F8 ";
            break;
        case HRRpcConnectionStateMissingClientId:
            prefix = @"\u26A0 ";
            break;
        case HRRpcConnectionStateDiscordUnavailable:
            prefix = @"\u25CC ";
            break;
        case HRRpcConnectionStateIdle:
            prefix = @"\u25CB ";
            break;
    }
    self.liveStatusBanner.stringValue = [prefix stringByAppendingString:status.headline ?: @""];
}

#pragma mark - Notifications

- (void)onOrchestratorStatusChanged:(NSNotification *)note {
    HROrchestratorStatus *status = note.userInfo[@"status"] ?: self.orchestrator.currentStatus;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateBannerWithStatus:status];
    });
}

- (void)onApplicationDidBecomeActive:(NSNotification *)note {
    (void)note;
    [self refreshAccessibilityStatus];
}

#pragma mark - Actions

- (void)onMovePriorityUp:(id)sender {
    (void)sender;
    [self movePriorityItemBy:-1];
}

- (void)onMovePriorityDown:(id)sender {
    (void)sender;
    [self movePriorityItemBy:1];
}

- (void)movePriorityItemBy:(NSInteger)delta {
    NSInteger idx = self.priorityTable.selectedRow;
    NSInteger next = idx + delta;
    if (idx < 0 || next < 0 || next >= (NSInteger)self.priorityItems.count) {
        return;
    }
    NSNumber *item = self.priorityItems[(NSUInteger)idx];
    [self.priorityItems removeObjectAtIndex:(NSUInteger)idx];
    [self.priorityItems insertObject:item atIndex:(NSUInteger)next];
    [self.priorityTable reloadData];
    [self.priorityTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)next] byExtendingSelection:NO];
}

- (void)onPollStepperChanged:(id)sender {
    (void)sender;
    self.txtPollSeconds.integerValue = self.stpPollSeconds.integerValue;
}

- (void)onPollTextChanged:(id)sender {
    (void)sender;
    NSInteger val = self.txtPollSeconds.integerValue;
    if (val < 1) val = 1;
    if (val > 30) val = 30;
    self.txtPollSeconds.integerValue = val;
    self.stpPollSeconds.integerValue = val;
}

- (void)onRestoreTemplatesClicked:(id)sender {
    (void)sender;
    self.txtResolveDetails.stringValue = @"editing {project}";
    self.txtResolveState.stringValue = @"in DaVinci Resolve";
    self.txtBibiscoDetails.stringValue = @"editing {page}";
    self.txtBibiscoState.stringValue = @"Project: {project} \u2022 bibisco";
    self.txtWpDetails.stringValue = @"editing {map}";
    self.txtWpState.stringValue = @"in WorldPainter";
}

- (void)onOpenAccessibilityClicked:(id)sender {
    (void)sender;
    [HRProcessSnapshotService requestAccessibilityIfNeededWithPrompt:YES];
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    if (url) {
        [[NSWorkspace sharedWorkspace] openURL:url];
    }
}

- (void)onOpenPortalClicked:(id)sender {
    (void)sender;
    NSURL *url = [NSURL URLWithString:@"https://discord.com/developers/applications"];
    if (url) {
        [[NSWorkspace sharedWorkspace] openURL:url];
    }
}

- (void)onOpenConfigClicked:(id)sender {
    (void)sender;
    NSString *path = self.settingsService.configFilePath;
    if (path.length > 0) {
        [[NSWorkspace sharedWorkspace] openFile:path];
    }
}

- (void)onOpenFolderClicked:(id)sender {
    (void)sender;
    NSString *path = self.settingsService.configFilePath;
    if (path.length > 0) {
        NSURL *fileUrl = [NSURL fileURLWithPath:path];
        [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[fileUrl]];
    }
}

- (void)onSaveClicked:(id)sender {
    (void)sender;
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];

    NSInteger secs = self.txtPollSeconds.integerValue;
    if (secs < 1) secs = 1;
    if (secs > 30) secs = 30;

    HRAppSettings *updated = [[HRAppSettings alloc] init];
    updated.discordClientId = [self.txtClientId.stringValue stringByTrimmingCharactersInSet:ws];
    updated.resolveImage = [self.txtImageResolve.stringValue stringByTrimmingCharactersInSet:ws];
    updated.bibiscoImage = [self.txtImageBibisco.stringValue stringByTrimmingCharactersInSet:ws];
    updated.worldPainterImage = [self.txtImageWp.stringValue stringByTrimmingCharactersInSet:ws];

    updated.enableDaVinciResolve = (self.chkResolve.state == HRStateOn);
    updated.enableBibisco = (self.chkBibisco.state == HRStateOn);
    updated.enableWorldPainter = (self.chkWorldPainter.state == HRStateOn);
    updated.preferForegroundApp = (self.chkPreferForeground.state == HRStateOn);
    updated.showIdleWhenNoProject = (self.chkShowIdle.state == HRStateOn);
    updated.resetTimerOnProjectSwitch = (self.chkResetTimer.state == HRStateOn);
    updated.worldPainterShowDimension = (self.chkWpDimension.state == HRStateOn);
    updated.pollingIntervalMs = secs * 1000;

    updated.resolveDetailsTemplate = [self.txtResolveDetails.stringValue stringByTrimmingCharactersInSet:ws];
    updated.resolveStateTemplate = [self.txtResolveState.stringValue stringByTrimmingCharactersInSet:ws];
    updated.bibiscoDetailsTemplate = [self.txtBibiscoDetails.stringValue stringByTrimmingCharactersInSet:ws];
    updated.bibiscoStateTemplate = [self.txtBibiscoState.stringValue stringByTrimmingCharactersInSet:ws];
    updated.worldPainterDetailsTemplate = [self.txtWpDetails.stringValue stringByTrimmingCharactersInSet:ws];
    updated.worldPainterStateTemplate = [self.txtWpState.stringValue stringByTrimmingCharactersInSet:ws];
    updated.priorityOrder = [self.priorityItems copy];

    [HRLaunchAgentManager setStartupEnabled:(self.chkRunOnStartup.state == HRStateOn)];
    [self.settingsService save:updated];
    [self close];
}

- (void)onCancelClicked:(id)sender {
    (void)sender;
    [self close];
}

#pragma mark - NSTableViewDataSource / Delegate

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    (void)tableView;
    return (NSInteger)self.priorityItems.count;
}

- (nullable id)tableView:(NSTableView *)tableView objectValueForTableColumn:(nullable NSTableColumn *)tableColumn row:(NSInteger)row {
    (void)tableView;
    (void)tableColumn;
    if (row < 0 || row >= (NSInteger)self.priorityItems.count) return @"";
    HRAppKind kind = (HRAppKind)self.priorityItems[(NSUInteger)row].integerValue;
    return HRAppKindDisplayName(kind);
}

#pragma mark - NSWindowDelegate

- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    if (self.onWindowClosed) {
        self.onWindowClosed();
    }
}

@end

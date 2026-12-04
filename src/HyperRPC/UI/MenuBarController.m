#import "MenuBarController.h"
#import "AppIconProvider.h"
#import "SettingsWindowController.h"
#import "../Configuration/LaunchAgentManager.h"
#import "../Detection/ProcessSnapshotService.h"

static const NSInteger HRMenuStateOn = 1;
static const NSInteger HRMenuStateOff = 0;

@interface HRMenuBarController ()
@property (nonatomic, strong) HRSettingsService *settingsService;
@property (nonatomic, strong) HRPresenceOrchestrator *orchestrator;

@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSMenu *menu;
@property (nonatomic, strong) NSMenuItem *statusMenuItem;
@property (nonatomic, strong) NSMenuItem *accessibilityItem;
@property (nonatomic, strong) NSMenuItem *pauseItem;
@property (nonatomic, strong) NSMenuItem *toggleResolveItem;
@property (nonatomic, strong) NSMenuItem *toggleBibiscoItem;
@property (nonatomic, strong) NSMenuItem *toggleWpItem;
@property (nonatomic, strong) NSMenuItem *startupItem;

@property (nonatomic, strong, nullable) HRSettingsWindowController *openSettingsController;
@property (nonatomic, assign) BOOL exiting;
@end

@implementation HRMenuBarController

- (instancetype)initWithSettingsService:(HRSettingsService *)settingsService
                           orchestrator:(HRPresenceOrchestrator *)orchestrator {
    self = [super init];
    if (self) {
        _settingsService = settingsService;
        _orchestrator = orchestrator;

        [self setupMenuBarItem];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onOrchestratorStatusChanged:)
                                                     name:HROrchestratorStatusDidChangeNotification
                                                   object:_orchestrator];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onSettingsChanged:)
                                                     name:HRSettingsDidChangeNotification
                                                   object:_settingsService];

        [self syncMenuChecks];
        [self applyStatusToMenuBar:_orchestrator.currentStatus];
        [_orchestrator start];

        // On first run without a Discord Application ID, gently open Settings so the user can paste it right away
        if (!_settingsService.currentSettings.hasClientId) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(300 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if (!self.exiting && !self.settingsService.currentSettings.hasClientId) {
                    [self showSettingsWindow];
                }
            });
        }
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setupMenuBarItem {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
    if (self.statusItem.button) {
        self.statusItem.button.image = [HRAppIconProvider loadMenuBarIcon];
        self.statusItem.button.toolTip = @"HyperRPC \u2014 Starting...";
    }

    self.menu = [[NSMenu alloc] initWithTitle:@"HyperRPC"];
    self.menu.delegate = self;
    self.menu.autoenablesItems = NO;

    self.statusMenuItem = [[NSMenuItem alloc] initWithTitle:@"Starting HyperRPC..." action:nil keyEquivalent:@""];
    self.statusMenuItem.enabled = NO;
    [self.menu addItem:self.statusMenuItem];

    self.accessibilityItem = [[NSMenuItem alloc] initWithTitle:@"\u26A0 Grant Accessibility Access..."
                                                        action:@selector(onGrantAccessibilityClicked:)
                                                 keyEquivalent:@""];
    self.accessibilityItem.target = self;
    [self.menu addItem:self.accessibilityItem];

    [self.menu addItem:[NSMenuItem separatorItem]];

    self.pauseItem = [[NSMenuItem alloc] initWithTitle:@"Pause Rich Presence" action:@selector(onPauseClicked:) keyEquivalent:@""];
    self.pauseItem.target = self;
    [self.menu addItem:self.pauseItem];

    NSMenuItem *appsMenuContainer = [[NSMenuItem alloc] initWithTitle:@"Monitored Apps" action:nil keyEquivalent:@""];
    NSMenu *appsSubMenu = [[NSMenu alloc] initWithTitle:@"Monitored Apps"];
    appsSubMenu.autoenablesItems = NO;

    self.toggleResolveItem = [[NSMenuItem alloc] initWithTitle:@"DaVinci Resolve" action:@selector(onToggleResolve:) keyEquivalent:@""];
    self.toggleResolveItem.target = self;
    [appsSubMenu addItem:self.toggleResolveItem];

    self.toggleBibiscoItem = [[NSMenuItem alloc] initWithTitle:@"Bibisco" action:@selector(onToggleBibisco:) keyEquivalent:@""];
    self.toggleBibiscoItem.target = self;
    [appsSubMenu addItem:self.toggleBibiscoItem];

    self.toggleWpItem = [[NSMenuItem alloc] initWithTitle:@"WorldPainter" action:@selector(onToggleWorldPainter:) keyEquivalent:@""];
    self.toggleWpItem.target = self;
    [appsSubMenu addItem:self.toggleWpItem];

    appsMenuContainer.submenu = appsSubMenu;
    [self.menu addItem:appsMenuContainer];

    self.startupItem = [[NSMenuItem alloc] initWithTitle:@"Launch at macOS Login" action:@selector(onToggleStartup:) keyEquivalent:@""];
    self.startupItem.target = self;
    [self.menu addItem:self.startupItem];

    NSMenuItem *refreshItem = [[NSMenuItem alloc] initWithTitle:@"Refresh Now" action:@selector(onRefreshClicked:) keyEquivalent:@"r"];
    refreshItem.target = self;
    [self.menu addItem:refreshItem];

    [self.menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *settingsItem = [[NSMenuItem alloc] initWithTitle:@"Settings..." action:@selector(onSettingsClicked:) keyEquivalent:@","];
    settingsItem.target = self;
    [self.menu addItem:settingsItem];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit HyperRPC" action:@selector(onQuitClicked:) keyEquivalent:@"q"];
    quitItem.target = self;
    [self.menu addItem:quitItem];

    self.statusItem.menu = self.menu;
}

- (void)showSettingsWindow {
    if (self.openSettingsController) {
        [self.openSettingsController showAndFocus];
        return;
    }

    __weak typeof(self) weakSelf = self;
    HRSettingsWindowController *ctrl = [[HRSettingsWindowController alloc] initWithSettingsService:self.settingsService
                                                                                      orchestrator:self.orchestrator];
    ctrl.onWindowClosed = ^{
        weakSelf.openSettingsController = nil;
    };
    self.openSettingsController = ctrl;
    [ctrl showAndFocus];
}

- (void)syncMenuChecks {
    HRAppSettings *s = self.settingsService.currentSettings;
    self.pauseItem.state = self.orchestrator.isPaused ? HRMenuStateOn : HRMenuStateOff;
    self.toggleResolveItem.state = s.enableDaVinciResolve ? HRMenuStateOn : HRMenuStateOff;
    self.toggleBibiscoItem.state = s.enableBibisco ? HRMenuStateOn : HRMenuStateOff;
    self.toggleWpItem.state = s.enableWorldPainter ? HRMenuStateOn : HRMenuStateOff;
    self.startupItem.state = [HRLaunchAgentManager isStartupEnabled] ? HRMenuStateOn : HRMenuStateOff;

    BOOL axTrusted = [HRProcessSnapshotService isAccessibilityTrusted];
    self.accessibilityItem.hidden = axTrusted;
}

- (void)applyStatusToMenuBar:(HROrchestratorStatus *)status {
    if (self.exiting) return;

    self.statusMenuItem.title = status.headline ?: @"HyperRPC";
    NSString *tooltip = [NSString stringWithFormat:@"HyperRPC \u2014 %@", status.headline ?: @"Running"];
    if (self.statusItem.button) {
        self.statusItem.button.toolTip = tooltip;
    }
}

- (void)shutdown {
    if (self.exiting) return;
    self.exiting = YES;

    if (self.openSettingsController) {
        [self.openSettingsController close];
        self.openSettingsController = nil;
    }

    [self.orchestrator stopAndClear];

    if (self.statusItem) {
        [[NSStatusBar systemStatusBar] removeStatusItem:self.statusItem];
        self.statusItem = nil;
    }
}

#pragma mark - Notifications & NSMenuDelegate

- (void)menuWillOpen:(NSMenu *)menu {
    (void)menu;
    [self syncMenuChecks];
}

- (void)onOrchestratorStatusChanged:(NSNotification *)note {
    HROrchestratorStatus *status = note.userInfo[@"status"] ?: self.orchestrator.currentStatus;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self applyStatusToMenuBar:status];
    });
}

- (void)onSettingsChanged:(NSNotification *)note {
    (void)note;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self syncMenuChecks];
    });
}

#pragma mark - Menu Actions

- (void)onGrantAccessibilityClicked:(id)sender {
    (void)sender;
    [HRProcessSnapshotService requestAccessibilityIfNeededWithPrompt:YES];
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    if (url) {
        [[NSWorkspace sharedWorkspace] openURL:url];
    }
}

- (void)onPauseClicked:(id)sender {
    (void)sender;
    self.orchestrator.isPaused = !self.orchestrator.isPaused;
    [self syncMenuChecks];
}

- (void)onToggleResolve:(id)sender {
    (void)sender;
    BOOL next = !self.settingsService.currentSettings.enableDaVinciResolve;
    [self.settingsService setApp:HRAppKindDaVinciResolve enabled:next];
}

- (void)onToggleBibisco:(id)sender {
    (void)sender;
    BOOL next = !self.settingsService.currentSettings.enableBibisco;
    [self.settingsService setApp:HRAppKindBibisco enabled:next];
}

- (void)onToggleWorldPainter:(id)sender {
    (void)sender;
    BOOL next = !self.settingsService.currentSettings.enableWorldPainter;
    [self.settingsService setApp:HRAppKindWorldPainter enabled:next];
}

- (void)onToggleStartup:(id)sender {
    (void)sender;
    BOOL next = ![HRLaunchAgentManager isStartupEnabled];
    if ([HRLaunchAgentManager setStartupEnabled:next]) {
        self.startupItem.state = next ? HRMenuStateOn : HRMenuStateOff;
    }
}

- (void)onRefreshClicked:(id)sender {
    (void)sender;
    [self.orchestrator triggerImmediateRefresh];
}

- (void)onSettingsClicked:(id)sender {
    (void)sender;
    [self showSettingsWindow];
}

- (void)onQuitClicked:(id)sender {
    (void)sender;
    [self shutdown];
    [NSApp terminate:nil];
}

@end

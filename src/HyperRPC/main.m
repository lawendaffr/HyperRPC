#import <Cocoa/Cocoa.h>
#import <sys/file.h>
#import <fcntl.h>
#import <unistd.h>
#import <signal.h>
#import "Configuration/SettingsService.h"
#import "Services/PresenceOrchestrator.h"
#import "UI/MenuBarController.h"

static NSString *const HRShowSettingsDistributedNotification = @"com.lawendaffr.HyperRPC.ShowSettings";

@interface HRAppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) HRSettingsService *settingsService;
@property (nonatomic, strong) HRPresenceOrchestrator *orchestrator;
@property (nonatomic, strong) HRMenuBarController *menuBarController;
@property (nonatomic, assign) int lockFileFd;
@end

@implementation HRAppDelegate

- (instancetype)initWithLockFd:(int)lockFd {
    self = [super init];
    if (self) {
        _lockFileFd = lockFd;
    }
    return self;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [self installMainMenuForKeyboardShortcuts];

    self.settingsService = [[HRSettingsService alloc] init];
    self.orchestrator = [[HRPresenceOrchestrator alloc] initWithSettingsService:self.settingsService];
    self.menuBarController = [[HRMenuBarController alloc] initWithSettingsService:self.settingsService
                                                                     orchestrator:self.orchestrator];

    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(onShowSettingsNotification:)
                                                            name:HRShowSettingsDistributedNotification
                                                          object:nil];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    (void)sender;
    (void)flag;
    [self.menuBarController showSettingsWindow];
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
    [self.menuBarController shutdown];
    if (self.lockFileFd >= 0) {
        flock(self.lockFileFd, LOCK_UN);
        close(self.lockFileFd);
        self.lockFileFd = -1;
    }
}

- (void)onShowSettingsNotification:(NSNotification *)note {
    (void)note;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.menuBarController showSettingsWindow];
    });
}

/// Ensures standard Cmd+C / Cmd+V / Cmd+X / Cmd+A / Cmd+Z / Cmd+W work inside the Settings
/// window even when running as a Dockless LSUIElement menu bar app.
- (void)installMainMenuForKeyboardShortcuts {
    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"MainMenu"];

    NSMenuItem *appItem = [[NSMenuItem alloc] initWithTitle:@"HyperRPC" action:nil keyEquivalent:@""];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"HyperRPC"];
    [appMenu addItemWithTitle:@"Quit HyperRPC" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    [mainMenu addItem:appItem];

    NSMenuItem *editItem = [[NSMenuItem alloc] initWithTitle:@"Edit" action:nil keyEquivalent:@""];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"Z"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;
    [mainMenu addItem:editItem];

    NSMenuItem *windowItem = [[NSMenuItem alloc] initWithTitle:@"Window" action:nil keyEquivalent:@""];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Window"];
    [windowMenu addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    windowItem.submenu = windowMenu;
    [mainMenu addItem:windowItem];

    [NSApp setMainMenu:mainMenu];
}

@end

static int HRAcquireSingleInstanceLock(void) {
    NSString *dir = [HRSettingsService defaultAppSupportDirectory];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    NSString *lockPath = [dir stringByAppendingPathComponent:@".instance.lock"];
    int fd = open(lockPath.fileSystemRepresentation, O_CREAT | O_RDWR, 0600);
    if (fd < 0) {
        return -2; // Could not open lock file; allow startup rather than failing
    }
    if (flock(fd, LOCK_EX | LOCK_NB) != 0) {
        close(fd);
        return -1; // Already running
    }
    return fd;
}

int main(int argc, const char *argv[]) {
    (void)argc;
    (void)argv;

    // Prevent SIGPIPE from terminating the app if Discord closes its Unix domain socket
    signal(SIGPIPE, SIG_IGN);

    @autoreleasepool {
        int lockFd = HRAcquireSingleInstanceLock();
        if (lockFd == -1) {
            // Another background instance is already running — ask it to open Settings
            [[NSDistributedNotificationCenter defaultCenter] postNotificationName:HRShowSettingsDistributedNotification
                                                                           object:nil
                                                                         userInfo:nil
                                                               deliverImmediately:YES];
            return 0;
        }

        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];

        HRAppDelegate *delegate = [[HRAppDelegate alloc] initWithLockFd:lockFd];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}

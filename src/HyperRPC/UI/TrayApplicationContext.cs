using HyperRPC.Configuration;
using HyperRPC.Detection;
using HyperRPC.Services;

namespace HyperRPC.UI;

/// <summary>
/// Headless Windows 11 taskbar notification-area host (zero Alt-Tab window footprint).
/// </summary>
public sealed class TrayApplicationContext : ApplicationContext
{
    private readonly SettingsService _settingsService;
    private readonly PresenceOrchestrator _orchestrator;
    private readonly EventWaitHandle? _showSettingsSignal;
    private readonly RegisteredWaitHandle? _registeredSignalWait;
    private readonly SynchronizationContext _uiSyncContext;

    private readonly NotifyIcon _notifyIcon;
    private readonly ContextMenuStrip _menu;
    private readonly ToolStripMenuItem _statusItem;
    private readonly ToolStripMenuItem _pauseItem;
    private readonly ToolStripMenuItem _toggleResolveItem;
    private readonly ToolStripMenuItem _toggleBibiscoItem;
    private readonly ToolStripMenuItem _toggleWpItem;
    private readonly ToolStripMenuItem _startupItem;

    private SettingsForm? _openSettingsForm;
    private bool _exiting;

    public TrayApplicationContext(
        SettingsService settingsService,
        PresenceOrchestrator orchestrator,
        EventWaitHandle? showSettingsSignal = null)
    {
        _settingsService = settingsService;
        _orchestrator = orchestrator;
        _showSettingsSignal = showSettingsSignal;
        _uiSyncContext = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();

        _statusItem = new ToolStripMenuItem("Starting HyperRPC...")
        {
            Enabled = false,
            Font = new Font("Segoe UI Semibold", 9f, FontStyle.Bold),
        };

        _pauseItem = new ToolStripMenuItem("Pause Rich Presence");
        _pauseItem.Click += (_, _) =>
        {
            _orchestrator.IsPaused = !_orchestrator.IsPaused;
            _pauseItem.Checked = _orchestrator.IsPaused;
        };

        _toggleResolveItem = new ToolStripMenuItem("DaVinci Resolve") { CheckOnClick = true };
        _toggleResolveItem.Click += (_, _) => _settingsService.SetAppEnabled(AppKind.DaVinciResolve, _toggleResolveItem.Checked);

        _toggleBibiscoItem = new ToolStripMenuItem("Bibisco") { CheckOnClick = true };
        _toggleBibiscoItem.Click += (_, _) => _settingsService.SetAppEnabled(AppKind.Bibisco, _toggleBibiscoItem.Checked);

        _toggleWpItem = new ToolStripMenuItem("WorldPainter") { CheckOnClick = true };
        _toggleWpItem.Click += (_, _) => _settingsService.SetAppEnabled(AppKind.WorldPainter, _toggleWpItem.Checked);

        ToolStripMenuItem appsSubMenu = new("Monitored Apps");
        appsSubMenu.DropDownItems.AddRange([_toggleResolveItem, _toggleBibiscoItem, _toggleWpItem]);

        _startupItem = new ToolStripMenuItem("Launch at Windows Startup");
        _startupItem.Click += (_, _) =>
        {
            bool next = !StartupRegistryManager.IsStartupEnabled();
            if (StartupRegistryManager.SetStartupEnabled(next))
            {
                _startupItem.Checked = next;
            }
        };

        ToolStripMenuItem refreshItem = new("Refresh Now");
        refreshItem.Click += (_, _) => _orchestrator.TriggerImmediateRefresh();

        ToolStripMenuItem settingsItem = new("Settings...")
        {
            Font = new Font("Segoe UI", 9f, FontStyle.Bold),
        };
        settingsItem.Click += (_, _) => ShowSettingsWindow();

        ToolStripMenuItem exitItem = new("Exit HyperRPC");
        exitItem.Click += async (_, _) => await ExitCleanlyAsync();

        _menu = new ContextMenuStrip();
        _menu.Opening += (_, _) => SyncMenuChecks();
        _menu.Items.AddRange(
        [
            _statusItem,
            new ToolStripSeparator(),
            _pauseItem,
            appsSubMenu,
            _startupItem,
            refreshItem,
            new ToolStripSeparator(),
            settingsItem,
            exitItem,
        ]);

        _notifyIcon = new NotifyIcon
        {
            Icon = AppIconProvider.LoadAppIcon(),
            Text = "HyperRPC â€” Starting...",
            ContextMenuStrip = _menu,
            Visible = true,
        };
        _notifyIcon.DoubleClick += (_, _) => ShowSettingsWindow();

        _orchestrator.StatusChanged += OnOrchestratorStatusChanged;
        _settingsService.ConfigurationChanged += (_, _) => _uiSyncContext.Post(_ => SyncMenuChecks(), null);

        if (_showSettingsSignal is not null)
        {
            _registeredSignalWait = ThreadPool.RegisterWaitForSingleObject(
                _showSettingsSignal,
                (_, _) => _uiSyncContext.Post(_ => ShowSettingsWindow(), null),
                state: null,
                millisecondsTimeOutInterval: -1,
                executeOnlyOnce: false);
        }

        SyncMenuChecks();
        ApplyStatusToTray(_orchestrator.CurrentStatus);
        _orchestrator.Start();

        // Helpful first-run balloon if no Discord Application ID has been added yet
        if (!_settingsService.CurrentSettings.HasClientId)
        {
            _notifyIcon.BalloonTipTitle = "HyperRPC is running in the taskbar";
            _notifyIcon.BalloonTipText = "Right-click or double-click the tray icon to open Settings and paste your Discord Application ID.";
            _notifyIcon.BalloonTipIcon = ToolTipIcon.Info;
            _notifyIcon.ShowBalloonTip(5000);
        }
        _notifyIcon.BalloonTipClicked += (_, _) => ShowSettingsWindow();
    }

    public void ShowSettingsWindow()
    {
        if (_openSettingsForm is { IsDisposed: false })
        {
            if (_openSettingsForm.WindowState == FormWindowState.Minimized)
            {
                _openSettingsForm.WindowState = FormWindowState.Normal;
            }

            _openSettingsForm.Activate();
            _openSettingsForm.BringToFront();
            return;
        }

        _openSettingsForm = new SettingsForm(_settingsService, _orchestrator);
        _openSettingsForm.FormClosed += (_, _) =>
        {
            _openSettingsForm?.Dispose();
            _openSettingsForm = null;
            GC.Collect(0, GCCollectionMode.Optimized);
        };
        _openSettingsForm.Show();
        _openSettingsForm.Activate();
    }

    private void SyncMenuChecks()
    {
        AppSettings s = _settingsService.CurrentSettings;
        _pauseItem.Checked = _orchestrator.IsPaused;
        _toggleResolveItem.Checked = s.EnableDaVinciResolve;
        _toggleBibiscoItem.Checked = s.EnableBibisco;
        _toggleWpItem.Checked = s.EnableWorldPainter;
        _startupItem.Checked = StartupRegistryManager.IsStartupEnabled();
    }

    private void OnOrchestratorStatusChanged(object? sender, OrchestratorStatus status)
    {
        _uiSyncContext.Post(_ => ApplyStatusToTray(status), null);
    }

    private void ApplyStatusToTray(OrchestratorStatus status)
    {
        if (_exiting)
        {
            return;
        }

        _statusItem.Text = status.Headline;

        // NotifyIcon.Text has a strict 127-char limit on Windows 10/11 (63 on legacy Shell structures)
        string rawTooltip = $"HyperRPC â€” {status.Headline}";
        if (rawTooltip.Length > 63)
        {
            rawTooltip = string.Concat(rawTooltip.AsSpan(0, 60), "...");
        }

        _notifyIcon.Text = rawTooltip;
    }

    private async Task ExitCleanlyAsync()
    {
        if (_exiting)
        {
            return;
        }

        _exiting = true;
        _notifyIcon.Visible = false;

        if (_openSettingsForm is { IsDisposed: false })
        {
            _openSettingsForm.Close();
        }

        await _orchestrator.DisposeAsync();
        ExitThread();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _registeredSignalWait?.Unregister(null);
            _orchestrator.StatusChanged -= OnOrchestratorStatusChanged;
            _notifyIcon.Visible = false;
            _notifyIcon.Dispose();
            _menu.Dispose();
        }

        base.Dispose(disposing);
    }
}


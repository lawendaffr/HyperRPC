using System.Diagnostics;
using HyperRPC.Configuration;
using HyperRPC.Detection;
using HyperRPC.Services;

namespace HyperRPC.UI;

/// <summary>
/// Clean, DPI-aware Windows 11 Settings dialog opened from the taskbar system tray.
/// Disposed completely when closed so background memory usage remains minimal.
/// </summary>
public sealed class SettingsForm : Form
{
    private readonly SettingsService _settingsService;
    private readonly PresenceOrchestrator _orchestrator;

    private readonly Label _liveStatusBanner;

    // Tab 1: General & Apps
    private readonly CheckBox _chkResolve;
    private readonly CheckBox _chkBibisco;
    private readonly CheckBox _chkWorldPainter;
    private readonly ListBox _lstPriority;
    private readonly CheckBox _chkPreferForeground;
    private readonly CheckBox _chkShowIdle;
    private readonly CheckBox _chkResetTimer;
    private readonly CheckBox _chkWpDimension;
    private readonly CheckBox _chkRunOnStartup;
    private readonly NumericUpDown _numPollSeconds;

    // Tab 2: Status Format
    private readonly TextBox _txtResolveDetails;
    private readonly TextBox _txtResolveState;
    private readonly TextBox _txtBibiscoDetails;
    private readonly TextBox _txtBibiscoState;
    private readonly TextBox _txtWpDetails;
    private readonly TextBox _txtWpState;

    // Tab 3: Discord Config
    private readonly TextBox _txtClientId;
    private readonly TextBox _txtImageResolve;
    private readonly TextBox _txtImageBibisco;
    private readonly TextBox _txtImageWp;

    public SettingsForm(SettingsService settingsService, PresenceOrchestrator orchestrator)
    {
        _settingsService = settingsService;
        _orchestrator = orchestrator;

        Text = "HyperRPC — Settings";
        Icon = AppIconProvider.LoadAppIcon();
        Font = new Font("Segoe UI", 9.5f, FontStyle.Regular);
        AutoScaleMode = AutoScaleMode.Dpi;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(560, 520);

        _liveStatusBanner = new Label
        {
            Dock = DockStyle.Top,
            Height = 38,
            Padding = new Padding(14, 0, 14, 0),
            TextAlign = ContentAlignment.MiddleLeft,
            BackColor = Color.FromArgb(240, 244, 252),
            ForeColor = Color.FromArgb(30, 41, 59),
            Font = new Font("Segoe UI Semibold", 9.5f, FontStyle.Bold),
        };
        UpdateBannerText(_orchestrator.CurrentStatus);

        TabControl tabs = new()
        {
            Location = new Point(12, 48),
            Size = new Size(536, 412),
            Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right,
        };

        // --- Tab 1: General & Apps ---
        TabPage tabGeneral = new("General && Apps") { Padding = new Padding(12), UseVisualStyleBackColor = true };

        GroupBox grpApps = new()
        {
            Text = "Monitored Applications & Priority",
            Location = new Point(12, 10),
            Size = new Size(504, 178),
        };

        _chkResolve = new CheckBox { Text = "DaVinci Resolve", Location = new Point(16, 28), AutoSize = true };
        _chkBibisco = new CheckBox { Text = "Bibisco", Location = new Point(16, 56), AutoSize = true };
        _chkWorldPainter = new CheckBox { Text = "WorldPainter", Location = new Point(16, 84), AutoSize = true };
        _chkPreferForeground = new CheckBox
        {
            Text = "Prefer currently focused window when multiple apps are open",
            Location = new Point(16, 142),
            AutoSize = true,
        };

        Label lblPrio = new() { Text = "Fallback Priority:", Location = new Point(250, 24), AutoSize = true };
        _lstPriority = new ListBox
        {
            Location = new Point(250, 44),
            Size = new Size(165, 68),
            IntegralHeight = false,
        };

        Button btnUp = new() { Text = "▲", Location = new Point(422, 44), Size = new Size(64, 31) };
        btnUp.Click += (_, _) => MovePriorityItem(-1);
        Button btnDown = new() { Text = "▼", Location = new Point(422, 81), Size = new Size(64, 31) };
        btnDown.Click += (_, _) => MovePriorityItem(1);

        grpApps.Controls.AddRange([_chkResolve, _chkBibisco, _chkWorldPainter, _chkPreferForeground, lblPrio, _lstPriority, btnUp, btnDown]);

        GroupBox grpBehavior = new()
        {
            Text = "Background Behavior",
            Location = new Point(12, 198),
            Size = new Size(504, 174),
        };

        Label lblPoll = new() { Text = "Refresh interval (seconds):", Location = new Point(16, 28), AutoSize = true };
        _numPollSeconds = new NumericUpDown
        {
            Location = new Point(205, 25),
            Size = new Size(70, 26),
            Minimum = 1,
            Maximum = 30,
            Value = 3,
        };

        _chkShowIdle = new CheckBox
        {
            Text = "Show idle status when an app is open without an active project/map",
            Location = new Point(16, 62),
            AutoSize = true,
        };
        _chkResetTimer = new CheckBox
        {
            Text = "Reset elapsed timer when switching between projects or maps",
            Location = new Point(16, 90),
            AutoSize = true,
        };
        _chkWpDimension = new CheckBox
        {
            Text = "Display active dimension in WorldPainter (Surface / Nether / End)",
            Location = new Point(16, 118),
            AutoSize = true,
        };
        _chkRunOnStartup = new CheckBox
        {
            Text = "Launch HyperRPC automatically in the background when Windows starts",
            Location = new Point(16, 146),
            AutoSize = true,
        };

        grpBehavior.Controls.AddRange([lblPoll, _numPollSeconds, _chkShowIdle, _chkResetTimer, _chkWpDimension, _chkRunOnStartup]);
        tabGeneral.Controls.AddRange([grpApps, grpBehavior]);

        // --- Tab 2: Status Format ---
        TabPage tabTemplates = new("Status Format") { Padding = new Padding(12), UseVisualStyleBackColor = true };

        GroupBox grpTemplates = new()
        {
            Text = "Discord Rich Presence Text Templates",
            Location = new Point(12, 10),
            Size = new Size(504, 355),
        };

        _txtResolveDetails = AddCompactRow(grpTemplates, "Resolve Line 1 ({project}):", 28);
        _txtResolveState = AddCompactRow(grpTemplates, "Resolve Line 2 ({app}):", 66);
        _txtBibiscoDetails = AddCompactRow(grpTemplates, "Bibisco Line 1 ({page}):", 116);
        _txtBibiscoState = AddCompactRow(grpTemplates, "Bibisco Line 2 ({project}):", 154);
        _txtWpDetails = AddCompactRow(grpTemplates, "WorldPainter Line 1 ({map}):", 204);
        _txtWpState = AddCompactRow(grpTemplates, "WorldPainter Line 2 ({app}):", 242);

        Button btnResetTemplates = new()
        {
            Text = "Restore Default Templates",
            Location = new Point(14, 300),
            Size = new Size(195, 32),
        };
        btnResetTemplates.Click += (_, _) =>
        {
            _txtResolveDetails.Text = "editing {project}";
            _txtResolveState.Text = "in DaVinci Resolve";
            _txtBibiscoDetails.Text = "editing {page}";
            _txtBibiscoState.Text = "Project: {project} • bibisco";
            _txtWpDetails.Text = "editing {map}";
            _txtWpState.Text = "in WorldPainter";
        };
        grpTemplates.Controls.Add(btnResetTemplates);
        tabTemplates.Controls.Add(grpTemplates);

        // --- Tab 3: Discord Config ---
        TabPage tabDiscord = new("Discord Config") { Padding = new Padding(12), UseVisualStyleBackColor = true };

        Label lblConfigNote = new()
        {
            Text = "All settings are stored automatically in %APPDATA%\\HyperRPC\\config.json.\nPaste your single Discord Application ID from discord.com/developers/applications:",
            Location = new Point(14, 12),
            Size = new Size(500, 40),
            ForeColor = Color.FromArgb(71, 85, 105),
        };

        _txtClientId = AddCompactRow(tabDiscord, "Discord Application ID:", 66, placeholder: "e.g. 1234567890123456789");

        Label lblLogos = new()
        {
            Text = "Optional Custom Logo Overrides (leave blank for built-in official logos):",
            Location = new Point(14, 124),
            AutoSize = true,
            ForeColor = Color.FromArgb(71, 85, 105),
        };

        _txtImageResolve = AddCompactRow(tabDiscord, "DaVinci Resolve Logo:", 152, placeholder: "Blank = official DaVinci Resolve logo");
        _txtImageBibisco = AddCompactRow(tabDiscord, "Bibisco Logo:", 190, placeholder: "Blank = official Bibisco logo");
        _txtImageWp = AddCompactRow(tabDiscord, "WorldPainter Logo:", 228, placeholder: "Blank = official WorldPainter logo");

        Button btnOpenPortal = new()
        {
            Text = "Open Discord Developer Portal",
            Location = new Point(14, 300),
            Size = new Size(220, 32),
        };
        btnOpenPortal.Click += (_, _) => OpenUrl("https://discord.com/developers/applications");

        Button btnOpenConfig = new()
        {
            Text = "Open config.json",
            Location = new Point(244, 300),
            Size = new Size(145, 32),
        };
        btnOpenConfig.Click += (_, _) => OpenFileInEditor(_settingsService.ConfigFilePath);

        Button btnOpenFolder = new()
        {
            Text = "Config Folder",
            Location = new Point(399, 300),
            Size = new Size(115, 32),
        };
        btnOpenFolder.Click += (_, _) => OpenConfigFolder();

        tabDiscord.Controls.AddRange([lblConfigNote, lblLogos, btnOpenPortal, btnOpenConfig, btnOpenFolder]);

        tabs.TabPages.AddRange([tabGeneral, tabTemplates, tabDiscord]);

        // Bottom dialog buttons
        Button btnSave = new()
        {
            Text = "Save & Apply",
            Location = new Point(338, 472),
            Size = new Size(105, 34),
            DialogResult = DialogResult.OK,
        };
        btnSave.Click += OnSaveClicked;

        Button btnCancel = new()
        {
            Text = "Cancel",
            Location = new Point(451, 472),
            Size = new Size(97, 34),
            DialogResult = DialogResult.Cancel,
        };

        AcceptButton = btnSave;
        CancelButton = btnCancel;

        Controls.AddRange([_liveStatusBanner, tabs, btnSave, btnCancel]);

        LoadCurrentValues();
        _orchestrator.StatusChanged += OnOrchestratorStatusChanged;
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        _orchestrator.StatusChanged -= OnOrchestratorStatusChanged;
        base.OnFormClosed(e);
    }

    private void OnOrchestratorStatusChanged(object? sender, OrchestratorStatus status)
    {
        if (IsDisposed || !IsHandleCreated)
        {
            return;
        }

        BeginInvoke(() => UpdateBannerText(status));
    }

    private void UpdateBannerText(OrchestratorStatus status)
    {
        string prefix = status.State switch
        {
            RpcConnectionState.Active => "● Live on Discord — ",
            RpcConnectionState.Paused => "⏸ ",
            RpcConnectionState.MissingClientId => "⚠ ",
            RpcConnectionState.DiscordUnavailable => "◌ ",
            _ => "○ ",
        };

        _liveStatusBanner.Text = prefix + status.Headline;
    }

    private void LoadCurrentValues()
    {
        AppSettings s = _settingsService.CurrentSettings;

        _chkResolve.Checked = s.EnableDaVinciResolve;
        _chkBibisco.Checked = s.EnableBibisco;
        _chkWorldPainter.Checked = s.EnableWorldPainter;
        _chkPreferForeground.Checked = s.PreferForegroundApp;
        _chkShowIdle.Checked = s.ShowIdleWhenNoProject;
        _chkResetTimer.Checked = s.ResetTimerOnProjectSwitch;
        _chkWpDimension.Checked = s.WorldPainterShowDimension;
        _chkRunOnStartup.Checked = StartupRegistryManager.IsStartupEnabled();

        int secs = Math.Clamp(s.PollingIntervalMs / 1000, 1, 30);
        _numPollSeconds.Value = secs;

        _lstPriority.Items.Clear();
        foreach (AppKind kind in s.PriorityOrder)
        {
            _lstPriority.Items.Add(new PriorityListItem(kind));
        }

        if (_lstPriority.Items.Count > 0)
        {
            _lstPriority.SelectedIndex = 0;
        }

        _txtResolveDetails.Text = s.ResolveDetailsTemplate;
        _txtResolveState.Text = s.ResolveStateTemplate;
        _txtBibiscoDetails.Text = s.BibiscoDetailsTemplate;
        _txtBibiscoState.Text = s.BibiscoStateTemplate;
        _txtWpDetails.Text = s.WorldPainterDetailsTemplate;
        _txtWpState.Text = s.WorldPainterStateTemplate;

        _txtClientId.Text = s.DiscordClientId;
        _txtImageResolve.Text = s.ResolveImage;
        _txtImageBibisco.Text = s.BibiscoImage;
        _txtImageWp.Text = s.WorldPainterImage;
    }

    private void MovePriorityItem(int delta)
    {
        int index = _lstPriority.SelectedIndex;
        int next = index + delta;
        if (index < 0 || next < 0 || next >= _lstPriority.Items.Count)
        {
            return;
        }

        object item = _lstPriority.Items[index]!;
        _lstPriority.Items.RemoveAt(index);
        _lstPriority.Items.Insert(next, item);
        _lstPriority.SelectedIndex = next;
    }

    private void OnSaveClicked(object? sender, EventArgs e)
    {
        List<AppKind> order = [];
        foreach (object? obj in _lstPriority.Items)
        {
            if (obj is PriorityListItem pli)
            {
                order.Add(pli.Kind);
            }
        }

        AppSettings updatedSettings = new()
        {
            DiscordClientId = _txtClientId.Text.Trim(),
            ResolveImage = _txtImageResolve.Text.Trim(),
            BibiscoImage = _txtImageBibisco.Text.Trim(),
            WorldPainterImage = _txtImageWp.Text.Trim(),
            EnableDaVinciResolve = _chkResolve.Checked,
            EnableBibisco = _chkBibisco.Checked,
            EnableWorldPainter = _chkWorldPainter.Checked,
            PreferForegroundApp = _chkPreferForeground.Checked,
            ShowIdleWhenNoProject = _chkShowIdle.Checked,
            ResetTimerOnProjectSwitch = _chkResetTimer.Checked,
            WorldPainterShowDimension = _chkWpDimension.Checked,
            PollingIntervalMs = (int)_numPollSeconds.Value * 1000,
            ResolveDetailsTemplate = _txtResolveDetails.Text.Trim(),
            ResolveStateTemplate = _txtResolveState.Text.Trim(),
            BibiscoDetailsTemplate = _txtBibiscoDetails.Text.Trim(),
            BibiscoStateTemplate = _txtBibiscoState.Text.Trim(),
            WorldPainterDetailsTemplate = _txtWpDetails.Text.Trim(),
            WorldPainterStateTemplate = _txtWpState.Text.Trim(),
            PriorityOrder = order,
        };

        StartupRegistryManager.SetStartupEnabled(_chkRunOnStartup.Checked);
        _settingsService.Save(updatedSettings);
        Close();
    }

    private static TextBox AddCompactRow(Control parent, string labelText, int y, string? placeholder = null)
    {
        Label lbl = new() { Text = labelText, Location = new Point(14, y + 4), Size = new Size(195, 22) };
        TextBox txt = new()
        {
            Location = new Point(214, y),
            Size = new Size(276, 26),
            PlaceholderText = placeholder ?? string.Empty,
        };
        parent.Controls.Add(lbl);
        parent.Controls.Add(txt);
        return txt;
    }

    private static void OpenUrl(string url)
    {
        try
        {
            Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
        }
        catch
        {
            // Ignore
        }
    }

    private static void OpenFileInEditor(string filePath)
    {
        try
        {
            Process.Start(new ProcessStartInfo("notepad.exe", $"\"{filePath}\"") { UseShellExecute = true });
        }
        catch
        {
            // Ignore
        }
    }

    private void OpenConfigFolder()
    {
        try
        {
            string? folder = Path.GetDirectoryName(_settingsService.ConfigFilePath);
            if (!string.IsNullOrEmpty(folder))
            {
                Process.Start(new ProcessStartInfo("explorer.exe", $"\"{folder}\"") { UseShellExecute = true });
            }
        }
        catch
        {
            // Ignore
        }
    }

    private sealed record PriorityListItem(AppKind Kind)
    {
        public override string ToString() => PresenceOrchestrator.GetDisplayName(Kind);
    }
}

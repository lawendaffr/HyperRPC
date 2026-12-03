using HyperRPC.Configuration;
using HyperRPC.Detection;
using HyperRPC.Discord;

namespace HyperRPC.Services;

public enum RpcConnectionState
{
    Idle,
    Paused,
    MissingClientId,
    DiscordUnavailable,
    Active,
}

public sealed record OrchestratorStatus(
    RpcConnectionState State,
    AppKind? ActiveApp,
    string Headline,
    string? Subline);

/// <summary>
/// Coordinates periodic lightweight app detection, foreground tracking, elapsed timers,
/// and deduplicated Discord IPC Rich Presence updates.
/// </summary>
public sealed class PresenceOrchestrator : IAsyncDisposable
{
    private readonly SettingsService _settingsService;
    private readonly ProcessSnapshotService _snapshotService = new();
    private readonly DiscordIpcClient _discordClient = new();
    private readonly Dictionary<AppKind, IAppDetector> _detectors;
    private readonly Dictionary<AppKind, long> _appStartTimestamps = [];
    private readonly Dictionary<AppKind, string?> _lastPrimaryItems = [];

    private readonly SemaphoreSlim _wakeSignal = new(0, 1);
    private CancellationTokenSource? _cts;
    private Task? _loopTask;

    private volatile bool _isPaused;
    private AppKind? _lastForegroundApp;
    private PublishedActivityKey? _lastPublishedKey;

    public PresenceOrchestrator(SettingsService settingsService)
    {
        _settingsService = settingsService;
        _detectors = new Dictionary<AppKind, IAppDetector>
        {
            [AppKind.DaVinciResolve] = new DaVinciResolveDetector(),
            [AppKind.Bibisco] = new BibiscoDetector(),
            [AppKind.WorldPainter] = new WorldPainterDetector(),
        };

        _settingsService.ConfigurationChanged += OnConfigurationChanged;
    }

    public event EventHandler<OrchestratorStatus>? StatusChanged;

    public OrchestratorStatus CurrentStatus { get; private set; } = new(
        RpcConnectionState.Idle,
        null,
        "Waiting for supported apps...",
        null);

    public bool IsPaused
    {
        get => _isPaused;
        set
        {
            if (_isPaused == value)
            {
                return;
            }

            _isPaused = value;
            TriggerImmediateRefresh();
        }
    }

    public void Start()
    {
        if (_loopTask is not null)
        {
            return;
        }

        _cts = new CancellationTokenSource();
        _loopTask = Task.Run(() => RunLoopAsync(_cts.Token));
    }

    public void TriggerImmediateRefresh()
    {
        if (_wakeSignal.CurrentCount == 0)
        {
            try
            {
                _wakeSignal.Release();
            }
            catch (SemaphoreFullException)
            {
                // Already signaled
            }
        }
    }

    private void OnConfigurationChanged(object? sender, EventArgs e)
    {
        _lastPublishedKey = null;
        TriggerImmediateRefresh();
    }

    private async Task RunLoopAsync(CancellationToken cancellationToken)
    {
        while (!cancellationToken.IsCancellationRequested)
        {
            int intervalMs = 3000;
            try
            {
                AppSettings settings = _settingsService.CurrentSettings;
                intervalMs = settings.PollingIntervalMs;

                await EvaluateTickAsync(settings, cancellationToken).ConfigureAwait(false);
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                break;
            }
            catch
            {
                // Keep background service resilient against transient OS errors
            }

            try
            {
                await _wakeSignal.WaitAsync(TimeSpan.FromMilliseconds(intervalMs), cancellationToken)
                    .ConfigureAwait(false);
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                break;
            }
        }
    }

    private async Task EvaluateTickAsync(AppSettings settings, CancellationToken cancellationToken)
    {
        if (_isPaused)
        {
            if (_lastPublishedKey is not null || _discordClient.IsConnected)
            {
                await _discordClient.ClearActivityAsync(cancellationToken).ConfigureAwait(false);
                _lastPublishedKey = null;
            }

            UpdateStatus(new OrchestratorStatus(RpcConnectionState.Paused, null, "Rich Presence paused", null));
            return;
        }

        SystemWindowSnapshot snapshot = _snapshotService.Capture();
        Dictionary<AppKind, ActiveAppActivity> detected = [];

        foreach ((AppKind kind, IAppDetector detector) in _detectors)
        {
            if (!settings.IsAppEnabled(kind))
            {
                _appStartTimestamps.Remove(kind);
                _lastPrimaryItems.Remove(kind);
                continue;
            }

            ActiveAppActivity? activity = detector.Detect(snapshot);
            if (activity is null)
            {
                _appStartTimestamps.Remove(kind);
                _lastPrimaryItems.Remove(kind);
                continue;
            }

            if (!activity.IsEditingItem && !settings.ShowIdleWhenNoProject)
            {
                continue;
            }

            UpdateAppTimer(kind, activity.PrimaryItem, settings.ResetTimerOnProjectSwitch);
            detected[kind] = activity;
        }

        if (detected.Count == 0)
        {
            _lastForegroundApp = null;
            if (_lastPublishedKey is not null || _discordClient.IsConnected)
            {
                await _discordClient.ClearActivityAsync(cancellationToken).ConfigureAwait(false);
                _lastPublishedKey = null;
                GC.Collect(0, GCCollectionMode.Optimized);
            }

            string idleSub = settings.HasClientId
                ? "Monitoring DaVinci Resolve, Bibisco & WorldPainter"
                : "Tip: Set your Discord Application ID in Settings";
            UpdateStatus(new OrchestratorStatus(
                RpcConnectionState.Idle,
                null,
                "Waiting for supported apps...",
                idleSub));
            return;
        }

        ActiveAppActivity chosen = SelectWinningActivity(detected, snapshot.ForegroundProcessId, settings);
        string clientId = settings.DiscordClientId.Trim();
        (string details, string? state) = FormatActivityText(chosen, settings);

        if (string.IsNullOrWhiteSpace(clientId))
        {
            if (_lastPublishedKey is not null || _discordClient.IsConnected)
            {
                await _discordClient.ClearActivityAsync(cancellationToken).ConfigureAwait(false);
                _lastPublishedKey = null;
            }

            UpdateStatus(new OrchestratorStatus(
                RpcConnectionState.MissingClientId,
                chosen.App,
                $"Detected {GetDisplayName(chosen.App)} (Set Application ID in Settings)",
                details));
            return;
        }

        long startEpoch = _appStartTimestamps.TryGetValue(chosen.App, out long ts)
            ? ts
            : DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        string largeImage = settings.GetLargeImageFor(chosen.App);
        string appDisplayName = GetDisplayName(chosen.App);

        PublishedActivityKey currentKey = new(
            ClientId: clientId,
            App: chosen.App,
            Pid: chosen.ProcessId,
            Details: details,
            State: state,
            LargeImage: largeImage,
            StartEpoch: startEpoch);

        if (_discordClient.IsConnected && _lastPublishedKey == currentKey)
        {
            return;
        }

        DiscordActivityPayload payload = new()
        {
            Details = DiscordActivityPayload.SanitizeDiscordText(details),
            State = DiscordActivityPayload.SanitizeDiscordText(state),
            Timestamps = new DiscordTimestamps(startEpoch),
            Assets = new DiscordAssets
            {
                LargeImage = largeImage,
                LargeText = appDisplayName,
            },
        };

        bool ok = await _discordClient.SetActivityAsync(clientId, chosen.ProcessId, payload, cancellationToken)
            .ConfigureAwait(false);

        if (ok)
        {
            _lastPublishedKey = currentKey;
            string summaryLine = state is not null ? $"{details} • {state}" : details;
            UpdateStatus(new OrchestratorStatus(
                RpcConnectionState.Active,
                chosen.App,
                $"{appDisplayName}: {details}",
                summaryLine));
        }
        else
        {
            _lastPublishedKey = null;
            UpdateStatus(new OrchestratorStatus(
                RpcConnectionState.DiscordUnavailable,
                chosen.App,
                $"Detected {appDisplayName} (Waiting for Discord desktop...)",
                details));
        }
    }

    private void UpdateAppTimer(AppKind kind, string? primaryItem, bool resetOnItemChange)
    {
        long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        if (!_appStartTimestamps.ContainsKey(kind))
        {
            _appStartTimestamps[kind] = now;
            _lastPrimaryItems[kind] = primaryItem;
            return;
        }

        if (resetOnItemChange &&
            _lastPrimaryItems.TryGetValue(kind, out string? prevItem) &&
            !string.Equals(prevItem, primaryItem, StringComparison.Ordinal))
        {
            _appStartTimestamps[kind] = now;
        }

        _lastPrimaryItems[kind] = primaryItem;
    }

    private ActiveAppActivity SelectWinningActivity(
        Dictionary<AppKind, ActiveAppActivity> detected,
        int foregroundPid,
        AppSettings settings)
    {
        if (settings.PreferForegroundApp)
        {
            foreach ((AppKind kind, ActiveAppActivity act) in detected)
            {
                if (act.ProcessId == foregroundPid)
                {
                    _lastForegroundApp = kind;
                    return act;
                }
            }

            if (_lastForegroundApp is { } remembered && detected.TryGetValue(remembered, out ActiveAppActivity? sticky))
            {
                return sticky;
            }
        }

        foreach (AppKind priorityKind in settings.PriorityOrder)
        {
            if (detected.TryGetValue(priorityKind, out ActiveAppActivity? match))
            {
                return match;
            }
        }

        return detected.Values.First();
    }

    internal static (string Details, string? State) FormatActivityText(ActiveAppActivity activity, AppSettings settings)
    {
        string appName = GetDisplayName(activity.App);

        if (!activity.IsEditingItem || string.IsNullOrWhiteSpace(activity.PrimaryItem))
        {
            string idleLabel = activity.SecondaryContext ?? "Idle";
            return (idleLabel, $"in {appName}");
        }

        return activity.App switch
        {
            AppKind.DaVinciResolve => (
                settings.ResolveDetailsTemplate
                    .Replace("{project}", activity.PrimaryItem, StringComparison.OrdinalIgnoreCase)
                    .Replace("{app}", appName, StringComparison.OrdinalIgnoreCase),
                settings.ResolveStateTemplate
                    .Replace("{project}", activity.PrimaryItem, StringComparison.OrdinalIgnoreCase)
                    .Replace("{app}", appName, StringComparison.OrdinalIgnoreCase)),

            AppKind.Bibisco => (
                settings.BibiscoDetailsTemplate
                    .Replace("{page}", activity.PrimaryItem, StringComparison.OrdinalIgnoreCase)
                    .Replace("{project}", activity.SecondaryContext ?? string.Empty, StringComparison.OrdinalIgnoreCase)
                    .Replace("{app}", appName, StringComparison.OrdinalIgnoreCase),
                !string.IsNullOrWhiteSpace(activity.SecondaryContext)
                    ? settings.BibiscoStateTemplate
                        .Replace("{project}", activity.SecondaryContext, StringComparison.OrdinalIgnoreCase)
                        .Replace("{page}", activity.PrimaryItem, StringComparison.OrdinalIgnoreCase)
                        .Replace("{app}", appName, StringComparison.OrdinalIgnoreCase)
                    : $"in {appName}"),

            AppKind.WorldPainter => (
                settings.WorldPainterDetailsTemplate
                    .Replace("{map}", activity.PrimaryItem, StringComparison.OrdinalIgnoreCase)
                    .Replace("{app}", appName, StringComparison.OrdinalIgnoreCase),
                settings.WorldPainterShowDimension && !string.IsNullOrWhiteSpace(activity.SecondaryContext)
                    ? $"{appName} • {activity.SecondaryContext}"
                    : settings.WorldPainterStateTemplate
                        .Replace("{map}", activity.PrimaryItem, StringComparison.OrdinalIgnoreCase)
                        .Replace("{app}", appName, StringComparison.OrdinalIgnoreCase)),

            _ => ($"editing {activity.PrimaryItem}", $"in {appName}"),
        };
    }

    public static string GetDisplayName(AppKind kind) => kind switch
    {
        AppKind.DaVinciResolve => "DaVinci Resolve",
        AppKind.Bibisco => "bibisco",
        AppKind.WorldPainter => "WorldPainter",
        _ => kind.ToString(),
    };

    private void UpdateStatus(OrchestratorStatus next)
    {
        if (CurrentStatus == next)
        {
            return;
        }

        CurrentStatus = next;
        StatusChanged?.Invoke(this, next);
    }

    public async ValueTask DisposeAsync()
    {
        _settingsService.ConfigurationChanged -= OnConfigurationChanged;

        if (_cts is not null)
        {
            await _cts.CancelAsync().ConfigureAwait(false);
        }

        if (_loopTask is not null)
        {
            try
            {
                await _loopTask.ConfigureAwait(false);
            }
            catch
            {
                // Ignore cancellation
            }
        }

        await _discordClient.DisposeAsync().ConfigureAwait(false);

        foreach (IAppDetector detector in _detectors.Values)
        {
            if (detector is IDisposable disp)
            {
                disp.Dispose();
            }
        }

        _cts?.Dispose();
        _wakeSignal.Dispose();
    }

    private sealed record PublishedActivityKey(
        string ClientId,
        AppKind App,
        int Pid,
        string Details,
        string? State,
        string LargeImage,
        long StartEpoch);
}

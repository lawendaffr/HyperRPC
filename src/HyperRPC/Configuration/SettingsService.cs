using System.Text.Json;
using HyperRPC.Detection;

namespace HyperRPC.Configuration;

/// <summary>
/// Thread-safe configuration manager that automatically initializes %APPDATA%\HyperRPC\config.json on first run.
/// </summary>
public sealed class SettingsService
{
    private readonly Lock _sync = new();
    private readonly string _configFilePath;

    private AppSettings _settings = new();

    public SettingsService(string? configFilePath = null)
    {
        string appDataDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "HyperRPC");
        Directory.CreateDirectory(appDataDir);

        _configFilePath = configFilePath ?? Path.Combine(appDataDir, "config.json");
        Reload();
    }

    public event EventHandler? ConfigurationChanged;

    public string ConfigFilePath => _configFilePath;

    public AppSettings CurrentSettings
    {
        get
        {
            lock (_sync)
            {
                return _settings.Clone();
            }
        }
    }

    public void Reload()
    {
        AppSettings loaded = LoadOrCreateConfig();
        lock (_sync)
        {
            _settings = loaded;
        }
    }

    public void Save(AppSettings newSettings)
    {
        NormalizeSettings(newSettings);

        string json = JsonSerializer.Serialize(newSettings, AppSettingsJsonContext.Default.AppSettings);
        string? dir = Path.GetDirectoryName(_configFilePath);
        if (!string.IsNullOrEmpty(dir))
        {
            Directory.CreateDirectory(dir);
        }

        File.WriteAllText(_configFilePath, json);

        lock (_sync)
        {
            _settings = newSettings.Clone();
        }

        ConfigurationChanged?.Invoke(this, EventArgs.Empty);
    }

    public void SetAppEnabled(AppKind kind, bool enabled)
    {
        AppSettings updated;
        lock (_sync)
        {
            updated = _settings.Clone();
        }

        switch (kind)
        {
            case AppKind.DaVinciResolve:
                updated.EnableDaVinciResolve = enabled;
                break;
            case AppKind.Bibisco:
                updated.EnableBibisco = enabled;
                break;
            case AppKind.WorldPainter:
                updated.EnableWorldPainter = enabled;
                break;
        }

        Save(updated);
    }

    private AppSettings LoadOrCreateConfig()
    {
        try
        {
            if (File.Exists(_configFilePath))
            {
                string json = File.ReadAllText(_configFilePath);
                AppSettings? parsed = JsonSerializer.Deserialize(json, AppSettingsJsonContext.Default.AppSettings);
                if (parsed is not null)
                {
                    NormalizeSettings(parsed);
                    return parsed;
                }
            }
        }
        catch
        {
            // Fall back to clean defaults if config.json was corrupted manually
        }

        AppSettings defaults = new();
        NormalizeSettings(defaults);

        try
        {
            string? dir = Path.GetDirectoryName(_configFilePath);
            if (!string.IsNullOrEmpty(dir))
            {
                Directory.CreateDirectory(dir);
            }

            string json = JsonSerializer.Serialize(defaults, AppSettingsJsonContext.Default.AppSettings);
            File.WriteAllText(_configFilePath, json);
        }
        catch
        {
            // Non-fatal if AppData is temporarily unavailable
        }

        return defaults;
    }

    private static void NormalizeSettings(AppSettings settings)
    {
        settings.DiscordClientId = settings.DiscordClientId?.Trim() ?? string.Empty;
        settings.ResolveImage = settings.ResolveImage?.Trim() ?? string.Empty;
        settings.BibiscoImage = settings.BibiscoImage?.Trim() ?? string.Empty;
        settings.WorldPainterImage = settings.WorldPainterImage?.Trim() ?? string.Empty;
        settings.PollingIntervalMs = Math.Clamp(settings.PollingIntervalMs, 1000, 30000);

        if (string.IsNullOrWhiteSpace(settings.ResolveDetailsTemplate))
        {
            settings.ResolveDetailsTemplate = "editing {project}";
        }

        if (string.IsNullOrWhiteSpace(settings.ResolveStateTemplate))
        {
            settings.ResolveStateTemplate = "in DaVinci Resolve";
        }

        if (string.IsNullOrWhiteSpace(settings.BibiscoDetailsTemplate))
        {
            settings.BibiscoDetailsTemplate = "editing {page}";
        }

        if (string.IsNullOrWhiteSpace(settings.BibiscoStateTemplate))
        {
            settings.BibiscoStateTemplate = "Project: {project} • bibisco";
        }

        if (string.IsNullOrWhiteSpace(settings.WorldPainterDetailsTemplate))
        {
            settings.WorldPainterDetailsTemplate = "editing {map}";
        }

        if (string.IsNullOrWhiteSpace(settings.WorldPainterStateTemplate))
        {
            settings.WorldPainterStateTemplate = "in WorldPainter";
        }

        foreach (AppKind kind in Enum.GetValues<AppKind>())
        {
            if (!settings.PriorityOrder.Contains(kind))
            {
                settings.PriorityOrder.Add(kind);
            }
        }
    }
}

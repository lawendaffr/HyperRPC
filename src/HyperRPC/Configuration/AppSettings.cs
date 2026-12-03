using System.Text.Json.Serialization;
using HyperRPC.Detection;

namespace HyperRPC.Configuration;

/// <summary>
/// Application configuration automatically created and persisted at %APPDATA%\HyperRPC\config.json.
/// Uses a single Discord Application ID across all monitored apps.
/// </summary>
public sealed class AppSettings
{
    public const string DefaultResolveLogoUrl = "https://upload.wikimedia.org/wikipedia/commons/4/4d/DaVinci_Resolve_Studio.png";
    public const string DefaultBibiscoLogoUrl = "https://raw.githubusercontent.com/andreafeccomandi/bibisco/master/bibisco/app/images/bibisco-circle-hr.png";
    public const string DefaultWorldPainterLogoUrl = "https://raw.githubusercontent.com/Captain-Chaos/WorldPainter/master/WorldPainter/WPGUI/src/main/resources/org/pepsoft/worldpainter/icons/shovel-icon.png";

    public string DiscordClientId { get; set; } = string.Empty;

    public string ResolveImage { get; set; } = string.Empty;
    public string BibiscoImage { get; set; } = string.Empty;
    public string WorldPainterImage { get; set; } = string.Empty;

    public bool EnableDaVinciResolve { get; set; } = true;
    public bool EnableBibisco { get; set; } = true;
    public bool EnableWorldPainter { get; set; } = true;

    public int PollingIntervalMs { get; set; } = 3000;
    public bool PreferForegroundApp { get; set; } = true;
    public bool ShowIdleWhenNoProject { get; set; } = true;
    public bool ResetTimerOnProjectSwitch { get; set; }
    public bool WorldPainterShowDimension { get; set; }

    public string ResolveDetailsTemplate { get; set; } = "editing {project}";
    public string ResolveStateTemplate { get; set; } = "in DaVinci Resolve";
    public string BibiscoDetailsTemplate { get; set; } = "editing {page}";
    public string BibiscoStateTemplate { get; set; } = "Project: {project} • bibisco";
    public string WorldPainterDetailsTemplate { get; set; } = "editing {map}";
    public string WorldPainterStateTemplate { get; set; } = "in WorldPainter";

    public List<AppKind> PriorityOrder { get; set; } =
    [
        AppKind.DaVinciResolve,
        AppKind.Bibisco,
        AppKind.WorldPainter,
    ];

    [JsonIgnore]
    public bool HasClientId => !string.IsNullOrWhiteSpace(DiscordClientId);

    public bool IsAppEnabled(AppKind kind) => kind switch
    {
        AppKind.DaVinciResolve => EnableDaVinciResolve,
        AppKind.Bibisco => EnableBibisco,
        AppKind.WorldPainter => EnableWorldPainter,
        _ => false,
    };

    public string GetLargeImageFor(AppKind kind) => kind switch
    {
        AppKind.DaVinciResolve => !string.IsNullOrWhiteSpace(ResolveImage)
            ? ResolveImage.Trim()
            : DefaultResolveLogoUrl,
        AppKind.Bibisco => !string.IsNullOrWhiteSpace(BibiscoImage)
            ? BibiscoImage.Trim()
            : DefaultBibiscoLogoUrl,
        AppKind.WorldPainter => !string.IsNullOrWhiteSpace(WorldPainterImage)
            ? WorldPainterImage.Trim()
            : DefaultWorldPainterLogoUrl,
        _ => DefaultResolveLogoUrl,
    };

    public AppSettings Clone() => new()
    {
        DiscordClientId = DiscordClientId,
        ResolveImage = ResolveImage,
        BibiscoImage = BibiscoImage,
        WorldPainterImage = WorldPainterImage,
        EnableDaVinciResolve = EnableDaVinciResolve,
        EnableBibisco = EnableBibisco,
        EnableWorldPainter = EnableWorldPainter,
        PollingIntervalMs = PollingIntervalMs,
        PreferForegroundApp = PreferForegroundApp,
        ShowIdleWhenNoProject = ShowIdleWhenNoProject,
        ResetTimerOnProjectSwitch = ResetTimerOnProjectSwitch,
        WorldPainterShowDimension = WorldPainterShowDimension,
        ResolveDetailsTemplate = ResolveDetailsTemplate,
        ResolveStateTemplate = ResolveStateTemplate,
        BibiscoDetailsTemplate = BibiscoDetailsTemplate,
        BibiscoStateTemplate = BibiscoStateTemplate,
        WorldPainterDetailsTemplate = WorldPainterDetailsTemplate,
        WorldPainterStateTemplate = WorldPainterStateTemplate,
        PriorityOrder = [.. PriorityOrder],
    };
}

[JsonSourceGenerationOptions(WriteIndented = true, UseStringEnumConverter = true)]
[JsonSerializable(typeof(AppSettings))]
internal partial class AppSettingsJsonContext : JsonSerializerContext;

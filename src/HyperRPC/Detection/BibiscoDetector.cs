using System.Text.RegularExpressions;

namespace HyperRPC.Detection;

/// <summary>
/// Version-independent detector for Bibisco (e.g. bibisco-6.0.1.exe, bibisco.exe, Supporters & Community editions).
/// Combines live Electron UIA route/DOM heading inspection with Bibisco's LokiJS project database.
/// </summary>
public sealed partial class BibiscoDetector : IAppDetector, IDisposable
{
    private readonly BibiscoProjectReader _projectReader;
    private readonly BibiscoUiAutomationReader _uiaReader;

    private string? _lastKnownPageName;

    public BibiscoDetector()
        : this(null, null)
    {
    }

    internal BibiscoDetector(
        BibiscoProjectReader? projectReader,
        BibiscoUiAutomationReader? uiaReader)
    {
        _projectReader = projectReader ?? new BibiscoProjectReader();
        _uiaReader = uiaReader ?? new BibiscoUiAutomationReader();
    }

    public AppKind Kind => AppKind.Bibisco;

    [GeneratedRegex(@"^bibisco(?:[-_.\s].*)?\.exe$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex BibiscoExeRegex();

    public ActiveAppActivity? Detect(SystemWindowSnapshot snapshot)
    {
        GuiProcessEntry? bibiscoProc = null;
        TopLevelWindowInfo? mainWindow = null;

        foreach (GuiProcessEntry entry in snapshot.Processes)
        {
            if (!IsBibiscoProcess(entry.Metadata))
            {
                continue;
            }

            TopLevelWindowInfo? candidateWin = entry.Windows.FirstOrDefault(w =>
                string.Equals(w.ClassName, "Chrome_WidgetWin_1", StringComparison.Ordinal) &&
                !string.IsNullOrWhiteSpace(w.Title));

            if (candidateWin is not null)
            {
                bibiscoProc = entry;
                mainWindow = candidateWin;
                break;
            }
        }

        if (bibiscoProc is null || mainWindow is null)
        {
            _lastKnownPageName = null;
            return null;
        }

        BibiscoDomSnapshot? dom = _uiaReader.TryQueryWindow(mainWindow.Handle);
        BibiscoProjectData? project = _projectReader.TryGetActiveProject();

        return ResolveActivity(bibiscoProc.Metadata.ProcessId, dom, project, ref _lastKnownPageName);
    }

    internal static bool IsBibiscoProcess(ProcessMetadata meta)
    {
        if (meta.ExecutableName.Contains("uninstall", StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }

        if (BibiscoExeRegex().IsMatch(meta.ExecutableName))
        {
            return true;
        }

        return string.Equals(meta.ProductName, "bibisco", StringComparison.OrdinalIgnoreCase);
    }

    internal static ActiveAppActivity ResolveActivity(
        int pid,
        BibiscoDomSnapshot? dom,
        BibiscoProjectData? project,
        ref string? cachedPageName)
    {
        string? route = dom?.RoutePath;

        // Routes outside of an open project
        if (IsNonProjectRoute(route) || project is null)
        {
            cachedPageName = null;
            return new ActiveAppActivity(
                App: AppKind.Bibisco,
                ProcessId: pid,
                IsEditingItem: false,
                PrimaryItem: null,
                SecondaryContext: "Selecting a project");
        }

        string? resolvedPage = ResolvePageName(route, dom?.PageHeading, project);
        if (!string.IsNullOrWhiteSpace(resolvedPage))
        {
            cachedPageName = resolvedPage;
        }

        string finalPage = cachedPageName ?? "Project Overview";

        return new ActiveAppActivity(
            App: AppKind.Bibisco,
            ProcessId: pid,
            IsEditingItem: true,
            PrimaryItem: finalPage,
            SecondaryContext: project.ProjectName);
    }

    internal static bool IsNonProjectRoute(string? route)
    {
        if (string.IsNullOrWhiteSpace(route))
        {
            return false;
        }

        string clean = route.Trim('/');
        return clean is "start"
            or "openproject"
            or "createproject"
            or "importproject"
            or "settings"
            or "info"
            or "license"
            or "loading"
            or "welcome";
    }

    internal static string? ResolvePageName(string? route, string? domHeading, BibiscoProjectData project)
    {
        if (!string.IsNullOrWhiteSpace(route))
        {
            string[] segs = route.Trim('/').Split('/', StringSplitOptions.RemoveEmptyEntries);

            // Scene inside chapter or timeline: /chapters/:cid/scenes/:sid/... or /timeline/chapters/:cid/scenes/:sid/...
            int chaptersIdx = Array.FindIndex(segs, s => string.Equals(s, "chapters", StringComparison.OrdinalIgnoreCase));
            if (chaptersIdx >= 0 && chaptersIdx + 1 < segs.Length)
            {
                if (string.Equals(segs[chaptersIdx + 1], "read", StringComparison.OrdinalIgnoreCase) &&
                    chaptersIdx + 2 < segs.Length &&
                    int.TryParse(segs[chaptersIdx + 2], out int readCid) &&
                    project.Chapters.TryGetValue(readCid, out string? readChapTitle))
                {
                    return readChapTitle;
                }

                if (string.Equals(segs[chaptersIdx + 1], "outline", StringComparison.OrdinalIgnoreCase))
                {
                    return NonEmptyOr(domHeading, "Chapters Outline");
                }

                if (int.TryParse(segs[chaptersIdx + 1], out int cid))
                {
                    int scenesIdx = Array.FindIndex(segs, chaptersIdx + 2, s => string.Equals(s, "scenes", StringComparison.OrdinalIgnoreCase));
                    if (scenesIdx >= 0 && scenesIdx + 1 < segs.Length && int.TryParse(segs[scenesIdx + 1], out int sid))
                    {
                        if (project.Scenes.TryGetValue(sid, out string? sceneName))
                        {
                            return project.Chapters.TryGetValue(cid, out string? parentChap)
                                ? $"{parentChap} â€” {sceneName}"
                                : sceneName;
                        }
                    }

                    if (chaptersIdx + 3 < segs.Length &&
                        string.Equals(segs[chaptersIdx + 2], "chapterinfos", StringComparison.OrdinalIgnoreCase))
                    {
                        string infoType = FormatIdentifier(segs[chaptersIdx + 3]);
                        return project.Chapters.TryGetValue(cid, out string? chapName)
                            ? $"{chapName} ({infoType})"
                            : infoType;
                    }

                    if (project.Chapters.TryGetValue(cid, out string? chapterTitle))
                    {
                        return chapterTitle;
                    }
                }
            }

            if (segs.Length >= 2 && int.TryParse(segs[1], out int itemId))
            {
                string? entityName = segs[0].ToLowerInvariant() switch
                {
                    "maincharacters" => project.MainCharacters.GetValueOrDefault(itemId),
                    "secondarycharacters" => project.SecondaryCharacters.GetValueOrDefault(itemId),
                    "locations" => project.Locations.GetValueOrDefault(itemId),
                    "objects" => project.Objects.GetValueOrDefault(itemId),
                    "strands" => project.Strands.GetValueOrDefault(itemId),
                    "notes" => project.Notes.GetValueOrDefault(itemId),
                    "groups" => project.Groups.GetValueOrDefault(itemId),
                    "mindmaps" or "relations" => project.MindMaps.GetValueOrDefault(itemId),
                    "bookmatter" => project.BookMatter.GetValueOrDefault(itemId),
                    _ => null,
                };

                if (!string.IsNullOrWhiteSpace(entityName))
                {
                    return entityName;
                }
            }

            if (segs.Length >= 2 && string.Equals(segs[0], "architectureitems", StringComparison.OrdinalIgnoreCase))
            {
                return NonEmptyOr(domHeading, segs[1].ToLowerInvariant() switch
                {
                    "premise" => "Premise",
                    "fabula" => "Fabula",
                    "setting" => "Setting",
                    "globalnotes" => "Global Notes",
                    _ => FormatIdentifier(segs[1]),
                });
            }

            if (segs.Length >= 1)
            {
                string top = segs[0].ToLowerInvariant();
                if (top is "projecthome" or "projectwelcome" or "project")
                {
                    return "Project Overview";
                }

                if (!string.IsNullOrWhiteSpace(domHeading))
                {
                    return domHeading;
                }

                return top switch
                {
                    "architecture" => "Architecture",
                    "chapters" => "Chapters",
                    "characters" => "Characters",
                    "locations" => "Locations",
                    "objects" => "Objects",
                    "groups" => "Groups",
                    "notes" => "Notes",
                    "mindmaps" or "relations" => "Mind Maps",
                    "timeline" => "Timeline",
                    "analysis" => "Analysis",
                    "search" => "Search",
                    var exp when exp.StartsWith("export", StringComparison.Ordinal) => "Export",
                    "bookmatter" => "Book Matter",
                    "guides" => "Guides",
                    "academy" => "Academy",
                    _ => FormatIdentifier(top),
                };
            }
        }

        if (!string.IsNullOrWhiteSpace(domHeading))
        {
            return string.Equals(domHeading, project.ProjectName, StringComparison.OrdinalIgnoreCase)
                ? "Project Overview"
                : domHeading;
        }

        return null;
    }

    private static string NonEmptyOr(string? candidate, string fallback) =>
        !string.IsNullOrWhiteSpace(candidate) ? candidate.Trim() : fallback;

    private static string FormatIdentifier(string raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
        {
            return "Page";
        }

        return char.ToUpperInvariant(raw[0]) + raw[1..];
    }

    public void Dispose()
    {
        _uiaReader.Dispose();
    }
}

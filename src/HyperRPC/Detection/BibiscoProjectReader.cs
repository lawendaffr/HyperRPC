using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace HyperRPC.Detection;

internal sealed class BibiscoProjectData
{
    public required string ProjectId { get; init; }
    public required string ProjectName { get; init; }
    public Dictionary<int, string> Chapters { get; } = [];
    public Dictionary<int, string> Scenes { get; } = [];
    public Dictionary<int, string> MainCharacters { get; } = [];
    public Dictionary<int, string> SecondaryCharacters { get; } = [];
    public Dictionary<int, string> Locations { get; } = [];
    public Dictionary<int, string> Objects { get; } = [];
    public Dictionary<int, string> Strands { get; } = [];
    public Dictionary<int, string> Notes { get; } = [];
    public Dictionary<int, string> Groups { get; } = [];
    public Dictionary<int, string> MindMaps { get; } = [];
    public Dictionary<int, string> BookMatter { get; } = [];
}

/// <summary>
/// Reads Bibisco's active session log and LokiJS project JSON files using non-locking FileShare.ReadWrite
/// and timestamp caching so zero disk I/O occurs when files have not changed.
/// </summary>
internal sealed partial class BibiscoProjectReader
{
    private readonly string _bibiscoAppDataDir;

    private DateTime _cachedBibiscoJsonMtime;
    private string? _cachedProjectsDirectory;
    private Dictionary<string, string> _cachedProjectNamesById = new(StringComparer.OrdinalIgnoreCase);

    private long _cachedLogLength = -1;
    private DateTime _cachedLogMtime;
    private string? _cachedActiveProjectId;
    private string? _cachedActiveDbPath;
    private string? _cachedLogProjectTitle;

    private string? _cachedProjectDbFile;
    private DateTime _cachedProjectDbMtime;
    private BibiscoProjectData? _cachedProjectData;

    public BibiscoProjectReader(string? bibiscoAppDataDir = null)
    {
        _bibiscoAppDataDir = bibiscoAppDataDir ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "bibisco");
    }

    [GeneratedRegex(@"Loaded project:\s*(?<id>[^\s/\\]+)\s*-\s*title:\s*(?<title>.+?)\s*-\s*Firebase project id:", RegexOptions.CultureInvariant)]
    private static partial Regex LoadedProjectRegex();

    [GeneratedRegex(@"Database\s+(?<path>.+?[/\\](?<id>[^\s/\\]+)\.json)\s+(?:loaded|created)!", RegexOptions.CultureInvariant)]
    private static partial Regex DatabaseLoadedOrCreatedRegex();

    [GeneratedRegex(@"Open project\s+(?<id>[^\s/\\]+)", RegexOptions.CultureInvariant)]
    private static partial Regex OpenProjectRegex();

    public BibiscoProjectData? TryGetActiveProject()
    {
        RefreshGlobalBibiscoJsonIfNeeded();
        RefreshActiveProjectFromLogIfNeeded();

        if (string.IsNullOrWhiteSpace(_cachedActiveProjectId))
        {
            return null;
        }

        string? dbFile = _cachedActiveDbPath;
        if ((string.IsNullOrWhiteSpace(dbFile) || !File.Exists(dbFile)) &&
            !string.IsNullOrWhiteSpace(_cachedProjectsDirectory))
        {
            dbFile = Path.Combine(_cachedProjectsDirectory, _cachedActiveProjectId, $"{_cachedActiveProjectId}.json");
        }

        if (!string.IsNullOrWhiteSpace(dbFile) && File.Exists(dbFile))
        {
            BibiscoProjectData? parsed = LoadProjectDatabaseIfChanged(dbFile, _cachedActiveProjectId);
            if (parsed is not null)
            {
                return parsed;
            }
        }

        string fallbackName = _cachedLogProjectTitle
            ?? (_cachedProjectNamesById.TryGetValue(_cachedActiveProjectId, out string? n) ? n : _cachedActiveProjectId);

        return new BibiscoProjectData
        {
            ProjectId = _cachedActiveProjectId,
            ProjectName = fallbackName,
        };
    }

    /// <summary>
    /// Parses a Bibisco session log segment (after the latest Electron startup marker) to find
    /// whether a project is currently open or closed. Exposed internally for unit tests.
    /// </summary>
    internal static (string? ProjectId, string? DbPath, string? Title) ParseLogForActiveProject(string logContent)
    {
        if (string.IsNullOrWhiteSpace(logContent))
        {
            return (null, null, null);
        }

        // Restrict scan to the latest Bibisco process launch
        int lastStartup = logContent.LastIndexOf("*** Electron version:", StringComparison.Ordinal);
        ReadOnlySpan<char> relevant = lastStartup >= 0 ? logContent.AsSpan(lastStartup) : logContent.AsSpan();

        string? activeId = null;
        string? dbPath = null;
        string? title = null;

        foreach (ReadOnlySpan<char> rawLine in relevant.EnumerateLines())
        {
            if (rawLine.IsEmpty)
            {
                continue;
            }

            if (rawLine.Contains("ProjectService: close project", StringComparison.Ordinal))
            {
                activeId = null;
                dbPath = null;
                title = null;
                continue;
            }

            string line = rawLine.ToString();

            Match loadedMatch = LoadedProjectRegex().Match(line);
            if (loadedMatch.Success)
            {
                activeId = loadedMatch.Groups["id"].Value.Trim();
                title = loadedMatch.Groups["title"].Value.Trim();
                continue;
            }

            Match dbMatch = DatabaseLoadedOrCreatedRegex().Match(line);
            if (dbMatch.Success)
            {
                // Note: background sync checks call read() too, but during normal usage or project creation
                // Database <path>\<id>.json created! / loaded! gives us the exact path on disk.
                string candidateId = dbMatch.Groups["id"].Value.Trim();
                string candidatePath = dbMatch.Groups["path"].Value.Trim();
                if (activeId is null || string.Equals(activeId, candidateId, StringComparison.OrdinalIgnoreCase))
                {
                    activeId = candidateId;
                    dbPath = candidatePath;
                }

                continue;
            }

            Match openMatch = OpenProjectRegex().Match(line);
            if (openMatch.Success)
            {
                activeId = openMatch.Groups["id"].Value.Trim();
            }
        }

        return (activeId, dbPath, title);
    }

    internal static BibiscoProjectData? ParseProjectJson(string json, string fallbackId)
    {
        using JsonDocument doc = JsonDocument.Parse(json);
        if (!doc.RootElement.TryGetProperty("collections", out JsonElement collections) ||
            collections.ValueKind != JsonValueKind.Array)
        {
            return null;
        }

        string projectId = fallbackId;
        string projectName = string.Empty;

        // First pass: extract project collection metadata
        foreach (JsonElement col in collections.EnumerateArray())
        {
            string? colName = col.TryGetProperty("name", out JsonElement nEl) ? nEl.GetString() : null;
            if (!string.Equals(colName, "project", StringComparison.Ordinal))
            {
                continue;
            }

            if (col.TryGetProperty("data", out JsonElement dataArr) &&
                dataArr.ValueKind == JsonValueKind.Array &&
                dataArr.GetArrayLength() > 0)
            {
                JsonElement info = dataArr[0];
                if (info.TryGetProperty("id", out JsonElement idEl) && idEl.GetString() is { Length: > 0 } pid)
                {
                    projectId = pid;
                }

                if (info.TryGetProperty("name", out JsonElement nameEl) && nameEl.GetString() is { Length: > 0 } pname)
                {
                    projectName = pname.Trim();
                }
            }

            break;
        }

        if (string.IsNullOrWhiteSpace(projectName))
        {
            return null;
        }

        BibiscoProjectData result = new()
        {
            ProjectId = projectId,
            ProjectName = projectName,
        };

        // Second pass: index named entities by $loki id for instant route -> page title lookup
        foreach (JsonElement col in collections.EnumerateArray())
        {
            string? colName = col.TryGetProperty("name", out JsonElement nEl) ? nEl.GetString() : null;
            if (string.IsNullOrEmpty(colName) ||
                !col.TryGetProperty("data", out JsonElement dataArr) ||
                dataArr.ValueKind != JsonValueKind.Array)
            {
                continue;
            }

            switch (colName)
            {
                case "chapters":
                    PopulateNamedItems(dataArr, result.Chapters, "title", fallbackPrefix: "Chapter");
                    break;
                case "scenes":
                    PopulateNamedItems(dataArr, result.Scenes, "title", fallbackPrefix: "Scene");
                    break;
                case "maincharacters":
                    PopulateNamedItems(dataArr, result.MainCharacters, "name");
                    break;
                case "secondarycharacters":
                    PopulateNamedItems(dataArr, result.SecondaryCharacters, "name");
                    break;
                case "locations":
                    PopulateLocations(dataArr, result.Locations);
                    break;
                case "objects":
                    PopulateNamedItems(dataArr, result.Objects, "name");
                    break;
                case "strands":
                    PopulateNamedItems(dataArr, result.Strands, "name");
                    break;
                case "notes":
                    PopulateNamedItems(dataArr, result.Notes, "name", secondaryField: "title");
                    break;
                case "groups":
                    PopulateNamedItems(dataArr, result.Groups, "name");
                    break;
                case "mindmaps":
                    PopulateNamedItems(dataArr, result.MindMaps, "name");
                    break;
                case "bookmatter":
                    PopulateNamedItems(dataArr, result.BookMatter, "title", secondaryField: "name");
                    break;
            }
        }

        return result;
    }

    private static void PopulateNamedItems(
        JsonElement dataArr,
        Dictionary<int, string> target,
        string primaryField,
        string? secondaryField = null,
        string? fallbackPrefix = null)
    {
        foreach (JsonElement item in dataArr.EnumerateArray())
        {
            if (!item.TryGetProperty("$loki", out JsonElement lokiEl) || !lokiEl.TryGetInt32(out int id))
            {
                continue;
            }

            string? label = null;
            if (item.TryGetProperty(primaryField, out JsonElement pEl) && pEl.ValueKind == JsonValueKind.String)
            {
                label = pEl.GetString()?.Trim();
            }

            if (string.IsNullOrWhiteSpace(label) &&
                secondaryField is not null &&
                item.TryGetProperty(secondaryField, out JsonElement sEl) &&
                sEl.ValueKind == JsonValueKind.String)
            {
                label = sEl.GetString()?.Trim();
            }

            if (string.IsNullOrWhiteSpace(label) && fallbackPrefix is not null)
            {
                int pos = item.TryGetProperty("position", out JsonElement posEl) && posEl.TryGetInt32(out int p)
                    ? p
                    : id;
                label = $"{fallbackPrefix} #{pos}";
            }

            if (!string.IsNullOrWhiteSpace(label))
            {
                target[id] = label;
            }
        }
    }

    private static void PopulateLocations(JsonElement dataArr, Dictionary<int, string> target)
    {
        foreach (JsonElement item in dataArr.EnumerateArray())
        {
            if (!item.TryGetProperty("$loki", out JsonElement lokiEl) || !lokiEl.TryGetInt32(out int id))
            {
                continue;
            }

            string? loc = item.TryGetProperty("location", out JsonElement lEl) ? lEl.GetString()?.Trim() : null;
            string? city = item.TryGetProperty("city", out JsonElement cEl) ? cEl.GetString()?.Trim() : null;
            string? name = item.TryGetProperty("name", out JsonElement nEl) ? nEl.GetString()?.Trim() : null;

            string combined = !string.IsNullOrWhiteSpace(loc) && !string.IsNullOrWhiteSpace(city)
                ? $"{loc} ({city})"
                : (loc ?? name ?? city ?? string.Empty);

            if (!string.IsNullOrWhiteSpace(combined))
            {
                target[id] = combined;
            }
        }
    }

    private void RefreshGlobalBibiscoJsonIfNeeded()
    {
        string bibiscoJsonPath = Path.Combine(_bibiscoAppDataDir, "bibisco.json");
        if (!File.Exists(bibiscoJsonPath))
        {
            return;
        }

        try
        {
            DateTime mtime = File.GetLastWriteTimeUtc(bibiscoJsonPath);
            if (mtime == _cachedBibiscoJsonMtime && _cachedProjectsDirectory is not null)
            {
                return;
            }

            string content = ReadSharedText(bibiscoJsonPath);
            using JsonDocument doc = JsonDocument.Parse(content);
            if (!doc.RootElement.TryGetProperty("collections", out JsonElement collections) ||
                collections.ValueKind != JsonValueKind.Array)
            {
                return;
            }

            Dictionary<string, string> projectMap = new(StringComparer.OrdinalIgnoreCase);
            string? projectsDir = null;

            foreach (JsonElement col in collections.EnumerateArray())
            {
                string? colName = col.TryGetProperty("name", out JsonElement nEl) ? nEl.GetString() : null;
                if (!col.TryGetProperty("data", out JsonElement dataArr) || dataArr.ValueKind != JsonValueKind.Array)
                {
                    continue;
                }

                if (string.Equals(colName, "properties", StringComparison.Ordinal))
                {
                    foreach (JsonElement prop in dataArr.EnumerateArray())
                    {
                        string? pName = prop.TryGetProperty("name", out JsonElement pn) ? pn.GetString() : null;
                        if (string.Equals(pName, "projectsDirectory", StringComparison.Ordinal) &&
                            prop.TryGetProperty("value", out JsonElement pv))
                        {
                            projectsDir = pv.GetString();
                        }
                    }
                }
                else if (string.Equals(colName, "projects", StringComparison.Ordinal))
                {
                    foreach (JsonElement proj in dataArr.EnumerateArray())
                    {
                        string? pid = proj.TryGetProperty("id", out JsonElement idEl) ? idEl.GetString() : null;
                        string? pname = proj.TryGetProperty("name", out JsonElement nmEl) ? nmEl.GetString() : null;
                        if (!string.IsNullOrWhiteSpace(pid) && !string.IsNullOrWhiteSpace(pname))
                        {
                            projectMap[pid] = pname.Trim();
                        }
                    }
                }
            }

            _cachedProjectsDirectory = projectsDir;
            _cachedProjectNamesById = projectMap;
            _cachedBibiscoJsonMtime = mtime;
        }
        catch
        {
            // Ignore transient write partial reads
        }
    }

    private void RefreshActiveProjectFromLogIfNeeded()
    {
        string logPath = Path.Combine(_bibiscoAppDataDir, "logs", "bibisco.log");
        if (!File.Exists(logPath))
        {
            return;
        }

        try
        {
            FileInfo fi = new(logPath);
            if (fi.Length == _cachedLogLength && fi.LastWriteTimeUtc == _cachedLogMtime)
            {
                return;
            }

            // Read up to last 256 KB from bibisco.log without locking the file
            using FileStream fs = new(logPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            const int maxTailBytes = 256 * 1024;
            if (fs.Length > maxTailBytes)
            {
                fs.Seek(-maxTailBytes, SeekOrigin.End);
            }

            using StreamReader reader = new(fs, Encoding.UTF8, detectEncodingFromByteOrderMarks: true);
            string tailText = reader.ReadToEnd();

            (string? activeId, string? dbPath, string? title) = ParseLogForActiveProject(tailText);
            _cachedActiveProjectId = activeId;
            _cachedActiveDbPath = dbPath;
            _cachedLogProjectTitle = title;
            _cachedLogLength = fi.Length;
            _cachedLogMtime = fi.LastWriteTimeUtc;
        }
        catch
        {
            // Safe fallback to cached values
        }
    }

    private BibiscoProjectData? LoadProjectDatabaseIfChanged(string dbFilePath, string fallbackProjectId)
    {
        try
        {
            DateTime mtime = File.GetLastWriteTimeUtc(dbFilePath);
            if (_cachedProjectData is not null &&
                string.Equals(_cachedProjectDbFile, dbFilePath, StringComparison.OrdinalIgnoreCase) &&
                mtime == _cachedProjectDbMtime)
            {
                return _cachedProjectData;
            }

            string json = ReadSharedText(dbFilePath);
            BibiscoProjectData? parsed = ParseProjectJson(json, fallbackProjectId);
            if (parsed is not null)
            {
                _cachedProjectDbFile = dbFilePath;
                _cachedProjectDbMtime = mtime;
                _cachedProjectData = parsed;
            }

            return parsed ?? _cachedProjectData;
        }
        catch
        {
            return _cachedProjectData;
        }
    }

    private static string ReadSharedText(string path)
    {
        using FileStream fs = new(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        using StreamReader sr = new(fs, Encoding.UTF8, detectEncodingFromByteOrderMarks: true);
        return sr.ReadToEnd();
    }
}

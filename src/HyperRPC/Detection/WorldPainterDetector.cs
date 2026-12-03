namespace HyperRPC.Detection;

/// <summary>
/// Version-independent detector for WorldPainter (native install4j launcher or direct javaw.exe).
/// Parses the exact JFrame title produced by org.pepsoft.worldpainter.App.setTitle.
/// </summary>
public sealed class WorldPainterDetector : IAppDetector
{
    public AppKind Kind => AppKind.WorldPainter;

    public ActiveAppActivity? Detect(SystemWindowSnapshot snapshot)
    {
        foreach (GuiProcessEntry entry in snapshot.Processes)
        {
            bool isKnownLauncher = IsWorldPainterProcess(entry.Metadata);
            bool isJavaHost = IsJavaProcess(entry.Metadata);
            if (!isKnownLauncher && !isJavaHost)
            {
                continue;
            }

            // Prioritize main Swing JFrame (SunAwtFrame) over modal dialogs (SunAwtDialog)
            IEnumerable<TopLevelWindowInfo> orderedWindows = entry.Windows
                .OrderByDescending(w => string.Equals(w.ClassName, "SunAwtFrame", StringComparison.Ordinal));

            ActiveAppActivity? idleCandidate = null;

            foreach (TopLevelWindowInfo window in orderedWindows)
            {
                (bool isWpTitle, string? mapName, string? dimensionName) = TryParseWindowTitle(window.Title);
                if (!isWpTitle)
                {
                    continue;
                }

                if (!string.IsNullOrWhiteSpace(mapName))
                {
                    return new ActiveAppActivity(
                        App: AppKind.WorldPainter,
                        ProcessId: entry.Metadata.ProcessId,
                        IsEditingItem: true,
                        PrimaryItem: mapName,
                        SecondaryContext: dimensionName);
                }

                idleCandidate ??= new ActiveAppActivity(
                    App: AppKind.WorldPainter,
                    ProcessId: entry.Metadata.ProcessId,
                    IsEditingItem: false,
                    PrimaryItem: null,
                    SecondaryContext: "Main Window");
            }

            if (idleCandidate is not null)
            {
                return idleCandidate;
            }
        }

        return null;
    }

    internal static bool IsWorldPainterProcess(ProcessMetadata meta)
    {
        if (meta.ExecutableName.Contains("uninstall", StringComparison.OrdinalIgnoreCase) ||
            meta.ExecutableName.Contains("update_", StringComparison.OrdinalIgnoreCase) ||
            meta.ExecutableName.StartsWith("wpscript", StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }

        return meta.ExecutableName.StartsWith("worldpainter", StringComparison.OrdinalIgnoreCase) ||
               meta.ProductName.Contains("worldpainter", StringComparison.OrdinalIgnoreCase) ||
               (meta.CompanyName.Contains("pepsoft", StringComparison.OrdinalIgnoreCase) &&
                meta.OriginalFilename.Contains("worldpainter", StringComparison.OrdinalIgnoreCase));
    }

    private static bool IsJavaProcess(ProcessMetadata meta) =>
        string.Equals(meta.ExecutableName, "javaw.exe", StringComparison.OrdinalIgnoreCase) ||
        string.Equals(meta.ExecutableName, "java.exe", StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// Parses WorldPainter JFrame window titles across versions:
    /// - 2.x: "WorldPainter - {worldName} - {dimensionName}" (+ optional " [SNAPSHOT]" / " [SAFE MODE]")
    /// - 1.x: "WorldPainter - {worldName}"
    /// - Idle: "WorldPainter"
    /// </summary>
    internal static (bool IsWorldPainterTitle, string? MapName, string? DimensionName) TryParseWindowTitle(string? rawTitle)
    {
        if (string.IsNullOrWhiteSpace(rawTitle))
        {
            return (false, null, null);
        }

        ReadOnlySpan<char> span = rawTitle.AsSpan().Trim();
        if (!span.StartsWith("WorldPainter", StringComparison.OrdinalIgnoreCase))
        {
            return (false, null, null);
        }

        // Strip trailing mode badges appended by org.pepsoft.worldpainter.App.setTitle
        bool strippedBadge;
        do
        {
            strippedBadge = false;
            if (span.EndsWith("[SAFE MODE]", StringComparison.OrdinalIgnoreCase))
            {
                span = span[..^11].TrimEnd();
                strippedBadge = true;
            }
            else if (span.EndsWith("[SNAPSHOT]", StringComparison.OrdinalIgnoreCase))
            {
                span = span[..^10].TrimEnd();
                strippedBadge = true;
            }
            else if (span.EndsWith("[*]", StringComparison.Ordinal))
            {
                span = span[..^3].TrimEnd();
                strippedBadge = true;
            }
            else if (span.EndsWith(" *", StringComparison.Ordinal))
            {
                span = span[..^2].TrimEnd();
                strippedBadge = true;
            }
        }
        while (strippedBadge);

        if (span.Equals("WorldPainter", StringComparison.OrdinalIgnoreCase))
        {
            return (true, null, null);
        }

        ReadOnlySpan<char> afterApp = span["WorldPainter".Length..].TrimStart();
        if (afterApp.IsEmpty || afterApp[0] != '-')
        {
            return (false, null, null);
        }

        ReadOnlySpan<char> remainder = afterApp[1..].Trim();
        if (remainder.IsEmpty)
        {
            return (true, null, null);
        }

        string mapPart;
        string? dimensionPart = null;

        int lastSep = remainder.LastIndexOf(" - ", StringComparison.Ordinal);
        if (lastSep > 0)
        {
            mapPart = remainder[..lastSep].Trim().ToString();
            dimensionPart = remainder[(lastSep + 3)..].Trim().ToString();
            if (dimensionPart.Length == 0)
            {
                dimensionPart = null;
            }
        }
        else
        {
            mapPart = remainder.ToString();
        }

        if (mapPart.EndsWith(".world", StringComparison.OrdinalIgnoreCase) && mapPart.Length > 6)
        {
            mapPart = mapPart[..^6].Trim();
        }

        return string.IsNullOrWhiteSpace(mapPart)
            ? (true, null, null)
            : (true, mapPart, dimensionPart);
    }
}

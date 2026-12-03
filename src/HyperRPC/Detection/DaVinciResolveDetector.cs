using System.Text.RegularExpressions;

namespace HyperRPC.Detection;

/// <summary>
/// Version-independent detector for Blackmagic Design DaVinci Resolve (Free & Studio, all versions).
/// </summary>
public sealed partial class DaVinciResolveDetector : IAppDetector
{
    public AppKind Kind => AppKind.DaVinciResolve;

    [GeneratedRegex(
        @"^DaVinci\s+Resolve(?:\s+Studio)?(?:\s+by\s+Blackmagic\s+Design)?\s+-\s+(.+?)$",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex ResolveProjectTitleRegex();

    public ActiveAppActivity? Detect(SystemWindowSnapshot snapshot)
    {
        foreach (GuiProcessEntry entry in snapshot.Processes)
        {
            if (!IsResolveProcess(entry.Metadata))
            {
                continue;
            }

            ActiveAppActivity? bestIdle = null;

            foreach (TopLevelWindowInfo window in entry.Windows)
            {
                (bool matchedWindow, string? projectName) = TryParseWindowTitle(window.Title);
                if (!matchedWindow)
                {
                    continue;
                }

                if (!string.IsNullOrWhiteSpace(projectName))
                {
                    return new ActiveAppActivity(
                        App: AppKind.DaVinciResolve,
                        ProcessId: entry.Metadata.ProcessId,
                        IsEditingItem: true,
                        PrimaryItem: projectName);
                }

                bestIdle ??= new ActiveAppActivity(
                    App: AppKind.DaVinciResolve,
                    ProcessId: entry.Metadata.ProcessId,
                    IsEditingItem: false,
                    PrimaryItem: null,
                    SecondaryContext: "In Project Manager");
            }

            if (bestIdle is not null)
            {
                return bestIdle;
            }
        }

        return null;
    }

    internal static bool IsResolveProcess(ProcessMetadata meta)
    {
        if (string.Equals(meta.ExecutableName, "Resolve.exe", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(meta.OriginalFilename, "Resolve.exe", StringComparison.OrdinalIgnoreCase))
        {
            return true;
        }

        // Handle custom-renamed binaries via FileVersionInfo metadata, excluding helper tools
        if (meta.ProductName.StartsWith("DaVinci Resolve", StringComparison.OrdinalIgnoreCase) &&
            !meta.ExecutableName.Contains("Welcome", StringComparison.OrdinalIgnoreCase) &&
            !meta.ExecutableName.Contains("Panel", StringComparison.OrdinalIgnoreCase) &&
            !meta.ExecutableName.Contains("Crash", StringComparison.OrdinalIgnoreCase) &&
            !meta.ExecutableName.Contains("Installer", StringComparison.OrdinalIgnoreCase))
        {
            return true;
        }

        return false;
    }

    /// <summary>
    /// Parses a DaVinci Resolve top-level window title.
    /// Returns (MatchedWindow: true, ProjectName: non-null) when editing a project,
    /// or (MatchedWindow: true, ProjectName: null) when in Project Manager / splash.
    /// </summary>
    internal static (bool MatchedWindow, string? ProjectName) TryParseWindowTitle(string? rawTitle)
    {
        if (string.IsNullOrWhiteSpace(rawTitle))
        {
            return (false, null);
        }

        string title = rawTitle.Trim();

        Match match = ResolveProjectTitleRegex().Match(title);
        if (match.Success)
        {
            string project = CleanProjectName(match.Groups[1].Value);
            if (!string.IsNullOrWhiteSpace(project) &&
                !string.Equals(project, "Project Manager", StringComparison.OrdinalIgnoreCase))
            {
                return (true, project);
            }

            return (true, null);
        }

        if (string.Equals(title, "Project Manager", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(title, "DaVinci Resolve", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(title, "DaVinci Resolve Studio", StringComparison.OrdinalIgnoreCase))
        {
            return (true, null);
        }

        return (false, null);
    }

    private static string CleanProjectName(string value)
    {
        ReadOnlySpan<char> span = value.AsSpan().Trim();
        if (span.EndsWith(" [*]", StringComparison.Ordinal))
        {
            span = span[..^4].TrimEnd();
        }
        else if (span.EndsWith(" *", StringComparison.Ordinal))
        {
            span = span[..^2].TrimEnd();
        }
        else if (span.EndsWith("[Edited]", StringComparison.OrdinalIgnoreCase))
        {
            span = span[..^8].TrimEnd();
        }

        return span.ToString();
    }
}


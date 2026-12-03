using System.Diagnostics;
using HyperRPC.Native;

namespace HyperRPC.Detection;

public sealed record TopLevelWindowInfo(
    nint Handle,
    int ProcessId,
    string Title,
    string ClassName);

public sealed record ProcessMetadata(
    int ProcessId,
    long CreationFileTime,
    string ExecutablePath,
    string ExecutableName,
    string ProductName,
    string CompanyName,
    string OriginalFilename);

public sealed record GuiProcessEntry(
    ProcessMetadata Metadata,
    IReadOnlyList<TopLevelWindowInfo> Windows);

public sealed class SystemWindowSnapshot
{
    public required int ForegroundProcessId { get; init; }
    public required IReadOnlyList<GuiProcessEntry> Processes { get; init; }
}

/// <summary>
/// Captures visible top-level windows and caches FileVersionInfo metadata per (PID, CreationTime)
/// so polling allocates practically nothing and adapts to any installed application version or path.
/// </summary>
public sealed class ProcessSnapshotService
{
    private readonly Dictionary<(int Pid, long CreationTime), ProcessMetadata> _metadataCache = new();

    public SystemWindowSnapshot Capture()
    {
        List<TopLevelWindowInfo> windows = [];
        Win32Native.EnumWindows((hWnd, _) =>
        {
            if (!Win32Native.IsWindowVisible(hWnd))
            {
                return true;
            }

            Win32Native.GetWindowThreadProcessId(hWnd, out uint pid);
            if (pid == 0)
            {
                return true;
            }

            string title = Win32Native.GetWindowTitle(hWnd);
            string className = Win32Native.GetWindowClassName(hWnd);
            if (title.Length == 0 && className.Length == 0)
            {
                return true;
            }

            windows.Add(new TopLevelWindowInfo(hWnd, (int)pid, title, className));
            return true;
        }, 0);

        int foregroundPid = 0;
        nint fgHwnd = Win32Native.GetForegroundWindow();
        if (fgHwnd != 0)
        {
            Win32Native.GetWindowThreadProcessId(fgHwnd, out uint fgPidRaw);
            foregroundPid = (int)fgPidRaw;
        }

        Dictionary<int, List<TopLevelWindowInfo>> byPid = new();
        foreach (TopLevelWindowInfo win in windows)
        {
            if (!byPid.TryGetValue(win.ProcessId, out List<TopLevelWindowInfo>? list))
            {
                list = [];
                byPid[win.ProcessId] = list;
            }

            list.Add(win);
        }

        List<GuiProcessEntry> entries = new(byPid.Count);
        HashSet<(int Pid, long CreationTime)> activeKeys = new();
        Dictionary<int, string>? fallbackExeNames = null;

        foreach ((int pid, List<TopLevelWindowInfo> procWindows) in byPid)
        {
            ProcessMetadata? meta = ResolveProcessMetadata(pid, ref fallbackExeNames);
            if (meta is null)
            {
                continue;
            }

            activeKeys.Add((meta.ProcessId, meta.CreationFileTime));
            entries.Add(new GuiProcessEntry(meta, procWindows));
        }

        // Prune exited processes from metadata cache
        if (_metadataCache.Count > activeKeys.Count + 32)
        {
            List<(int Pid, long CreationTime)> stale = [];
            foreach ((int Pid, long CreationTime) key in _metadataCache.Keys)
            {
                if (!activeKeys.Contains(key))
                {
                    stale.Add(key);
                }
            }

            foreach ((int Pid, long CreationTime) key in stale)
            {
                _metadataCache.Remove(key);
            }
        }

        return new SystemWindowSnapshot
        {
            ForegroundProcessId = foregroundPid,
            Processes = entries,
        };
    }

    private ProcessMetadata? ResolveProcessMetadata(int pid, ref Dictionary<int, string>? fallbackExeNames)
    {
        (string? exePath, long creationTime) = Win32Native.TryQueryProcessIdentity((uint)pid);
        if (string.IsNullOrEmpty(exePath))
        {
            // Fallback for elevated/protected processes using Toolhelp32 snapshot exe name
            fallbackExeNames ??= Win32Native.CaptureProcessExeNames();
            if (!fallbackExeNames.TryGetValue(pid, out string? snapExeName) || string.IsNullOrEmpty(snapExeName))
            {
                return null;
            }

            return new ProcessMetadata(
                ProcessId: pid,
                CreationFileTime: 0,
                ExecutablePath: snapExeName,
                ExecutableName: snapExeName,
                ProductName: string.Empty,
                CompanyName: string.Empty,
                OriginalFilename: snapExeName);
        }

        (int Pid, long CreationTime) cacheKey = (pid, creationTime);
        if (_metadataCache.TryGetValue(cacheKey, out ProcessMetadata? cached))
        {
            return cached;
        }

        string exeName = Path.GetFileName(exePath);
        string productName = string.Empty;
        string companyName = string.Empty;
        string originalFilename = string.Empty;

        try
        {
            FileVersionInfo fvi = FileVersionInfo.GetVersionInfo(exePath);
            productName = fvi.ProductName?.Trim() ?? string.Empty;
            companyName = fvi.CompanyName?.Trim() ?? string.Empty;
            originalFilename = fvi.OriginalFilename?.Trim() ?? string.Empty;
        }
        catch
        {
            // Protected system processes may deny reading version blocks; safe to ignore
        }

        ProcessMetadata created = new(
            ProcessId: pid,
            CreationFileTime: creationTime,
            ExecutablePath: exePath,
            ExecutableName: exeName,
            ProductName: productName,
            CompanyName: companyName,
            OriginalFilename: originalFilename);

        _metadataCache[cacheKey] = created;
        return created;
    }
}

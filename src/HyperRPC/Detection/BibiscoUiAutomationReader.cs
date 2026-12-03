using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using Interop.UIAutomationClient;
using HyperRPC.Native;

namespace HyperRPC.Detection;

internal sealed record BibiscoDomSnapshot(
    string? RoutePath,
    string? PageHeading);

/// <summary>
/// Queries Bibisco's Electron/Chromium renderer via native Windows UI Automation on an isolated STA worker
/// with strict timeouts so UIA calls never block or leak COM handles.
/// </summary>
internal sealed class BibiscoUiAutomationReader : IDisposable
{
    private const int UIA_DocumentControlTypeId = 50030;
    private const int UIA_HeadingControlTypeId = 50034;
    private const int UIA_ValueValuePropertyId = 30045;

    private readonly BlockingCollection<(nint Hwnd, TaskCompletionSource<BibiscoDomSnapshot?> Tcs)> _queue = new(boundedCapacity: 2);
    private readonly Thread _staThread;
    private readonly HashSet<nint> _awakenedRenderers = [];
    private bool _disposed;

    public BibiscoUiAutomationReader()
    {
        _staThread = new Thread(StaWorkerLoop)
        {
            Name = "HyperRPC-BibiscoUIA",
            IsBackground = true,
        };
        _staThread.SetApartmentState(ApartmentState.STA);
        _staThread.Start();
    }

    public BibiscoDomSnapshot? TryQueryWindow(nint mainHwnd)
    {
        if (_disposed || mainHwnd == 0)
        {
            return null;
        }

        EnsureChromiumAccessibilityAwake(mainHwnd);

        TaskCompletionSource<BibiscoDomSnapshot?> tcs = new(TaskCreationOptions.RunContinuationsAsynchronously);
        if (!_queue.TryAdd((mainHwnd, tcs)))
        {
            return null;
        }

        return tcs.Task.Wait(millisecondsTimeout: 450) ? tcs.Task.Result : null;
    }

    private void EnsureChromiumAccessibilityAwake(nint mainHwnd)
    {
        nint renderHwnd = 0;
        Win32Native.EnumChildWindows(mainHwnd, (child, _) =>
        {
            string cls = Win32Native.GetWindowClassName(child);
            if (string.Equals(cls, "Chrome_RenderWidgetHostHWND", StringComparison.Ordinal))
            {
                renderHwnd = child;
                return false;
            }

            return true;
        }, 0);

        nint target = renderHwnd != 0 ? renderHwnd : mainHwnd;
        if (_awakenedRenderers.Add(target))
        {
            Win32Native.SendMessageTimeout(
                target,
                Win32Native.WM_GETOBJECT,
                0,
                Win32Native.OBJID_CLIENT,
                Win32Native.SMTO_ABORTIFHUNG,
                80,
                out _);
        }
    }

    private void StaWorkerLoop()
    {
        CUIAutomation8? uia = null;
        try
        {
            uia = new CUIAutomation8();
            IUIAutomationCondition docCondition = uia.CreatePropertyCondition(
                UIA_PropertyIds.UIA_ControlTypePropertyId,
                UIA_DocumentControlTypeId);
            IUIAutomationCondition headingCondition = uia.CreatePropertyCondition(
                UIA_PropertyIds.UIA_ControlTypePropertyId,
                UIA_HeadingControlTypeId);

            foreach ((nint hwnd, TaskCompletionSource<BibiscoDomSnapshot?> tcs) in _queue.GetConsumingEnumerable())
            {
                try
                {
                    BibiscoDomSnapshot? snap = QueryCore(uia, docCondition, headingCondition, hwnd);
                    tcs.TrySetResult(snap);
                }
                catch
                {
                    tcs.TrySetResult(null);
                }
            }
        }
        catch
        {
            // UIA unavailable on host
        }
        finally
        {
            if (uia is not null && Marshal.IsComObject(uia))
            {
                Marshal.ReleaseComObject(uia);
            }
        }
    }

    private static BibiscoDomSnapshot? QueryCore(
        IUIAutomation uia,
        IUIAutomationCondition docCondition,
        IUIAutomationCondition headingCondition,
        nint mainHwnd)
    {
        IUIAutomationElement? root = null;
        IUIAutomationElement? doc = null;
        IUIAutomationElement? heading = null;

        try
        {
            root = uia.ElementFromHandle(mainHwnd);
            if (root is null)
            {
                return null;
            }

            doc = root.FindFirst(TreeScope.TreeScope_Descendants, docCondition);
            if (doc is null)
            {
                return null;
            }

            string? routePath = null;
            object? rawUrlObj = doc.GetCurrentPropertyValue(UIA_ValueValuePropertyId);
            if (rawUrlObj is string rawUrl && !string.IsNullOrWhiteSpace(rawUrl))
            {
                routePath = ExtractAngularHashRoute(rawUrl);
            }

            string? headingText = null;
            heading = doc.FindFirst(TreeScope.TreeScope_Descendants, headingCondition);
            if (heading is not null)
            {
                headingText = ExtractCleanHeadingTitle(uia, heading);
            }

            return new BibiscoDomSnapshot(routePath, headingText);
        }
        finally
        {
            ReleaseCom(heading);
            ReleaseCom(doc);
            ReleaseCom(root);
        }
    }

    internal static string? ExtractAngularHashRoute(string url)
    {
        if (string.IsNullOrWhiteSpace(url))
        {
            return null;
        }

        int bangIdx = url.IndexOf("#!", StringComparison.Ordinal);
        if (bangIdx >= 0)
        {
            string route = url[(bangIdx + 2)..];
            int queryIdx = route.IndexOf('?');
            if (queryIdx >= 0)
            {
                route = route[..queryIdx];
            }

            return Uri.UnescapeDataString(route.Trim());
        }

        int hashIdx = url.IndexOf('#');
        if (hashIdx >= 0)
        {
            return Uri.UnescapeDataString(url[(hashIdx + 1)..].Trim());
        }

        return null;
    }

    private static string? ExtractCleanHeadingTitle(IUIAutomation uia, IUIAutomationElement heading)
    {
        // Walk inside <h1> to locate .page-header-title-main (ignoring .page-header-buttonbar counters/switches)
        IUIAutomationTreeWalker walker = uia.RawViewWalker;
        string? foundMain = FindTitleMainRecursive(walker, heading, depth: 0);
        if (!string.IsNullOrWhiteSpace(foundMain))
        {
            return foundMain.Trim();
        }

        string? fullHeading = heading.CurrentName;
        return string.IsNullOrWhiteSpace(fullHeading) ? null : fullHeading.Trim();
    }

    private static string? FindTitleMainRecursive(IUIAutomationTreeWalker walker, IUIAutomationElement parent, int depth)
    {
        if (depth > 5)
        {
            return null;
        }

        IUIAutomationElement? child = walker.GetFirstChildElement(parent);
        while (child is not null)
        {
            try
            {
                string className = child.CurrentClassName ?? string.Empty;
                if (className.Contains("page-header-buttonbar", StringComparison.Ordinal) ||
                    className.Contains("bib-gtag", StringComparison.Ordinal) ||
                    className.Contains("page-header-info", StringComparison.Ordinal))
                {
                    IUIAutomationElement? skippedNext = walker.GetNextSiblingElement(child);
                    ReleaseCom(child);
                    child = skippedNext;
                    continue;
                }

                if (className.Contains("page-header-title-main", StringComparison.Ordinal))
                {
                    string? name = child.CurrentName;
                    if (!string.IsNullOrWhiteSpace(name))
                    {
                        return name;
                    }
                }

                string? nested = FindTitleMainRecursive(walker, child, depth + 1);
                if (!string.IsNullOrWhiteSpace(nested))
                {
                    return nested;
                }

                IUIAutomationElement? next = walker.GetNextSiblingElement(child);
                ReleaseCom(child);
                child = next;
            }
            catch
            {
                ReleaseCom(child);
                break;
            }
        }

        return null;
    }

    private static void ReleaseCom(object? obj)
    {
        if (obj is not null && Marshal.IsComObject(obj))
        {
            Marshal.ReleaseComObject(obj);
        }
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _queue.CompleteAdding();
    }
}

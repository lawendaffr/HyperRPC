namespace HyperRPC.Detection;

/// <summary>
/// Represents the live state extracted from a running creative application.
/// </summary>
public sealed record ActiveAppActivity(
    AppKind App,
    int ProcessId,
    bool IsEditingItem,
    string? PrimaryItem,
    string? SecondaryContext = null);

public interface IAppDetector
{
    AppKind Kind { get; }
    ActiveAppActivity? Detect(SystemWindowSnapshot snapshot);
}


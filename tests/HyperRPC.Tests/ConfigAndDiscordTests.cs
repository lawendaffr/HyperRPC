using HyperRPC.Configuration;
using HyperRPC.Detection;
using HyperRPC.Discord;
using HyperRPC.Services;
using Xunit;

namespace HyperRPC.Tests;

public sealed class ConfigAndDiscordTests
{
    [Fact]
    public void SettingsService_AutoCreatesConfigFileAndPersistsSingleClientId()
    {
        string tempDir = Path.Combine(Path.GetTempPath(), $"hyperrpc_test_{Guid.NewGuid():N}");
        string configPath = Path.Combine(tempDir, "config.json");
        try
        {
            SettingsService service = new(configPath);
            Assert.True(File.Exists(configPath));
            Assert.False(service.CurrentSettings.HasClientId);

            AppSettings updated = service.CurrentSettings;
            updated.DiscordClientId = "1234567890123456789";
            updated.PollingIntervalMs = 5000;
            service.Save(updated);

            SettingsService reloaded = new(configPath);
            Assert.True(reloaded.CurrentSettings.HasClientId);
            Assert.Equal("1234567890123456789", reloaded.CurrentSettings.DiscordClientId);
            Assert.Equal(5000, reloaded.CurrentSettings.PollingIntervalMs);
        }
        finally
        {
            if (Directory.Exists(tempDir))
            {
                Directory.Delete(tempDir, recursive: true);
            }
        }
    }

    [Fact]
    public void FormatActivityText_IncludesAppNameWithRequiredEditingStrings()
    {
        AppSettings settings = new();

        (string resDetails, string? resState) = PresenceOrchestrator.FormatActivityText(
            new ActiveAppActivity(AppKind.DaVinciResolve, 10, true, "Reel 2026"),
            settings);
        Assert.Equal("editing Reel 2026", resDetails);
        Assert.Equal("in DaVinci Resolve", resState);

        (string bibDetails, string? bibState) = PresenceOrchestrator.FormatActivityText(
            new ActiveAppActivity(AppKind.Bibisco, 20, true, "Chapter 4", "Starfall"),
            settings);
        Assert.Equal("editing Chapter 4", bibDetails);
        Assert.Equal("Project: Starfall • bibisco", bibState);

        (string wpDetails, string? wpState) = PresenceOrchestrator.FormatActivityText(
            new ActiveAppActivity(AppKind.WorldPainter, 30, true, "Avalon Archipelago", "Surface"),
            settings);
        Assert.Equal("editing Avalon Archipelago", wpDetails);
        Assert.Equal("in WorldPainter", wpState);
    }

    [Fact]
    public void DiscordIpcFrame_RoundTripsLittleEndianHeaderAndPayload()
    {
        byte[] json = "{\"v\":1,\"client_id\":\"12345\"}"u8.ToArray();
        byte[] encoded = DiscordIpcClient.EncodeFrame(DiscordOpcode.Handshake, json);

        Assert.Equal(8 + json.Length, encoded.Length);
        Assert.True(DiscordIpcClient.TryDecodeHeader(encoded.AsSpan(0, 8), out DiscordOpcode op, out int len));
        Assert.Equal(DiscordOpcode.Handshake, op);
        Assert.Equal(json.Length, len);
    }

    [Fact]
    public void ProcessSnapshotService_CapturesLiveWindows11SnapshotCleanly()
    {
        Dictionary<int, string> allProcs = Native.Win32Native.CaptureProcessExeNames();
        Assert.NotEmpty(allProcs);

        ProcessSnapshotService snapshotService = new();
        SystemWindowSnapshot snap = snapshotService.Capture();
        Assert.NotNull(snap);
    }
}

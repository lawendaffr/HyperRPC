using HyperRPC.Detection;
using Xunit;

namespace HyperRPC.Tests;

public sealed class WorldPainterParserTests
{
    [Theory]
    [InlineData("WorldPainter - Eldoria Continent - Surface", "Eldoria Continent", "Surface")]
    [InlineData("WorldPainter - Skyblock - Season 2 - Nether", "Skyblock - Season 2", "Nether")]
    [InlineData("WorldPainter -Nordic Fjords.world - Surface [SNAPSHOT]", "Nordic Fjords", "Surface")]
    [InlineData("WorldPainter - Volcano Island - End [SNAPSHOT] [SAFE MODE]", "Volcano Island", "End")]
    [InlineData("WorldPainter - LegacyMap", "LegacyMap", null)]
    public void TryParseWindowTitle_ExtractsMapAndDimensionCleanly(
        string rawTitle,
        string expectedMap,
        string? expectedDimension)
    {
        (bool isWp, string? map, string? dim) = WorldPainterDetector.TryParseWindowTitle(rawTitle);

        Assert.True(isWp);
        Assert.Equal(expectedMap, map);
        Assert.Equal(expectedDimension, dim);
    }

    [Theory]
    [InlineData("WorldPainter")]
    [InlineData("WorldPainter [SAFE MODE]")]
    [InlineData("WorldPainter [SNAPSHOT]")]
    public void TryParseWindowTitle_DetectsIdleWindow(string rawTitle)
    {
        (bool isWp, string? map, string? dim) = WorldPainterDetector.TryParseWindowTitle(rawTitle);

        Assert.True(isWp);
        Assert.Null(map);
        Assert.Null(dim);
    }

    [Fact]
    public void IsWorldPainterProcess_AdaptsToVersionedExeAndExcludesUpdater()
    {
        ProcessMetadata wpExe = new(200, 1, @"C:\Program Files\WorldPainter\worldpainter.exe", "worldpainter.exe", "worldpainter", "pepsoft.org", "worldpainter.exe");
        ProcessMetadata updater = new(201, 1, @"C:\Program Files\WorldPainter\.install4j\update_worldpainter.exe", "update_worldpainter.exe", "worldpainter", "pepsoft.org", "update_worldpainter.exe");
        ProcessMetadata cliScript = new(202, 1, @"C:\Program Files\WorldPainter\wpscript.exe", "wpscript.exe", "worldpainter", "pepsoft.org", "wpscript.exe");

        Assert.True(WorldPainterDetector.IsWorldPainterProcess(wpExe));
        Assert.False(WorldPainterDetector.IsWorldPainterProcess(updater));
        Assert.False(WorldPainterDetector.IsWorldPainterProcess(cliScript));
    }
}


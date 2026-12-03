using HyperRPC.Detection;
using Xunit;

namespace HyperRPC.Tests;

public sealed class DaVinciResolveParserTests
{
    [Theory]
    [InlineData("DaVinci Resolve - Music Video Final", "Music Video Final")]
    [InlineData("DaVinci Resolve Studio - Documentary Cut v4", "Documentary Cut v4")]
    [InlineData("DaVinci Resolve by Blackmagic Design - Legacy Timeline", "Legacy Timeline")]
    [InlineData("DaVinci Resolve Studio - Commercial - 30s *", "Commercial - 30s")]
    [InlineData("DaVinci Resolve - Short Film [Edited]", "Short Film")]
    public void TryParseWindowTitle_ExtractsProjectNameAcrossEditions(string windowTitle, string expectedProject)
    {
        (bool matched, string? project) = DaVinciResolveDetector.TryParseWindowTitle(windowTitle);

        Assert.True(matched);
        Assert.Equal(expectedProject, project);
    }

    [Theory]
    [InlineData("Project Manager")]
    [InlineData("DaVinci Resolve")]
    [InlineData("DaVinci Resolve Studio")]
    public void TryParseWindowTitle_RecognizesIdleProjectManager(string windowTitle)
    {
        (bool matched, string? project) = DaVinciResolveDetector.TryParseWindowTitle(windowTitle);

        Assert.True(matched);
        Assert.Null(project);
    }

    [Fact]
    public void IsResolveProcess_MatchesAnyVersionAndExcludesHelpers()
    {
        ProcessMetadata resolve21 = new(100, 1, @"C:\Program Files\Blackmagic Design\DaVinci Resolve\Resolve.exe", "Resolve.exe", "DaVinci Resolve", "Blackmagic Design Pty. Ltd.", "Resolve.exe");
        ProcessMetadata renamedStudio = new(101, 1, @"D:\CustomApps\ResolveStudio22.exe", "ResolveStudio22.exe", "DaVinci Resolve Studio", "Blackmagic Design Pty. Ltd.", "Resolve.exe");
        ProcessMetadata panelHelper = new(102, 1, @"C:\Program Files\Blackmagic Design\DaVinci Resolve\bmdpaneld.exe", "bmdpaneld.exe", "DaVinci Control Panels", "Blackmagic Design", "bmdpaneld.exe");
        ProcessMetadata welcomeApp = new(103, 1, @"C:\Program Files\Blackmagic Design\DaVinci Resolve\DaVinci Resolve Welcome.exe", "DaVinci Resolve Welcome.exe", "DaVinci Resolve", "Blackmagic Design", "DaVinci Resolve Welcome.exe");

        Assert.True(DaVinciResolveDetector.IsResolveProcess(resolve21));
        Assert.True(DaVinciResolveDetector.IsResolveProcess(renamedStudio));
        Assert.False(DaVinciResolveDetector.IsResolveProcess(panelHelper));
        Assert.False(DaVinciResolveDetector.IsResolveProcess(welcomeApp));
    }
}


using HyperRPC.Detection;
using Xunit;

namespace HyperRPC.Tests;

public sealed class BibiscoExtractorTests
{
    [Theory]
    [InlineData("bibisco-6.0.1.exe", "CE", true)]
    [InlineData("bibisco-7.2.0-SE.exe", "bibisco", true)]
    [InlineData("bibisco.exe", "bibisco", true)]
    [InlineData("CustomLauncher.exe", "bibisco", true)]
    [InlineData("uninstall.exe", "bibisco", false)]
    [InlineData("notepad.exe", "Microsoft Windows", false)]
    public void IsBibiscoProcess_MatchesAnyInstalledVersion(string exeName, string productName, bool expected)
    {
        ProcessMetadata meta = new(300, 1, $@"C:\Apps\{exeName}", exeName, productName, "Andrea Feccomandi", exeName);
        Assert.Equal(expected, BibiscoDetector.IsBibiscoProcess(meta));
    }

    [Fact]
    public void ExtractAngularHashRoute_HandlesElectronFileUrl()
    {
        const string url = "file:///C:/Program%20Files%20(x86)/bibisco%206.0.1/resources/app/src/index.html#!/chapters/3/scenes/7/edit?foo=bar";
        string? route = BibiscoUiAutomationReader.ExtractAngularHashRoute(url);

        Assert.Equal("/chapters/3/scenes/7/edit", route);
    }

    [Fact]
    public void ParseLogForActiveProject_TracksLatestSessionOpenAndClose()
    {
        const string logSample = """
            2026-12-02 10:00:00:000 INFO *** Electron version: 31.7.7
            2026-12-02 10:01:00:000 INFO Loaded project: old-uuid-111 - title: Old Crash Book - Firebase project id: undefined
            2026-12-03 15:48:30:667 INFO *** Electron version: 31.7.7
            2026-12-03 15:50:10:000 INFO Database C:\Users\writer\Documents\Bibisco\proj-abc-222\proj-abc-222.json loaded!
            2026-12-03 15:50:10:050 INFO Loaded project: proj-abc-222 - title: The Glass Horizon - Firebase project id: undefined
            """;

        (string? id1, string? dbPath1, string? title1) = BibiscoProjectReader.ParseLogForActiveProject(logSample);
        Assert.Equal("proj-abc-222", id1);
        Assert.Equal(@"C:\Users\writer\Documents\Bibisco\proj-abc-222\proj-abc-222.json", dbPath1);
        Assert.Equal("The Glass Horizon", title1);

        string closedLog = logSample + "\n2026-12-03 16:00:00:000 INFO ProjectService: close project - Auto backup on exit: true";
        (string? id2, _, _) = BibiscoProjectReader.ParseLogForActiveProject(closedLog);
        Assert.Null(id2);
    }

    [Fact]
    public void ResolveActivity_ExtractsOpenPageAndProjectNameFromLokiJson()
    {
        const string sampleLokiJson = """
            {
              "collections": [
                {
                  "name": "project",
                  "data": [{ "id": "proj-abc-222", "name": "The Glass Horizon", "$loki": 1 }]
                },
                {
                  "name": "chapters",
                  "data": [{ "title": "Act I: Arrival", "position": 1, "$loki": 2 }]
                },
                {
                  "name": "scenes",
                  "data": [{ "title": "Midnight Harbor", "chapterid": 2, "position": 1, "$loki": 5 }]
                },
                {
                  "name": "maincharacters",
                  "data": [{ "name": "Elena Vance", "$loki": 3 }]
                }
              ]
            }
            """;

        BibiscoProjectData? project = BibiscoProjectReader.ParseProjectJson(sampleLokiJson, "proj-abc-222");
        Assert.NotNull(project);
        Assert.Equal("The Glass Horizon", project.ProjectName);

        string? cache = null;

        ActiveAppActivity sceneActivity = BibiscoDetector.ResolveActivity(
            4200,
            new BibiscoDomSnapshot("/chapters/2/scenes/5/edit", "#1 Midnight Harbor"),
            project,
            ref cache);

        Assert.True(sceneActivity.IsEditingItem);
        Assert.Equal("Act I: Arrival â€” Midnight Harbor", sceneActivity.PrimaryItem);
        Assert.Equal("The Glass Horizon", sceneActivity.SecondaryContext);

        ActiveAppActivity charActivity = BibiscoDetector.ResolveActivity(
            4200,
            new BibiscoDomSnapshot("/maincharacters/3/interview", "Elena Vance"),
            project,
            ref cache);

        Assert.Equal("Elena Vance", charActivity.PrimaryItem);
        Assert.Equal("The Glass Horizon", charActivity.SecondaryContext);

        ActiveAppActivity menuActivity = BibiscoDetector.ResolveActivity(
            4200,
            new BibiscoDomSnapshot("/openproject", null),
            project,
            ref cache);

        Assert.False(menuActivity.IsEditingItem);
    }
}


using HyperRPC.Configuration;
using HyperRPC.Services;
using HyperRPC.UI;

namespace HyperRPC;

internal static class Program
{
    private const string SingleInstanceMutexName = @"Local\HyperRPC_SingleInstance_v1";
    private const string ShowSettingsEventName = @"Local\HyperRPC_ShowSettings_v1";

    [STAThread]
    private static void Main()
    {
        using Mutex instanceMutex = new(initiallyOwned: true, SingleInstanceMutexName, out bool createdNew);
        using EventWaitHandle showSettingsSignal = new(initialState: false, EventResetMode.AutoReset, ShowSettingsEventName);

        if (!createdNew)
        {
            // Another background instance is already running â€” bring up its Settings dialog
            showSettingsSignal.Set();
            return;
        }

        ApplicationConfiguration.Initialize();

        SettingsService settingsService = new();
        PresenceOrchestrator orchestrator = new(settingsService);

        using TrayApplicationContext trayContext = new(settingsService, orchestrator, showSettingsSignal);
        Application.Run(trayContext);
    }
}


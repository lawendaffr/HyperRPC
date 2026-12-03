# HyperRPC

A lightweight Windows 11 (`x86_64`) background system-tray service for **Discord Rich Presence**, built for **DaVinci Resolve**, **Bibisco**, and **WorldPainter**.

## Features

- **Ultra-lightweight background footprint**: Runs headless in the Windows 11 notification area (`~512 KB` single-file executable, `0.0%` idle CPU, zero third-party JSON or RPC bloat, direct `discord-ipc` named pipe protocol).
- **Automatic AppData Configuration**: Automatically creates and manages `%APPDATA%\HyperRPC\config.json` on first run — no `.env` files needed.
- **Single Discord Application ID**: Paste one Application ID in Settings and HyperRPC automatically displays the active app's name, logo, project/page/map, and elapsed timer:
  - **DaVinci Resolve** *(Free & Studio, any version)* — Displays `editing {project name}` / `in DaVinci Resolve`, standard elapsed timer, and the DaVinci Resolve logo miniature. Works out of the box on DaVinci Resolve Free without Studio External Scripting.
  - **Bibisco** *(Community & Supporters Edition, any versioned executable such as `bibisco-6.0.1.exe`)* — Combines native Windows UI Automation on Bibisco's Electron renderer with non-locking LokiJS project inspection to display `editing {current open page name}` and `Project: {project name} • bibisco`.
  - **WorldPainter** *(install4j launcher or `javaw.exe`, any version)* — Extracts the active world name from the Swing `JFrame` (`editing {map name}` / `in WorldPainter`), stripping dimension and snapshot/safe-mode suffixes.
- **Taskbar Tray Controls & Live Settings**: Right-click or double-click the HyperRPC icon in the Windows taskbar tray to pause/resume Rich Presence, toggle individual apps, enable **Launch at Windows Startup**, customize status templates, or edit your Discord Application ID live.

---

## Installation & Quick Setup

### 1. Install HyperRPC
Download and run **`HyperRPC-Setup-1.0.0.exe`** from the [Releases](../../releases) page (no Administrator privileges required).

### 2. Set your Discord Application ID
1. Open **[Discord Developer Portal — Applications](https://discord.com/developers/applications)** and click **New Application**.
2. Name it **`HyperRPC`** and click **Create**.
3. Copy the **Application ID** from *General Information*.
4. Right-click or double-click the **HyperRPC** icon in your Windows 11 taskbar tray -> **Settings... -> Discord Config**, paste the Application ID, and click **Save & Apply**.

All settings are saved automatically to `%APPDATA%\HyperRPC\config.json`.

---

## Building from Source

### Requirements
- Windows 11 (`x64`)
- [.NET 10 Desktop Runtime / SDK](https://dotnet.microsoft.com/download)
- [Inno Setup 6](https://jrsoftware.org/isinfo.php) *(optional, for building the Windows installer)*

### Build Standalone Executable & Installer

```powershell
# Run automated tests
dotnet test HyperRPC.sln -c Release

# Publish single-file executable
dotnet publish src\HyperRPC\HyperRPC.csproj -c Release -r win-x64 --no-self-contained -p:PublishSingleFile=true -p:DebugType=none -o publish

# Compile Windows 11 installer (installer\output\HyperRPC-Setup-1.0.0.exe)
iscc installer\HyperRPC.iss
```

---

## Project Structure

```text
HyperRPC/
├── assets/icons/              # HyperRPC .ico and 512x512 Discord Rich Presence PNG icons
├── installer/                 # Inno Setup 6 Windows 11 installer script
├── src/HyperRPC/
│   ├── Configuration/         # Auto-created AppData config.json & Windows startup registry helper
│   ├── Detection/             # ProcessSnapshotService + Resolve, Bibisco, and WorldPainter detectors
│   ├── Discord/               # Zero-dependency Discord IPC named-pipe client
│   ├── Native/                # Source-generated Win32 LibraryImport interop
│   ├── Services/              # PresenceOrchestrator background loop & foreground tracker
│   └── UI/                    # Windows 11 NotifyIcon tray context & Settings dialog
└── tests/HyperRPC.Tests/      # Automated xUnit test suite
```

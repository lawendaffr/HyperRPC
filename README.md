# HyperRPC (macOS)

A lightweight native **macOS Universal (`x86_64` + `arm64`)** menu-bar service for **Discord Rich Presence**, built for **DaVinci Resolve**, **Bibisco**, and **WorldPainter** — compatible with both **older macOS versions (macOS 10.12 Sierra and newer on Intel)** and **modern Apple Silicon Macs (macOS 11.0 Big Sur through macOS 15 Sequoia and newer)**.

## Features

- **Ultra-lightweight native macOS footprint**: Pure Objective-C / AppKit Universal Binary (`x86_64` + `arm64`) with zero third-party runtimes, zero Swift stdlib dependencies, headless menu-bar agent (`LSUIElement` — no Dock icon clutter), `0.0%` idle CPU, and direct Unix domain socket (`discord-ipc-0..9`) protocol.
- **Broad macOS Compatibility**:
  - **Intel Macs (`x86_64`)**: macOS 10.12 Sierra, 10.13 High Sierra, 10.14 Mojave, 10.15 Catalina, 11 Big Sur, 12 Monterey, 13 Ventura, 14 Sonoma, 15 Sequoia, and newer.
  - **Apple Silicon Macs (`arm64`)**: macOS 11.0 Big Sur and newer.
  - Native Light Mode & Dark Mode support.
- **Automatic Application Support Configuration**: Automatically creates and manages `~/Library/Application Support/HyperRPC/config.json` on first run — using the same JSON schema as Windows HyperRPC.
- **Single Discord Application ID**: Paste one Application ID in Settings and HyperRPC automatically displays the active app's name, logo, project/page/map, and elapsed timer:
  - **DaVinci Resolve** *(Free & Studio, any version)* — Displays `editing {project name}` / `in DaVinci Resolve`, standard elapsed timer, and the DaVinci Resolve logo miniature. Works out of the box on DaVinci Resolve Free without Studio External Scripting.
  - **Bibisco** *(Community & Supporters Edition, any versioned `.app` bundle)* — Combines macOS Accessibility (`AXUIElement`) inspection on Bibisco's Electron renderer with non-locking LokiJS project inspection (`~/Library/Application Support/bibisco`) to display `editing {current open page name}` and `Project: {project name} • bibisco`.
  - **WorldPainter** *(macOS `WorldPainter.app` install4j bundle or direct `java` launcher, any version)* — Extracts the active world name from the Swing `JFrame` (`editing {map name}` / `in WorldPainter`), stripping dimension and snapshot/safe-mode suffixes.
- **Menu Bar Controls & Live Settings**: Click the HyperRPC icon in the macOS menu bar to pause/resume Rich Presence, toggle individual apps, enable **Launch at macOS Login** (per-user LaunchAgent — works on all macOS versions without Admin privileges), customize status templates, or edit your Discord Application ID live.

---

## Installation & Quick Setup

### 1. Install HyperRPC
1. Open **`HyperRPC-1.1.0-macOS-Universal.dmg`** and drag **`HyperRPC.app`** into **`Applications`**.
2. Launch **`HyperRPC.app`** (it runs quietly in your top-right macOS menu bar).
   - *Note*: If macOS Gatekeeper warns that the app is from an unidentified developer, right-click **`HyperRPC.app`** in Applications -> **Open** -> **Open** (or run `xattr -cr /Applications/HyperRPC.app` in Terminal).

### 2. Grant Accessibility Permission *(macOS 10.15 Catalina and newer)*
- On **macOS 10.12 – 10.14**, window title detection works immediately without permissions.
- On **macOS 10.15+**, grant Accessibility access so HyperRPC can read live DaVinci Resolve / WorldPainter window titles and Bibisco's open page without needing Screen Recording:
  - Click the **HyperRPC** icon in the menu bar -> **Grant Accessibility Access...** (or **System Settings -> Privacy & Security -> Accessibility**) and enable **HyperRPC**.

### 3. Create & Configure Your Discord Application (Required)
HyperRPC uses your own Discord Application ID so Discord displays your creative app's name, icon, project/page/map, and elapsed timer.

1. Open **[Discord Developer Portal — Applications](https://discord.com/developers/applications)** and sign in.
2. Click **New Application** (top-right).
3. Enter **`HyperRPC`** as the name, accept the Discord Developer Terms of Service, and click **Create**.
4. On the **General Information** page, locate **Application ID** and click **Copy**.
5. *(Optional)* Under **Rich Presence -> Art Assets**, you don't need to upload anything — HyperRPC automatically uses the official DaVinci Resolve, Bibisco, and WorldPainter logos out of the box. If you prefer your own icons, upload images there (or paste any direct `https://` image URL) and enter the asset name/URL in HyperRPC's **Discord Config** tab.
6. Open HyperRPC Settings:
   - **macOS**: Click the **HyperRPC** icon in the menu bar -> **Settings... -> Discord Config**
   - **Windows**: Right-click or double-click the **HyperRPC** icon in the taskbar tray -> **Settings... -> Discord Config**
7. Paste your **Application ID** into **Discord Application ID** and click **Save & Apply**.
8. Make sure **Discord Desktop** is running and **Settings -> Activity Privacy -> Display current activity as a status message** is enabled in Discord.

All settings are saved automatically:
- **macOS**: `~/Library/Application Support/HyperRPC/config.json`
- **Windows**: `%APPDATA%\HyperRPC\config.json`

---

## Building from Source

### Requirements
- macOS with Xcode Command Line Tools (`clang`, `lipo`, `codesign`, `hdiutil`)

### Build Universal `.app`, Run Tests & Package `.dmg`

```bash
# Run automated unit test suite
make test

# Build Universal Binary app bundle (build/HyperRPC.app)
make app

# Build drag-to-Applications DMG (installer/output/HyperRPC-1.1.0-macOS-Universal.dmg)
make dmg
```

---

## Project Structure

```text
HyperRPC/
├── Makefile                   # Universal (x86_64 10.12+ & arm64 11.0+) build & test targets
├── assets/icons/              # HyperRPC .icns, menu bar icons, and 512x512 Discord PNG icons
├── installer/                 # macOS drag-to-Applications DMG builder script
├── resources/                 # macOS Info.plist (LSUIElement headless menu bar agent)
├── src/HyperRPC/
│   ├── Configuration/         # Auto-created config.json & LaunchAgent login item helper
│   ├── Detection/             # ProcessSnapshotService + Resolve, Bibisco, and WorldPainter detectors
│   ├── Discord/               # Zero-dependency Discord IPC Unix domain socket client
│   ├── Services/              # PresenceOrchestrator background loop & foreground tracker
│   ├── UI/                    # Native AppKit menu bar controller & 3-tab Settings window
│   └── main.m                 # Single-instance lock & AppKit agent entry point
└── tests/                     # Automated unit test suite
```

# Agent Guidance — MonoHub

Read [`RULES.md`](./RULES.md) and [`../RULES.md`](../RULES.md) before modifying this repository.

## Project Summary

**MonoHub** is a native **Swift 6.4** macOS utility suite targeting **macOS 27+ (Apple Silicon ARM64)** with **Liquid Glass** (`NSGlassEffectView`) UI, on-demand modules, and **Zero Telemetry** (outbound network restricted exclusively to enabled providers in `AIQuota/`).

## Architecture

```text
Sources/MonoHub/
├── App/                        # MonoHubApp, AppDelegate, AppInfo (version/build)
├── Core/                       # FeatureManager, PreferencesManager, Localization (EN/PT),
│                               # PermissionsManager, WhitelistManager, OperationLogger, HardwareInfo
├── UI/
│   ├── Components/             # Shared Liquid Glass panels, cards, badges, controls
│   ├── Main/                   # DashboardView, SidebarView, ModulesView, MainWindowController
│   └── Settings/               # Preferences, hotkeys, language, and whitelist views
└── Features/
    ├── AIQuota/                # Models, Services (Keychain + provider usage readers), UI
    ├── AudioControl/           # Engine (CoreAudio device & per-app volume), Models, UI
    ├── Cleanup/                # Engine (Uninstaller, Orphans, SystemClean, Snapshots, DevEnv, Dupes, Startup), Models, UI
    ├── DisplayControl/         # Engine (DDC/CI, Sub-Zero Dimming, XDR, HiDPI, Virtual Display, PiP, EDID), Models, UI
    ├── DynamicNotch/           # Engine (Media, Calendar, Reminders, Camera, Teleprompter, Clipboard, HUD), Models, UI
    ├── LiveWallpaper/          # Engine (Desktop Window, AVPlayer, Metal Shaders, SmartPause, Catalog, HEVC Optimizer), Models, UI
    ├── MediaConverter/         # Engine (AVFoundation/VideoToolbox + ImageIO), Models, UI
    ├── Productivity/           # URLRouter, Snippets, BluetoothQuickConnect, UI
    ├── Screenshot/             # Models, Services (ScreenCaptureKit, ScrollingCapture, ScreenRecorder, OCR), UI
    ├── SystemMonitor/          # Engine (Sampler, BatteryHealth, Ports/Bandwidth), Readers (Mach/IOKit), Models, UI
    ├── WindowSwitcher/         # Engine (EventTap, ScreenCaptureKit ThumbnailStore), Models, UI
    └── WindowTiling/           # Engine (AX batching, EdgeSnap, MRU Focus Queue, Hotkeys), Models, UI

Tests/MonoHubTests/             # Swift Testing suite covering all modules & invariants
Resources/                      # AppIcon.icns, Info.plist, Entitlements.plist
scripts/                        # generate_icon.swift
```

## Non-Negotiables

1. **Zero Telemetry & Network Isolation**: Never add analytics, crash reporting, or background network calls outside `Features/AIQuota/` (user-triggered catalog/downloads in `Features/LiveWallpaper/` are explicitly permitted). Keep `com.apple.security.network.server` omitted from `Resources/Entitlements.plist`.
2. **Keychain-Only Secrets**: Never store API keys, tokens, or credentials in `UserDefaults`, files, or logs.
3. **Confirmation Guards**: Every destructive action (file/cache removal, process kill, snapshot purge, LaunchAgent deletion) must list explicit paths/sizes and require modal confirmation.
4. **Zero-Cost Disabled Modules & Lock Suspension**: Disabled modules must stop their engines, timers, observers, and event taps completely. All background engines must pause while the Mac is locked or asleep.
5. **Swift 6.4 Strict Concurrency**: Respect `MainActor` default isolation and keep blocking I/O, transcoding, and hashing off the main thread.
6. **Bilingual Parity**: Keep English and Portuguese strings (`Core/Localization.swift`, `Core/PortugueseStrings.swift`) in sync for all user-facing text.
7. **Clean Install Invariant**: Always install exclusively to `/Applications/MonoHub.app` via `make install` and never leave `.app` bundles in the repository root.
8. **Source-Only Releases**: Never attach binaries, `.app` bundles, or `.zip` archives to GitHub Releases.

## macOS 27 Engineering Invariants

1. **Safe `NSWindow.windowNumber` Conversions**: `NSWindow.windowNumber` is `Int` and returns `-1` for unallocated, hidden, or status-bar windows (`NSStatusBarWindow`, offscreen `NSPanel`). Never cast directly via `CGWindowID(window.windowNumber)` (causes `SIGTRAP`); always guard `window.windowNumber > 0` and compare in `Int` or use `CGWindowID(exactly:)`.
2. **Batch Finder AppleScript & TCC `~/.Trash` Handling**: Never iterate `repeat with anItem in (every item of trash)` in Finder AppleScript on macOS 27 (fails per-item and hangs). Always use batch property reads (`URL of every item of trash`, `physical size of every item of trash`) inside `with timeout of N seconds`, decode `file://` URLs with `URL(string:)`, and distinguish `ENOENT` from `EPERM`/`EACCES` on TCC-protected paths instead of swallowing errors with `try?`.
3. **Cancellation-Safe Subprocesses (`ProcessRunner`)**: Any subprocess wrapper must close the parent's pipe write handle immediately after `run()`, terminate the child inside `withTaskCancellationHandler`, and escalate `SIGTERM` to `SIGKILL` after a brief grace period so blocked AppleEvents or system tools never hang the UI.
4. **Live macOS 27 Tool & Cleanup Verification**: Verify system binaries exist on macOS 27 before referencing them (e.g., use `/usr/sbin/newsyslog`, never removed `/usr/sbin/periodic`), keep `PortugueseStrings.swift` free of unused keys (enforced by `LocalizationTests`), and do not flag active browser `NativeMessagingHosts/*.json` integration stubs as orphans.

## Parallel Multi-Module Safety (Self-Resolution)

When working in parallel with other prompts on different modules:
1. **Stay inside your module**: Edit only `Features/<TargetModule>/` and its tests; never touch unrelated feature folders.
2. **Re-read before editing shared files**: For `Core/PortugueseStrings.swift`, `App/AppInfo.swift`, `Resources/Info.plist`, `README.md`, `Core/FeatureManager.swift`, and `UI/Main/*`, always re-read immediately before making minimal targeted edits (`edit_file`). Never overwrite a higher version/build bumped by another prompt, and run `swift test --filter Localization` after touching `PortugueseStrings.swift`.
3. **Queue builds/installs safely**: `make install` is guarded by `/tmp/monohub-install.lock` so parallel installs wait cleanly instead of colliding on `.build/` or `/Applications/MonoHub.app`.
4. **Never revert peer work**: Never run `git checkout -- .`, `git reset --hard`, or `git clean`; stage only your own module's files when committing.

## Standard Commands

```bash
# Run the full test suite (must pass with 0 failures)
make test

# Build release binary for Apple Silicon (arm64)
make build

# Build, sign, clean previous installs/caches, and install to /Applications/MonoHub.app
make install

# Regenerate AppIcon.icns from scripts/generate_icon.swift
make icon
```

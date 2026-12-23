import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct TilingExcludedAppsSection: View {
    private let prefs = TilePreferencesManager.shared

    @State private var excludedApps: [AppMetadata] = []
    @State private var runningApps: [RunningAppChoice] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if excludedApps.isEmpty {
                Text(localized("No ignored apps"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(excludedApps) { app in
                    HStack {
                        Image(nsImage: app.icon)
                            .resizable()
                            .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(app.name)
                                .font(.system(size: 12.5, weight: .medium))
                            Text(app.bundleIdentifier)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            prefs.setExcluded(false, bundleIdentifier: app.bundleIdentifier)
                        } label: {
                            Label(localized("Remove"), systemImage: "minus.circle")
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help(localized("Resume managing windows for %@", app.name))
                    }
                }
            }

            Divider()

            HStack {
                Menu(localized("Add Running App")) {
                    let candidates = runningApps.filter { !prefs.isExcluded(bundleIdentifier: $0.bundleIdentifier) }
                    if candidates.isEmpty {
                        Text(localized("No other running apps"))
                    } else {
                        ForEach(candidates) { app in
                            Button(app.name) {
                                prefs.setExcluded(true, bundleIdentifier: app.bundleIdentifier)
                            }
                        }
                    }
                }
                .fixedSize()

                Button(localized("Choose in Finder…"), action: chooseAppFromFinder)
                    .buttonStyle(.bordered)

                Spacer()
            }
        }
        .onAppear {
            refreshRunningApps()
            excludedApps = prefs.excludedBundleIdentifiers.map { AppMetadata(bundleIdentifier: $0) }
        }
        .onChange(of: prefs.excludedBundleIdentifiers) { _, identifiers in
            excludedApps = identifiers.map { AppMetadata(bundleIdentifier: $0) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshRunningApps()
        }
    }

    private func refreshRunningApps() {
        runningApps = NSWorkspace.shared.runningApplications
            .compactMap { app -> RunningAppChoice? in
                guard app.activationPolicy == .regular,
                      let identifier = app.bundleIdentifier,
                      identifier != AppInfo.bundleId else { return nil }
                return RunningAppChoice(bundleIdentifier: identifier, name: app.localizedName ?? identifier)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func chooseAppFromFinder() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let identifier = Bundle(url: url)?.bundleIdentifier {
                prefs.setExcluded(true, bundleIdentifier: identifier)
            }
        }
    }
}

struct TilingBackupSection: View {
    private let prefs = TilePreferencesManager.shared

    var body: some View {
        HStack {
            Text(localized("Saves shortcuts, margins, snapping, and ignored apps to a local JSON file."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(localized("Export…")) {
                SettingsBackup.presentExportPanel(for: prefs)
            }
            .buttonStyle(.bordered)
            Button(localized("Import…")) {
                SettingsBackup.presentImportPanel(for: prefs)
            }
            .buttonStyle(.bordered)
        }
    }
}

private struct RunningAppChoice: Identifiable {
    let bundleIdentifier: String
    let name: String

    var id: String { bundleIdentifier }
}

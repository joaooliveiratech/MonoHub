import AppKit
import Foundation

nonisolated enum AppUninstallEngine {
    @MainActor
    static func quitRunningInstances(of app: AppItem, timeout: Duration = .seconds(6)) async -> Bool {
        let targetPath = app.bundleURL.standardizedFileURL.path
        let instances = NSWorkspace.shared.runningApplications.filter { running in
            if running.bundleURL?.standardizedFileURL.path == targetPath { return true }
            return !app.bundleIdentifier.isEmpty && running.bundleIdentifier == app.bundleIdentifier
        }
        guard !instances.isEmpty else { return true }

        for instance in instances {
            _ = instance.terminate()
        }
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if instances.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return instances.allSatisfy(\.isTerminated)
    }

    static func removalTargets(for remnants: [RemnantItem]) -> [RemovalTarget] {
        let roots = RemnantFinder.uninstallRoots
        return remnants.map {
            RemovalTarget(url: $0.url, displayName: $0.displayName, size: $0.size, allowedRoots: roots)
        }
    }

    @MainActor
    static func uninstall(app: AppItem, remnants: [RemnantItem], options: CleanupOptions) async -> RemovalReport {
        guard !app.isProtected else {
            return RemovalReport(errors: [localized("%@ is a protected system app and cannot be removed.", app.name)])
        }
        guard await quitRunningInstances(of: app) else {
            return RemovalReport(errors: [localized("%@ is still running. Save your documents, close the app, and try again.", app.name)])
        }
        let name = app.name
        let identifier = app.bundleIdentifier
        return await CleanupExecutor.execute(
            removalTargets(for: remnants),
            options: options,
            action: localized("App Uninstallation: %@", name),
            details: { report in localized("Removed %d items from %@", report.removedURLs.count, identifier) }
        )
    }

    static func removeOrphans(_ orphans: [OrphanItem], options: CleanupOptions) async -> RemovalReport {
        let uid = getuid()
        for orphan in orphans where orphan.category == .launchAgents {
            let plistLabel: String
            if let data = try? Data(contentsOf: orphan.url),
               let dict = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
               let label = dict["Label"] as? String, !label.isEmpty {
                plistLabel = label
            } else {
                plistLabel = orphan.url.deletingPathExtension().lastPathComponent
            }
            _ = await ProcessRunner.run("/bin/launchctl", ["bootout", "gui/\(uid)/\(plistLabel)"], timeout: .seconds(5))
        }

        // Flush cfprefsd for orphaned preferences so macOS does not immediately recreate deleted plists
        for orphan in orphans where orphan.category == .preferences {
            let domain = orphan.url.deletingPathExtension().lastPathComponent
            if PathSafety.isValidBundleIdentifier(domain) {
                _ = await ProcessRunner.run("/usr/bin/defaults", ["delete", domain], timeout: .seconds(5))
            }
        }

        let roots = OrphanScanner.allowedRoots
        let targets = orphans.map {
            RemovalTarget(url: $0.url, displayName: $0.name, size: $0.size, allowedRoots: roots)
        }

        var report = await CleanupExecutor.execute(
            targets,
            options: options,
            action: localized("Orphaned Remnants Clean"),
            details: { report in localized("Removed %d remnants of uninstalled apps", report.removedURLs.count) }
        )

        // When deleting permanently, if stubborn remnants STILL remain after standard removal
        // (e.g. root-owned files), retry with administrator privileges on strictly validated paths.
        if options.deletionMode == .deletePermanently && !report.errors.isEmpty {
            let alreadyRemoved = Set(report.removedURLs.map(\.standardizedFileURL))
            let remaining = targets.filter { target in
                let std = target.url.standardizedFileURL
                guard !alreadyRemoved.contains(std) else { return false }
                guard SafeFileRemover.validate(std, allowedRoots: roots) == nil else { return false }
                return (try? FileManager.default.attributesOfItem(atPath: std.path)) != nil
            }
            if !remaining.isEmpty {
                let quotedPaths = remaining.map { SafeFileRemover.shellQuote($0.url.standardizedFileURL.path) }.joined(separator: " ")
                let shellCmd = "/usr/bin/chflags -R nouchg \(quotedPaths) 2>/dev/null; /bin/rm -rf -- \(quotedPaths)"
                let escapedForAppleScript = shellCmd
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                let adminScript = "do shell script \"\(escapedForAppleScript)\" with administrator privileges"
                if let output = await ProcessRunner.run("/usr/bin/osascript", ["-e", adminScript], timeout: .seconds(60)),
                   output.succeeded {
                    var stillRemainingErrors: [String] = []
                    for target in remaining {
                        let std = target.url.standardizedFileURL
                        if (try? FileManager.default.attributesOfItem(atPath: std.path)) == nil {
                            report.removedURLs.append(std)
                            report.bytesFreed += target.size
                        } else {
                            stillRemainingErrors.append("\(target.displayName): \(localized("Item still exists on disk after removal attempt."))")
                        }
                    }
                    report.errors = stillRemainingErrors
                }
            }
        }

        return report
    }
}

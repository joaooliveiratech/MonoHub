import AppKit
import CoreGraphics
import Foundation

@MainActor
final class WallpaperDesktopWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
        self.level = NSWindow.Level(rawValue: desktopLevel)
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        self.ignoresMouseEvents = true
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
        self.isOpaque = true
        self.hasShadow = false
        self.backgroundColor = .black
        self.isReleasedWhenClosed = false
        self.setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class WallpaperWindowController {
    private struct DisplaySlot {
        let displayID: String
        let window: WallpaperDesktopWindow
        var videoView: VideoWallpaperView?
        var shaderView: MetalShaderWallpaperView?
    }

    private var slots: [String: DisplaySlot] = [:]

    static func displayIdentifier(for screen: NSScreen) -> String {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return "display-\(Int(screen.frame.origin.x))x\(Int(screen.frame.origin.y))"
        }
        let cgID = CGDirectDisplayID(screenNumber.uint32Value)
        if let cfUUID = CGDisplayCreateUUIDFromDisplayID(cgID)?.takeRetainedValue(),
           let uuidString = CFUUIDCreateString(nil, cfUUID) as String? {
            return uuidString
        }
        return "cg-\(cgID)"
    }

    static func connectedDisplays() -> [ConnectedDisplayInfo] {
        let mainID = NSScreen.main.map { displayIdentifier(for: $0) }
        return NSScreen.screens.enumerated().map { index, screen in
            let id = displayIdentifier(for: screen)
            let scale = screen.backingScaleFactor
            let pxW = Int(screen.frame.width * scale)
            let pxH = Int(screen.frame.height * scale)
            let name = screen.localizedName.isEmpty ? "Display \(index + 1)" : screen.localizedName
            return ConnectedDisplayInfo(
                id: id,
                name: name,
                resolutionText: "\(pxW) × \(pxH)",
                isMain: id == mainID
            )
        }
    }

    func sync(
        assignments: [String: WallpaperItem],
        clearedDisplayIDs: Set<String> = [],
        fallbackItem: WallpaperItem?,
        metalShadersEnabled: Bool,
        scalingMode: WallpaperScalingMode,
        shaderConfig: MetalShaderConfig,
        decisions: [String: DisplayPlaybackDecision]
    ) {
        guard LiveWallpaperGate.isOpen else {
            teardownAll()
            return
        }

        let activeScreens = NSScreen.screens
        var validIDs = Set<String>()
        var hasAnyShaderSlot = false

        for screen in activeScreens {
            let displayID = Self.displayIdentifier(for: screen)
            if clearedDisplayIDs.contains(displayID) {
                removeSlot(for: displayID)
                continue
            }
            guard let item = assignments[displayID] ?? fallbackItem else {
                removeSlot(for: displayID)
                continue
            }

            if item.kind == .metalShader && !metalShadersEnabled {
                removeSlot(for: displayID)
                continue
            }

            validIDs.insert(displayID)
            let isNewSlot = slots[displayID] == nil
            var slot = slots[displayID] ?? createSlot(for: screen, displayID: displayID)
            if slot.window.frame != screen.frame {
                slot.window.setFrame(screen.frame, display: true)
            }

            let decision = decisions[displayID] ?? DisplayPlaybackDecision(
                reason: .playing,
                effectiveRate: 1.0,
                effectiveShaderFPS: shaderConfig.fpsCap
            )

            switch item.kind {
            case .metalShader:
                hasAnyShaderSlot = true
                let preset = item.shaderPreset ?? .liquidAurora
                slot.videoView?.stop()
                slot.videoView?.removeFromSuperview()
                slot.videoView = nil

                let shaderView: MetalShaderWallpaperView
                if let existing = slot.shaderView {
                    shaderView = existing
                } else {
                    let created = MetalShaderWallpaperView(frame: slot.window.contentView?.bounds ?? screen.frame)
                    created.autoresizingMask = [.width, .height]
                    slot.window.contentView = created
                    slot.shaderView = created
                    shaderView = created
                }

                shaderView.configure(
                    preset: preset,
                    config: shaderConfig,
                    effectiveFPS: decision.effectiveShaderFPS,
                    paused: !decision.shouldPlay
                )

            case .localVideo, .appleAerial, .downloadedVideo:
                guard let url = item.fileURL, item.fileExists else {
                    removeSlot(for: displayID)
                    continue
                }

                slot.shaderView?.stop()
                slot.shaderView?.removeFromSuperview()
                slot.shaderView = nil

                let videoView: VideoWallpaperView
                if let existing = slot.videoView {
                    videoView = existing
                } else {
                    let created = VideoWallpaperView(frame: slot.window.contentView?.bounds ?? screen.frame)
                    created.autoresizingMask = [.width, .height]
                    slot.window.contentView = created
                    slot.videoView = created
                    videoView = created
                }

                videoView.load(
                    url: url,
                    playbackRate: decision.effectiveRate,
                    scaling: scalingMode,
                    paused: !decision.shouldPlay
                )
            }

            if isNewSlot || !slot.window.isVisible {
                slot.window.orderBack(nil)
            }
            slots[displayID] = slot
        }

        for existingID in Array(slots.keys) where !validIDs.contains(existingID) {
            removeSlot(for: existingID)
        }

        if !metalShadersEnabled || !hasAnyShaderSlot {
            MetalWallpaperResources.shared.releaseResources()
        }
    }

    func teardownAll() {
        for id in Array(slots.keys) {
            removeSlot(for: id)
        }
        MetalWallpaperResources.shared.releaseResources()
    }

    private func createSlot(for screen: NSScreen, displayID: String) -> DisplaySlot {
        let window = WallpaperDesktopWindow(screen: screen)
        return DisplaySlot(displayID: displayID, window: window)
    }

    private func removeSlot(for displayID: String) {
        guard let slot = slots.removeValue(forKey: displayID) else { return }
        slot.videoView?.stop()
        slot.shaderView?.stop()
        slot.window.orderOut(nil)
        slot.window.contentView = nil
        slot.window.close()
    }
}

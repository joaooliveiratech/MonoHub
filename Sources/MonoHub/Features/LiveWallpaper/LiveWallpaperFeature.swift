import Foundation
import Synchronization

nonisolated enum LiveWallpaperGate {
    private static let state = Atomic<Bool>(false)

    static var isOpen: Bool { state.load(ordering: .acquiring) }

    static func setOpen(_ open: Bool) {
        state.store(open, ordering: .releasing)
    }
}

@MainActor
enum LiveWallpaperFeature: FeatureModule {
    private(set) static var isActive = false

    static func activate() {
        guard !isActive else { return }
        isActive = true
        LiveWallpaperGate.setOpen(true)
        WallpaperEngine.shared.start()
    }

    static func deactivate() {
        guard isActive else { return }
        isActive = false
        LiveWallpaperGate.setOpen(false)
        WallpaperEngine.shared.stop()
    }
}

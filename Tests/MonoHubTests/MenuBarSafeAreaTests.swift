import Testing
import CoreGraphics
@testable import MonoHub

@Suite("Menu bar safe area for physical Notch wings")
@MainActor
struct MenuBarSafeAreaTests {
    // 14" MacBook Pro: 1512 pt wide, camera housing ~185 pt centred.
    private let notchMinX: CGFloat = 663.5
    private let notchMaxX: CGFloat = 848.5

    @Test("No menu bar items leaves wings unconstrained")
    func unconstrained() {
        let cap = MenuBarSafeAreaMonitor.symmetricWingCap(
            notchMinX: notchMinX, notchMaxX: notchMaxX, items: [], earRadius: 8
        )
        #expect(cap == nil)
    }

    @Test("Wing cap uses the tightest side minus ears and clearance")
    func tightestSide() {
        let items = [
            MenuBarItemSpan(minX: 560, maxX: 620),   // left: 43.5 pt free
            MenuBarItemSpan(minX: 920, maxX: 960),   // right: 71.5 pt free
            MenuBarItemSpan(minX: 980, maxX: 1020)
        ]
        let cap = MenuBarSafeAreaMonitor.symmetricWingCap(
            notchMinX: notchMinX, notchMaxX: notchMaxX, items: items, earRadius: 8, clearance: 6
        )
        #expect(cap == 43.5 - 8 - 6)
    }

    @Test("Items hidden under the camera reserve room for the » overflow chevron")
    func overflowChevron() {
        let items = [
            MenuBarItemSpan(minX: 700, maxX: 730),   // swallowed by the notch
            MenuBarItemSpan(minX: 930, maxX: 970)    // right: 81.5 pt free
        ]
        let cap = MenuBarSafeAreaMonitor.symmetricWingCap(
            notchMinX: notchMinX, notchMaxX: notchMaxX, items: items, earRadius: 8,
            clearance: 6, chevronAllowance: 24
        )
        #expect(cap == 81.5 - 24 - 8 - 6)
    }

    @Test("Crowded menu bar never yields a negative cap")
    func crowded() {
        let items = [MenuBarItemSpan(minX: 850, maxX: 880)]
        let cap = MenuBarSafeAreaMonitor.symmetricWingCap(
            notchMinX: notchMinX, notchMaxX: notchMaxX, items: items, earRadius: 8
        )
        #expect(cap == 0)
    }

    @Test("Idle wings shrink to the safe area and vanish when there is no room")
    func idleMetricsRespectCap() {
        let base = LiveActivityCenter.metrics(
            hasHardwareNotch: true, notchWidth: 185, notchHeight: 32, idleVirtualWidth: 190,
            primary: nil, secondary: nil, layout: .split, hudVisible: false, hasPeek: false,
            hasIdleContent: true, idleWingWidth: 68
        )
        #expect(base.width == CGFloat(185 + 68 * 2))

        let capped = LiveActivityCenter.metrics(
            hasHardwareNotch: true, notchWidth: 185, notchHeight: 32, idleVirtualWidth: 190,
            primary: nil, secondary: nil, layout: .split, hudVisible: false, hasPeek: false,
            hasIdleContent: true, idleWingWidth: 68, menuBarWingCap: 50
        )
        #expect(capped.width == CGFloat(185 + 50 * 2))

        let tooTight = LiveActivityCenter.metrics(
            hasHardwareNotch: true, notchWidth: 185, notchHeight: 32, idleVirtualWidth: 190,
            primary: nil, secondary: nil, layout: .split, hudVisible: false, hasPeek: false,
            hasIdleContent: true, idleWingWidth: 68, menuBarWingCap: 12
        )
        #expect(tooTight.width == CGFloat(185))
    }

    @Test("Live activities keep a legible floor; HUDs are never capped")
    func activityAndHUD() {
        let music = LiveActivityCenter.metrics(
            hasHardwareNotch: true, notchWidth: 185, notchHeight: 32, idleVirtualWidth: 190,
            primary: .music, secondary: nil, layout: .split, hudVisible: false, hasPeek: false,
            menuBarWingCap: 10
        )
        #expect(music.width == 185 + LiveActivityCenter.minActivityWing * 2)

        let hud = LiveActivityCenter.metrics(
            hasHardwareNotch: true, notchWidth: 185, notchHeight: 32, idleVirtualWidth: 190,
            primary: nil, secondary: nil, layout: .split, hudVisible: true, hasPeek: false,
            menuBarWingCap: 10
        )
        #expect(hud.width == 185 + LiveActivityCenter.hudWing * 2)
    }
}

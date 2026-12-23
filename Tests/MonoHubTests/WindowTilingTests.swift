import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Testing
@testable import MonoHub

@Suite("Window Tiling Calculations")
@MainActor
struct TileCalculationTests {
    let sampleScreen = ScreenLayout(
        bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleBounds: CGRect(x: 0, y: 25, width: 1920, height: 1055)
    )

    let currentWindow = CGRect(x: 200, y: 200, width: 800, height: 600)

    @Test("Left Half calculation")
    func testLeftHalf() {
        let result = TileCalculation.calculate(
            action: .leftHalf,
            screen: sampleScreen,
            currentFrame: currentWindow,
            options: TileOptions(),
            cycleIndex: 0
        )
        #expect(result.origin.x == 0)
        #expect(result.origin.y == 25)
        #expect(result.width == 960)
        #expect(result.height == 1055)
    }

    @Test("Right Half calculation")
    func testRightHalf() {
        let result = TileCalculation.calculate(
            action: .rightHalf,
            screen: sampleScreen,
            currentFrame: currentWindow,
            options: TileOptions(),
            cycleIndex: 0
        )
        #expect(result.origin.x == 960)
        #expect(result.origin.y == 25)
        #expect(result.width == 960)
        #expect(result.height == 1055)
    }

    @Test("Top Half calculation")
    func testTopHalf() {
        let result = TileCalculation.calculate(
            action: .topHalf,
            screen: sampleScreen,
            currentFrame: currentWindow,
            options: TileOptions(),
            cycleIndex: 0
        )
        #expect(result.origin.x == 0)
        #expect(result.origin.y == 25)
        #expect(result.width == 1920)
        #expect(result.height == 527.5)
    }

    @Test("Bottom Half calculation")
    func testBottomHalf() {
        let result = TileCalculation.calculate(
            action: .bottomHalf,
            screen: sampleScreen,
            currentFrame: currentWindow,
            options: TileOptions(),
            cycleIndex: 0
        )
        #expect(result.origin.x == 0)
        #expect(result.origin.y == 25 + 527.5)
        #expect(result.width == 1920)
        #expect(result.height == 527.5)
    }

    @Test("Maximize calculation")
    func testMaximize() {
        let result = TileCalculation.calculate(
            action: .maximize,
            screen: sampleScreen,
            currentFrame: currentWindow
        )
        #expect(result == sampleScreen.visibleBounds)
    }

    @Test("Quarters calculation")
    func testQuarters() {
        let tl = TileCalculation.calculate(action: .topLeftQuarter, screen: sampleScreen, currentFrame: currentWindow)
        let tr = TileCalculation.calculate(action: .topRightQuarter, screen: sampleScreen, currentFrame: currentWindow)
        let bl = TileCalculation.calculate(action: .bottomLeftQuarter, screen: sampleScreen, currentFrame: currentWindow)
        let br = TileCalculation.calculate(action: .bottomRightQuarter, screen: sampleScreen, currentFrame: currentWindow)

        #expect(tl.origin.x == 0)
        #expect(tl.origin.y == 25)
        #expect(tl.width == 960)
        #expect(tl.height == 527.5)

        #expect(tr.origin.x == 960)
        #expect(tr.origin.y == 25)

        #expect(bl.origin.x == 0)
        #expect(bl.origin.y == 25 + 527.5)

        #expect(br.origin.x == 960)
        #expect(br.origin.y == 25 + 527.5)
    }

    @Test("Margins and Gaps calculation")
    func testMarginsAndGaps() {
        let margin: CGFloat = 10
        let gap: CGFloat = 8

        let left = TileCalculation.calculate(
            action: .leftHalf,
            screen: sampleScreen,
            currentFrame: currentWindow,
            options: TileOptions(margin: margin, gap: gap),
            cycleIndex: 0
        )

        let right = TileCalculation.calculate(
            action: .rightHalf,
            screen: sampleScreen,
            currentFrame: currentWindow,
            options: TileOptions(margin: margin, gap: gap),
            cycleIndex: 0
        )

        #expect(left.origin.x == margin)
        #expect(left.origin.y == 25 + margin)
        #expect(left.width == 946)

        #expect(right.origin.x == margin + 950 + 4)
        #expect(right.width == 946)
        #expect(right.origin.x - left.maxX == gap)
    }

    @Test("Cycling repeated Left Half (1/2 -> 2/3 -> 1/3)")
    func testCycling() {
        let step0 = TileCalculation.calculate(action: .leftHalf, screen: sampleScreen, currentFrame: currentWindow, cycleIndex: 0)
        let step1 = TileCalculation.calculate(action: .leftHalf, screen: sampleScreen, currentFrame: currentWindow, cycleIndex: 1)
        let step2 = TileCalculation.calculate(action: .leftHalf, screen: sampleScreen, currentFrame: currentWindow, cycleIndex: 2)

        #expect(step0.width == 960)
        #expect(abs(step1.width - (1920.0 * 2.0 / 3.0)) < 0.01)
        #expect(abs(step2.width - (1920.0 / 3.0)) < 0.01)
    }

    @Test("Multi-display translation")
    func testMultiDisplayTranslation() {
        let screenA = ScreenLayout(
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleBounds: CGRect(x: 0, y: 25, width: 1920, height: 1055)
        )
        let screenB = ScreenLayout(
            bounds: CGRect(x: 1920, y: 0, width: 2560, height: 1440),
            visibleBounds: CGRect(x: 1920, y: 25, width: 2560, height: 1415)
        )

        let windowOnA = CGRect(x: 0, y: 25, width: 960, height: 1055)
        let windowOnB = TileCalculation.translate(frame: windowOnA, from: screenA, to: screenB)

        #expect(windowOnB.origin.x == 1920)
        #expect(windowOnB.origin.y == 25)
        #expect(windowOnB.width == 1280)
    }
}

@Suite("Window Tiling Snap Areas")
@MainActor
struct SnapAreaTests {
    let screen = ScreenLayout(
        bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleBounds: CGRect(x: 0, y: 25, width: 1920, height: 1055)
    )

    @Test("Pointer inside the menu bar maximizes")
    func menuBarMaximizes() {
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 960, y: 2), screen: screen) == .maximize)
    }

    @Test("Edges map to halves")
    func edgesMapToHalves() {
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 0, y: 540), screen: screen) == .leftHalf)
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 1919, y: 540), screen: screen) == .rightHalf)
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 960, y: 1079), screen: screen) == .bottomHalf)
    }

    @Test("Corners map to quarters")
    func cornersMapToQuarters() {
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 5, y: 30), screen: screen) == .topLeftQuarter)
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 1915, y: 0), screen: screen) == .topRightQuarter)
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 5, y: 1075), screen: screen) == .bottomLeftQuarter)
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 1915, y: 1075), screen: screen) == .bottomRightQuarter)
    }

    @Test("Center of the screen does not snap")
    func centerDoesNotSnap() {
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 960, y: 540), screen: screen) == nil)
    }

    @Test("Pointer outside the screen does not snap")
    func outsideDoesNotSnap() {
        #expect(SnapArea.evaluate(mousePoint: CGPoint(x: 2500, y: 540), screen: screen) == nil)
    }

    @Test("Threshold widens the edge zone")
    func thresholdWidensZone() {
        let point = CGPoint(x: 40, y: 540)
        #expect(SnapArea.evaluate(mousePoint: point, screen: screen, threshold: 25) == nil)
        #expect(SnapArea.evaluate(mousePoint: point, screen: screen, threshold: 50) == .leftHalf)
    }

    @Test("Screen lookup prefers the display containing the window center")
    func screenLookup() {
        let secondary = ScreenLayout(
            bounds: CGRect(x: 1920, y: 0, width: 2560, height: 1440),
            visibleBounds: CGRect(x: 1920, y: 25, width: 2560, height: 1415)
        )
        let layouts = [screen, secondary]
        let window = CGRect(x: 1800, y: 100, width: 800, height: 600)
        #expect(ScreenLayout.screen(for: window, in: layouts) == secondary)
        #expect(ScreenLayout.screen(containing: CGPoint(x: 100, y: 100), in: layouts) == screen)
    }
}

@Suite("Window Tiling Shortcuts")
@MainActor
struct ShortcutTests {
    private func makePreferences() -> TilePreferencesManager {
        let suiteName = "com.antigravity.monohub.tests.tile.shortcuts"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return TilePreferencesManager(defaults: defaults)
    }

    @Test("Shift alone is not a valid global shortcut")
    func shiftOnlyIsRejected() {
        #expect(!ShortcutKey(kVK_ANSI_A, [.shift]).isValidGlobalShortcut)
        #expect(!ShortcutKey(kVK_ANSI_A, []).isValidGlobalShortcut)
        #expect(ShortcutKey(kVK_ANSI_A, [.option]).isValidGlobalShortcut)
        #expect(ShortcutKey(kVK_F5, []).isValidGlobalShortcut)
    }

    @Test("Display strings follow macOS modifier order")
    func displayOrder() {
        let shortcut = ShortcutKey(kVK_LeftArrow, [.command, .shift, .option, .control])
        #expect(shortcut.displayString == "⌃⌥⇧⌘←")
    }

    @Test("Default shortcuts are unique and valid")
    func defaultsAreUnique() {
        let shortcuts = WindowAction.allCases.compactMap(\.defaultShortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
        #expect(shortcuts.allSatisfy { $0.isValidGlobalShortcut })
    }

    @Test("Assigning a used shortcut shares it with existing actions for cycling")
    func sharedShortcutAssignsToMultipleActions() {
        let prefs = makePreferences()
        let maximizeShortcut = WindowAction.maximize.defaultShortcut!

        let partners = prefs.setShortcut(maximizeShortcut, for: .almostMaximize)

        #expect(partners == [.maximize])
        #expect(prefs.shortcut(for: .maximize) == maximizeShortcut)
        #expect(prefs.shortcut(for: .almostMaximize) == maximizeShortcut)
        #expect(prefs.actions(using: maximizeShortcut) == [.maximize, .almostMaximize])
        #expect(prefs.sharedPartners(for: .maximize) == [.almostMaximize])
        #expect(prefs.sharedPartners(for: .almostMaximize) == [.maximize])
        #expect(prefs.sharedShortcutCount == 1)

        // Clearing one action leaves its partner intact
        prefs.setShortcut(nil, for: .almostMaximize)
        #expect(prefs.shortcut(for: .almostMaximize) == nil)
        #expect(prefs.shortcut(for: .maximize) == maximizeShortcut)
        #expect(prefs.sharedShortcutCount == 0)
    }

    @Test("Assigning the default shortcut drops the custom override")
    func defaultShortcutIsNotStoredAsCustom() {
        let prefs = makePreferences()
        prefs.setShortcut(ShortcutKey(kVK_ANSI_L, [.control, .option]), for: .leftHalf)
        #expect(prefs.customShortcuts[WindowAction.leftHalf.rawValue] != nil)

        prefs.setShortcut(WindowAction.leftHalf.defaultShortcut, for: .leftHalf)
        #expect(prefs.customShortcuts.isEmpty)
        #expect(prefs.disabledShortcuts.isEmpty)
    }

    @Test("Restore defaults clears custom and disabled shortcuts")
    func restoreDefaults() {
        let prefs = makePreferences()
        prefs.setShortcut(nil, for: .maximize)
        prefs.setShortcut(ShortcutKey(kVK_ANSI_L, [.control, .option]), for: .center)

        prefs.resetShortcutsToDefaults()

        #expect(prefs.shortcut(for: .maximize) == WindowAction.maximize.defaultShortcut)
        #expect(prefs.shortcut(for: .center) == WindowAction.center.defaultShortcut)
    }
}

@Suite("Window Tiling Actions")
@MainActor
struct WindowActionTests {
    @Test("Verify all WindowAction cases exist and have valid names and symbols")
    func testAllActions() {
        let all = WindowAction.allCases
        #expect(all.count >= 22)

        for action in all {
            #expect(!action.displayName.isEmpty)
            #expect(!action.sfSymbol.isEmpty)
            #expect(!action.id.isEmpty)
        }
    }

    @Test("Verify categories contain appropriate actions")
    func testCategories() {
        let halves = WindowAction.allCases.filter { $0.category == .halves }
        #expect(halves.contains(.leftHalf))
        #expect(halves.contains(.rightHalf))
        #expect(halves.contains(.topHalf))
        #expect(halves.contains(.bottomHalf))

        let quarters = WindowAction.allCases.filter { $0.category == .quarters }
        #expect(quarters.count == 4)

        let thirds = WindowAction.allCases.filter { $0.category == .thirds }
        #expect(thirds.count == 5)

        let displays = WindowAction.allCases.filter { $0.category == .displays }
        #expect(displays.contains(.nextDisplay))
        #expect(displays.contains(.previousDisplay))
    }

    @Test("Verify standard Option+Shift default shortcuts are configured")
    func testDefaultShortcuts() {
        #expect(WindowAction.leftHalf.defaultShortcut != nil)
        #expect(WindowAction.rightHalf.defaultShortcut != nil)
        #expect(WindowAction.maximize.defaultShortcut != nil)
        #expect(WindowAction.center.defaultShortcut != nil)
        #expect(WindowAction.restore.defaultShortcut != nil)

        let leftShortcut = WindowAction.leftHalf.defaultShortcut!
        #expect(leftShortcut.modifiers.contains(.option))
        #expect(leftShortcut.modifiers.contains(.shift))
        #expect(!leftShortcut.modifiers.contains(.control))

        let rightShortcut = WindowAction.rightHalf.defaultShortcut!
        #expect(rightShortcut.modifiers.contains(.option))
        #expect(rightShortcut.modifiers.contains(.shift))
        #expect(!rightShortcut.modifiers.contains(.control))
    }
}

@Suite("Window Tiling Features & Integration")
@MainActor
struct TileFeatureTests {
    let screen = ScreenLayout(
        bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleBounds: CGRect(x: 0, y: 25, width: 1920, height: 1055)
    )

    private func makePreferences(_ suffix: String = "main") -> (TilePreferencesManager, UserDefaults) {
        let suiteName = "com.antigravity.monohub.tests.tile.\(suffix)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (TilePreferencesManager(defaults: defaults), defaults)
    }

    @Test("Command names round-trip through kebab case")
    func commandNames() {
        #expect(WindowAction.topLeftQuarter.commandName == "top-left-quarter")
        for action in WindowAction.allCases {
            #expect(WindowAction(commandName: action.commandName) == action)
        }
        #expect(WindowAction(commandName: "LeftHalf") == .leftHalf)
        #expect(WindowAction(commandName: "nope") == nil)
    }

    @Test("URL commands parse actions and settings for both monotile and monohub schemes")
    func urlCommands() {
        #expect(TileURLCommand(url: URL(string: "monotile://left-half")!) == .perform(.leftHalf))
        #expect(TileURLCommand(url: URL(string: "monotile:maximize")!) == .perform(.maximize))
        #expect(TileURLCommand(url: URL(string: "monotile://settings")!) == .settings)
        #expect(TileURLCommand(url: URL(string: "monohub://tile/left-half")!) == .perform(.leftHalf))
        #expect(TileURLCommand(url: URL(string: "monohub://tile")!) == .settings)
        #expect(TileURLCommand(url: URL(string: "https://left-half")!) == nil)
        #expect(TileURLCommand(url: URL(string: "monotile://rm-rf")!) == nil)
        #expect(TileURLCommand.perform(.nextDisplay).url.absoluteString == "monotile://next-display")
    }

    @Test("Bottom edge can snap to thirds")
    func bottomEdgeThirds() {
        func area(_ x: CGFloat) -> SnapArea? {
            SnapArea.evaluate(mousePoint: CGPoint(x: x, y: 1079), screen: screen, bottomEdge: .thirds)
        }
        #expect(area(300) == .firstThird)
        #expect(area(960) == .centerThird)
        #expect(area(1600) == .lastThird)
        #expect(area(5) == .bottomLeftQuarter)
    }

    @Test("Maximize can ignore the outer margin")
    func maximizeWithoutMargin() {
        let withMargin = TileCalculation.calculate(action: .maximize, screen: screen, currentFrame: .zero, options: TileOptions(margin: 10))
        let withoutMargin = TileCalculation.calculate(action: .maximize, screen: screen, currentFrame: .zero, options: TileOptions(margin: 10, marginOnMaximize: false))
        #expect(withMargin == screen.visibleBounds.insetBy(dx: 10, dy: 10))
        #expect(withoutMargin == screen.visibleBounds)
    }

    @Test("Almost Maximize centers horizontally with full usable height")
    func configurableSizes() {
        let almost = TileCalculation.calculate(action: .almostMaximize, screen: screen, currentFrame: .zero, options: TileOptions(almostMaximizeRatio: 0.8))
        #expect(abs(almost.width - 1920 * 0.8) < 0.01)
        #expect(abs(almost.minX - 1920 * 0.1) < 0.01)
        #expect(almost.minY == screen.visibleBounds.minY)
        #expect(almost.height == screen.visibleBounds.height)
        #expect(almost.maxY == screen.visibleBounds.maxY)

        let window = CGRect(x: 500, y: 300, width: 800, height: 600)
        let moved = TileCalculation.calculate(action: .moveRight, screen: screen, currentFrame: window, options: TileOptions(step: 120))
        #expect(moved.minX == 620)
    }

    @Test("Adjacent display lookup")
    func adjacentDisplays() {
        let left = ScreenLayout(bounds: CGRect(x: -1440, y: 0, width: 1440, height: 900), visibleBounds: CGRect(x: -1440, y: 25, width: 1440, height: 875))
        let right = ScreenLayout(bounds: CGRect(x: 1920, y: 0, width: 2560, height: 1440), visibleBounds: CGRect(x: 1920, y: 25, width: 2560, height: 1415))
        let layouts = [screen, left, right]
        #expect(ScreenLayout.neighbor(of: screen, toward: .left, in: layouts) == left)
        #expect(ScreenLayout.neighbor(of: screen, toward: .right, in: layouts) == right)
        #expect(ScreenLayout.neighbor(of: right, toward: .right, in: layouts) == nil)
    }

    @Test("Directional focus picks the nearest window in that direction")
    func directionalFocus() {
        let source = CGRect(x: 800, y: 400, width: 300, height: 300)
        let candidates = [
            source,
            CGRect(x: 100, y: 400, width: 300, height: 300),
            CGRect(x: 1400, y: 420, width: 300, height: 300),
            CGRect(x: 1300, y: 900, width: 300, height: 100),
            CGRect(x: 800, y: 0, width: 300, height: 200)
        ]
        #expect(WindowNavigator.nearest(from: source, toward: .left, among: candidates) == 1)
        #expect(WindowNavigator.nearest(from: source, toward: .right, among: candidates) == 2)
        #expect(WindowNavigator.nearest(from: source, toward: .up, among: candidates) == 4)
        #expect(WindowNavigator.nearest(from: source, toward: .down, among: candidates) == 3)
        #expect(WindowNavigator.nearest(from: source, toward: .left, among: [source]) == nil)
    }

    @Test("Excluded bundle identifiers are sanitized")
    func exclusions() {
        let (prefs, _) = makePreferences()
        prefs.setExcluded(true, bundleIdentifier: "com.apple.Safari")
        prefs.setExcluded(true, bundleIdentifier: "bad id/../")
        #expect(prefs.excludedBundleIdentifiers == ["com.apple.Safari"])
        #expect(prefs.isExcluded(bundleIdentifier: "com.apple.Safari"))
        prefs.setExcluded(false, bundleIdentifier: "com.apple.Safari")
        #expect(prefs.excludedBundleIdentifiers.isEmpty)
    }

    @Test("Imported snapshots are clamped and validated")
    func snapshotImport() {
        let (prefs, _) = makePreferences()
        let shiftOnly = ShortcutKey(kVK_ANSI_A, [.shift])
        let duplicate = WindowAction.leftHalf.defaultShortcut!
        var snapshot = PreferencesSnapshot()
        snapshot.outerMargin = 999
        snapshot.snapThreshold = -5
        snapshot.repeatBehavior = "bogus"
        snapshot.customShortcuts = ["center": shiftOnly, "maximize": duplicate, "unknownAction": duplicate]
        snapshot.excludedBundleIdentifiers = ["com.example.app", "../../etc"]

        prefs.apply(snapshot)

        #expect(prefs.outerMargin == TilePreferencesManager.marginRange.upperBound)
        #expect(prefs.snapThreshold == TilePreferencesManager.snapThresholdRange.lowerBound)
        #expect(prefs.repeatBehavior == .cycleSizes)
        #expect(prefs.shortcut(for: .center) == WindowAction.center.defaultShortcut)
        #expect(prefs.shortcut(for: .leftHalf) == duplicate)
        #expect(prefs.shortcut(for: .maximize) == duplicate)
        #expect(prefs.actions(using: duplicate) == [.leftHalf, .maximize])
        #expect(prefs.excludedBundleIdentifiers == ["com.example.app"])
    }

    @Test("Export and import round-trip through a private file")
    func backupRoundTrip() throws {
        let (source, _) = makePreferences()
        source.outerMargin = 12
        source.setShortcut(ShortcutKey(kVK_ANSI_L, [.control, .option]), for: .center)
        source.setExcluded(true, bundleIdentifier: "com.apple.Notes")

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("monohub-tile-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try SettingsBackup.export(source, to: url)

        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.int16Value == 0o600)

        let (target, _) = makePreferences("target")
        try SettingsBackup.importSettings(into: target, from: url)
        #expect(target.outerMargin == 12)
        #expect(target.shortcut(for: .center) == ShortcutKey(kVK_ANSI_L, [.control, .option]))
        #expect(target.excludedBundleIdentifiers == ["com.apple.Notes"])
    }

    @Test("Menu bar visibility preference persists and roundtrips")
    func menuBarVisibilityPreference() {
        let (prefs, defaults) = makePreferences("source")
        #expect(prefs.showMenuBarIcon == false)

        prefs.showMenuBarIcon = true
        #expect(defaults.bool(forKey: "MonoHub_Tile_showMenuBarIcon") == true)

        var snapshot = prefs.snapshot()
        #expect(snapshot.showMenuBarIcon == true)

        let (target, _) = makePreferences("target")
        #expect(target.showMenuBarIcon == false)
        target.apply(snapshot)
        #expect(target.showMenuBarIcon == true)

        snapshot.showMenuBarIcon = false
        target.apply(snapshot)
        #expect(target.showMenuBarIcon == false)
    }
}

@Suite("Window Tiling Lifecycle")
@MainActor
struct TilingLifecycleTests {
    @Test("Deactivating an inactive module is a no-op")
    func deactivateWhileInactive() {
        #expect(!TilingFeature.isActive)
        TilingFeature.deactivate()
        TilingFeature.deactivate()
        #expect(!TilingFeature.isActive)
        #expect(!ModifierDragManager.shared.isRunning)
    }

    @Test("Releasing the snap preview without showing it is safe")
    func releaseSnapPreview() {
        SnapPreviewPanel.release()
        SnapPreviewPanel.release()
    }

    @Test("Mouse tracking is only needed when snapping or size restoration is on")
    func mouseTrackingNeeded() {
        let suite = "com.antigravity.monohub.tests.tile.tracking"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = TilePreferencesManager(defaults: defaults)
        prefs.isSnapEnabled = false
        prefs.restoresSizeOnDrag = false
        #expect(!prefs.isMouseTrackingNeeded)
        prefs.restoresSizeOnDrag = true
        #expect(prefs.isMouseTrackingNeeded)
    }

    @Test("Repeating Left/Right Half (⌥⇧H / ⌥⇧L) traverses across adjacent monitors")
    func crossMonitorTraversalOnRepeat() {
        let leftScreen = ScreenLayout(
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleBounds: CGRect(x: 0, y: 0, width: 1920, height: 1055)
        )
        let rightScreen = ScreenLayout(
            bounds: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
            visibleBounds: CGRect(x: 1920, y: 0, width: 1920, height: 1055)
        )
        let layouts = [leftScreen, rightScreen]
        let options = TileOptions(margin: 0, gap: 0)

        // Start in center of right screen
        let initialFrame = CGRect(x: 2200, y: 100, width: 1200, height: 800)

        // 1st ⌥⇧H -> Not at left edge yet, so traversalTarget is nil and calculate places it on Left half of right screen
        #expect(TileCalculation.traversalTarget(
            for: .leftHalf,
            frame: initialFrame,
            screen: rightScreen,
            layouts: layouts,
            options: options,
            wasJustApplied: false
        ) == nil)
        let step1Rect = TileCalculation.calculate(
            action: .leftHalf,
            screen: rightScreen,
            currentFrame: initialFrame,
            options: options,
            cycleIndex: 0
        )
        #expect(step1Rect.minX == 1920)
        #expect(step1Rect.width == 960)

        // 2nd ⌥⇧H (already at left edge of right screen) -> Crosses to Right half of left screen
        guard let step2 = TileCalculation.traversalTarget(
            for: .leftHalf,
            frame: step1Rect,
            screen: rightScreen,
            layouts: layouts,
            options: options,
            wasJustApplied: true
        ) else {
            Issue.record("Expected step 2 target on adjacent monitor")
            return
        }
        #expect(step2.1 == leftScreen)
        #expect(step2.0.minX == 960)
        #expect(step2.0.width == 960)

        // 3rd ⌥⇧H (now on right half of left screen) -> Moves to Left half of left screen
        #expect(TileCalculation.traversalTarget(
            for: .leftHalf,
            frame: step2.0,
            screen: step2.1,
            layouts: layouts,
            options: options,
            wasJustApplied: false
        ) == nil)
        let step3Rect = TileCalculation.calculate(
            action: .leftHalf,
            screen: step2.1,
            currentFrame: step2.0,
            options: options,
            cycleIndex: 0
        )
        #expect(step3Rect.minX == 0)
        #expect(step3Rect.width == 960)
    }

    @Test("Window at screen edge but not in target format adjusts on current monitor before traversing")
    func adjustsToFormatBeforeCrossMonitorTraversal() {
        let leftScreen = ScreenLayout(
            bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleBounds: CGRect(x: 0, y: 0, width: 1920, height: 1055)
        )
        let rightScreen = ScreenLayout(
            bounds: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
            visibleBounds: CGRect(x: 1920, y: 0, width: 1920, height: 1055)
        )
        let layouts = [leftScreen, rightScreen]
        let options = TileOptions(margin: 0, gap: 0)

        // Window on the left edge of rightScreen, but shorter and narrower than leftHalf
        let nonStandardLeft = CGRect(x: 1920, y: 120, width: 650, height: 600)
        #expect(TileCalculation.traversalTarget(
            for: .leftHalf,
            frame: nonStandardLeft,
            screen: rightScreen,
            layouts: layouts,
            options: options,
            wasJustApplied: false
        ) == nil)

        // Window in topLeftQuarter on rightScreen when leftHalf is triggered -> should snap to leftHalf first
        let quarterLeft = TileCalculation.calculate(action: .topLeftQuarter, screen: rightScreen, currentFrame: nonStandardLeft, options: options)
        #expect(TileCalculation.traversalTarget(
            for: .leftHalf,
            frame: quarterLeft,
            screen: rightScreen,
            layouts: layouts,
            options: options,
            wasJustApplied: false
        ) == nil)

        // Window in firstThird on rightScreen when leftHalf is triggered -> should snap to leftHalf first
        let firstThird = TileCalculation.calculate(action: .firstThird, screen: rightScreen, currentFrame: nonStandardLeft, options: options)
        #expect(TileCalculation.traversalTarget(
            for: .leftHalf,
            frame: firstThird,
            screen: rightScreen,
            layouts: layouts,
            options: options,
            wasJustApplied: false
        ) == nil)

        // Window on right edge of leftScreen with non-standard height -> should snap to rightHalf first
        let nonStandardRight = CGRect(x: 1920 - 700, y: 80, width: 700, height: 500)
        #expect(TileCalculation.traversalTarget(
            for: .rightHalf,
            frame: nonStandardRight,
            screen: leftScreen,
            layouts: layouts,
            options: options,
            wasJustApplied: false
        ) == nil)

        // Once snapped to full leftHalf, triggering leftHalf traverses to leftScreen's rightHalf
        let fullLeftHalf = TileCalculation.calculate(action: .leftHalf, screen: rightScreen, currentFrame: nonStandardLeft, options: options)
        let traversed = TileCalculation.traversalTarget(
            for: .leftHalf,
            frame: fullLeftHalf,
            screen: rightScreen,
            layouts: layouts,
            options: options,
            wasJustApplied: false
        )
        #expect(traversed?.1 == leftScreen)
        #expect(traversed?.0 == TileCalculation.calculate(action: .rightHalf, screen: leftScreen, currentFrame: fullLeftHalf, options: options))
    }
}

@Suite("Window Tiling Smart Focus & MRU Queue")
@MainActor
struct SmartFocusQueueTests {
    private func makeRef(_ id: CGWindowID, app: String = "App", display: Int = 0, bounds: CGRect = CGRect(x: 0, y: 0, width: 800, height: 600)) -> FocusWindowRef {
        FocusWindowRef(windowID: id, pid: pid_t(100 + id), appName: app, title: "Win \(id)", bounds: bounds, displayIndex: display)
    }

    @Test("Switch to last window toggles back-and-forth between the two most recent windows")
    func backAndForthToggle() {
        let a = makeRef(1, app: "Xcode")
        let b = makeRef(2, app: "Safari")
        let c = makeRef(3, app: "Terminal")
        let live = [a, b, c]

        var queue = FocusQueue()
        queue.recordFocus(c)
        queue.recordFocus(b)
        queue.recordFocus(a)

        // From A -> switches to B
        let first = queue.switchToLastWindow(currentID: a.windowID, liveWindows: live, scope: .allDisplays, currentDisplayIndex: 0)
        #expect(first?.target.windowID == b.windowID)

        // From B -> switches back to A
        let second = queue.switchToLastWindow(currentID: b.windowID, liveWindows: live, scope: .allDisplays, currentDisplayIndex: 0)
        #expect(second?.target.windowID == a.windowID)
    }

    @Test("Switch to last window gracefully falls back to next live window when previous window closed")
    func deadPreviousWindowFallback() {
        let a = makeRef(1, app: "Xcode")
        let b = makeRef(2, app: "Safari")
        let c = makeRef(3, app: "Terminal")

        var queue = FocusQueue()
        queue.recordFocus(c)
        queue.recordFocus(b)
        queue.recordFocus(a)

        // Window B was closed; only A and C remain live
        let result = queue.switchToLastWindow(currentID: a.windowID, liveWindows: [a, c], scope: .allDisplays, currentDisplayIndex: 0)
        #expect(result?.target.windowID == c.windowID)
    }

    @Test("Session-aware queue stepping traverses entire queue without oscillating and commits on settle")
    func sessionSteppingAndCommit() {
        let a = makeRef(1, app: "Xcode")
        let b = makeRef(2, app: "Safari")
        let c = makeRef(3, app: "Terminal")
        let d = makeRef(4, app: "Slack")
        let live = [a, b, c, d]

        var queue = FocusQueue(sessionTimeout: 1.25)
        let t0 = Date(timeIntervalSince1970: 1000)
        queue.recordFocus(d, now: t0)
        queue.recordFocus(c, now: t0.addingTimeInterval(1))
        queue.recordFocus(b, now: t0.addingTimeInterval(2))
        queue.recordFocus(a, now: t0.addingTimeInterval(3))

        // Rapid step 1: A -> B (index 1)
        let s1 = queue.step(direction: 1, currentID: a.windowID, liveWindows: live, scope: .allDisplays, currentDisplayIndex: 0, now: t0.addingTimeInterval(10))
        #expect(s1?.target.windowID == b.windowID)
        #expect(s1?.selectedIndex == 1)

        // OS notifies focus changed to B during session -> must NOT corrupt snapshot
        queue.recordFocus(b, now: t0.addingTimeInterval(10.05))

        // Rapid step 2: B -> C (index 2), NOT ping-ponging back to A
        let s2 = queue.step(direction: 1, currentID: b.windowID, liveWindows: live, scope: .allDisplays, currentDisplayIndex: 0, now: t0.addingTimeInterval(10.3))
        #expect(s2?.target.windowID == c.windowID)
        #expect(s2?.selectedIndex == 2)

        // Rapid step backward: C -> B (index 1)
        let s3 = queue.step(direction: -1, currentID: c.windowID, liveWindows: live, scope: .allDisplays, currentDisplayIndex: 0, now: t0.addingTimeInterval(10.5))
        #expect(s3?.target.windowID == b.windowID)
        #expect(s3?.selectedIndex == 1)

        // Rapid step forward x2: B -> C -> D (index 3)
        _ = queue.step(direction: 1, currentID: b.windowID, liveWindows: live, scope: .allDisplays, currentDisplayIndex: 0, now: t0.addingTimeInterval(10.7))
        let s5 = queue.step(direction: 1, currentID: c.windowID, liveWindows: live, scope: .allDisplays, currentDisplayIndex: 0, now: t0.addingTimeInterval(10.9))
        #expect(s5?.target.windowID == d.windowID)
        #expect(s5?.selectedIndex == 3)

        // Commit session -> D becomes index 0, A stays immediately behind at index 1
        let landed = queue.commitSession()
        #expect(landed?.windowID == d.windowID)
        #expect(queue.entries.first?.windowID == d.windowID)
        #expect(queue.entries.dropFirst().first?.windowID == a.windowID)
    }

    @Test("Current-display focus scope restricts queue switching to the active monitor")
    func currentDisplayScopeFiltering() {
        let d0A = makeRef(1, app: "Xcode", display: 0)
        let d1B = makeRef(2, app: "Safari", display: 1)
        let d0C = makeRef(3, app: "Terminal", display: 0)
        let live = [d0A, d1B, d0C]

        var queue = FocusQueue()
        queue.recordFocus(d0C)
        queue.recordFocus(d1B)
        queue.recordFocus(d0A)

        let scoped = queue.switchToLastWindow(currentID: d0A.windowID, liveWindows: live, scope: .currentDisplay, currentDisplayIndex: 0)
        #expect(scoped?.target.windowID == d0C.windowID)
    }

    @Test("Smart directional focus uses MRU recency to break ties among stacked adjacent windows")
    func directionalFocusMRUTieBreaker() {
        // Tall Left Half window next to stacked Top-Right and Bottom-Right quarters
        let leftHalf = CGRect(x: 0, y: 25, width: 960, height: 1055)
        let topRight = CGRect(x: 960, y: 25, width: 960, height: 527)
        let bottomRight = CGRect(x: 960, y: 552, width: 960, height: 528)

        // Bottom-Right was more recently used (rank 1) than Top-Right (rank 2)
        let candidates = [
            WindowNavigationCandidate(windowID: 1, bounds: leftHalf, mruRank: 0),
            WindowNavigationCandidate(windowID: 2, bounds: topRight, mruRank: 2),
            WindowNavigationCandidate(windowID: 3, bounds: bottomRight, mruRank: 1)
        ]

        let chosen = WindowNavigator.smartNearest(from: leftHalf, toward: .right, among: candidates, sourceWindowID: 1)
        #expect(chosen == 2) // index 2 = Bottom-Right (windowID 3)
    }

    @Test("Smart directional focus handles partially overlapping windows and wrap-around")
    func directionalOverlapAndWrapAround() {
        let left = CGRect(x: 0, y: 100, width: 900, height: 700)
        let overlappingRight = CGRect(x: 650, y: 120, width: 900, height: 700)
        let candidates = [
            WindowNavigationCandidate(windowID: 1, bounds: left, mruRank: 0),
            WindowNavigationCandidate(windowID: 2, bounds: overlappingRight, mruRank: 1)
        ]

        let rightIndex = WindowNavigator.smartNearest(from: left, toward: .right, among: candidates, sourceWindowID: 1)
        #expect(rightIndex == 1)

        // No window to the left of `left` -> wrapAround picks rightmost (`overlappingRight`)
        #expect(WindowNavigator.smartNearest(from: left, toward: .left, among: candidates, sourceWindowID: 1) == nil)
        let wrapped = WindowNavigator.wrapAround(from: left, toward: .left, among: candidates, sourceWindowID: 1)
        #expect(wrapped == 1)
    }

    @Test("Smart focus preferences persist and round-trip through PreferencesSnapshot")
    func smartFocusPreferencesRoundTrip() {
        let suiteSource = "com.antigravity.monohub.tests.tile.smartfocus.source"
        let suiteTarget = "com.antigravity.monohub.tests.tile.smartfocus.target"
        let sourceDefaults = UserDefaults(suiteName: suiteSource)!
        let targetDefaults = UserDefaults(suiteName: suiteTarget)!
        sourceDefaults.removePersistentDomain(forName: suiteSource)
        targetDefaults.removePersistentDomain(forName: suiteTarget)
        defer {
            sourceDefaults.removePersistentDomain(forName: suiteSource)
            targetDefaults.removePersistentDomain(forName: suiteTarget)
        }

        let source = TilePreferencesManager(defaults: sourceDefaults)
        source.focusScope = .currentDisplay
        source.directionalFocusFallback = .wrapAround
        source.showFocusHUD = false
        source.warpCursorOnFocus = true

        let snapshot = source.snapshot()
        let target = TilePreferencesManager(defaults: targetDefaults)
        target.apply(snapshot)

        #expect(target.focusScope == .currentDisplay)
        #expect(target.directionalFocusFallback == .wrapAround)
        #expect(target.showFocusHUD == false)
        #expect(target.warpCursorOnFocus == true)
    }

    @Test("FocusQueuePanel release without presentation is safe")
    func releaseFocusQueuePanel() {
        FocusQueuePanel.release()
        FocusQueuePanel.release()
    }
}

@Suite("Window Tiling Shared Shortcut Cycling")
@MainActor
struct SharedShortcutCyclingTests {
    let screen = ScreenLayout(
        bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleBounds: CGRect(x: 0, y: 25, width: 1920, height: 1055)
    )

    let options = TileOptions(margin: 0, gap: 0, step: 50, almostMaximizeRatio: 0.9, marginOnMaximize: true)

    @Test("Toggles back and forth between Maximize and Almost Maximize")
    func togglesBetweenMaximizeAndAlmostMaximize() {
        let actions: [WindowAction] = [.maximize, .almostMaximize]
        let randomFrame = CGRect(x: 200, y: 200, width: 800, height: 600)

        // 1st press on untiled window -> Maximize
        let first = SharedShortcutResolver.nextAction(
            from: actions,
            currentFrame: randomFrame,
            screen: screen,
            options: options
        )
        #expect(first == .maximize)

        let maximizedFrame = TileCalculation.calculate(action: .maximize, screen: screen, currentFrame: randomFrame, options: options)

        // 2nd press while maximized -> Almost Maximize
        let second = SharedShortcutResolver.nextAction(
            from: actions,
            currentFrame: maximizedFrame,
            screen: screen,
            options: options,
            lastAction: .maximize,
            sameWindow: true
        )
        #expect(second == .almostMaximize)

        let almostFrame = TileCalculation.calculate(action: .almostMaximize, screen: screen, currentFrame: maximizedFrame, options: options)

        // 3rd press while almost maximized -> back to Maximize
        let third = SharedShortcutResolver.nextAction(
            from: actions,
            currentFrame: almostFrame,
            screen: screen,
            options: options,
            lastAction: .almostMaximize,
            sameWindow: true
        )
        #expect(third == .maximize)
    }

    @Test("State-aware toggle on a different window already maximized jumps straight to Almost Maximize")
    func stateAwareToggleOnDifferentWindow() {
        let actions: [WindowAction] = [.maximize, .almostMaximize]
        let maximizedFrame = TileCalculation.calculate(action: .maximize, screen: screen, currentFrame: .zero, options: options)

        let next = SharedShortcutResolver.nextAction(
            from: actions,
            currentFrame: maximizedFrame,
            screen: screen,
            options: options,
            lastAction: nil,
            sameWindow: false
        )
        #expect(next == .almostMaximize)
    }

    @Test("Three-action shared shortcut cycles through all three states and wraps around")
    func threeWayCycle() {
        let actions: [WindowAction] = [.firstThird, .centerThird, .lastThird]
        let f1 = TileCalculation.calculate(action: .firstThird, screen: screen, currentFrame: .zero, options: options)
        let f2 = TileCalculation.calculate(action: .centerThird, screen: screen, currentFrame: .zero, options: options)
        let f3 = TileCalculation.calculate(action: .lastThird, screen: screen, currentFrame: .zero, options: options)

        #expect(SharedShortcutResolver.nextAction(from: actions, currentFrame: f1, screen: screen, options: options, lastAction: .firstThird, sameWindow: true) == .centerThird)
        #expect(SharedShortcutResolver.nextAction(from: actions, currentFrame: f2, screen: screen, options: options, lastAction: .centerThird, sameWindow: true) == .lastThird)
        #expect(SharedShortcutResolver.nextAction(from: actions, currentFrame: f3, screen: screen, options: options, lastAction: .lastThird, sameWindow: true) == .firstThird)
    }

    @Test("Non-geometric actions like Restore still toggle cleanly on the same window")
    func nonGeometricToggle() {
        let actions: [WindowAction] = [.maximize, .restore]
        let originalFrame = CGRect(x: 150, y: 150, width: 900, height: 650)
        let maximizedFrame = TileCalculation.calculate(action: .maximize, screen: screen, currentFrame: originalFrame, options: options)

        #expect(SharedShortcutResolver.nextAction(from: actions, currentFrame: maximizedFrame, screen: screen, options: options, lastAction: .maximize, sameWindow: true) == .restore)
        #expect(SharedShortcutResolver.nextAction(from: actions, currentFrame: originalFrame, screen: screen, options: options, lastAction: .restore, sameWindow: true) == .maximize)
    }

    @Test("Backup export and import preserve shared shortcuts")
    func backupPreservesSharedShortcuts() throws {
        let suiteSource = "com.antigravity.monohub.tests.tile.shared.source"
        let suiteTarget = "com.antigravity.monohub.tests.tile.shared.target"
        let sourceDefaults = UserDefaults(suiteName: suiteSource)!
        let targetDefaults = UserDefaults(suiteName: suiteTarget)!
        sourceDefaults.removePersistentDomain(forName: suiteSource)
        targetDefaults.removePersistentDomain(forName: suiteTarget)
        defer {
            sourceDefaults.removePersistentDomain(forName: suiteSource)
            targetDefaults.removePersistentDomain(forName: suiteTarget)
        }

        let source = TilePreferencesManager(defaults: sourceDefaults)
        let sharedCombo = ShortcutKey(kVK_Return, .optionShift)
        source.setShortcut(sharedCombo, for: .maximize)
        source.setShortcut(sharedCombo, for: .almostMaximize)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("monohub-shared-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try SettingsBackup.export(source, to: url)

        let target = TilePreferencesManager(defaults: targetDefaults)
        try SettingsBackup.importSettings(into: target, from: url)

        #expect(target.actions(using: sharedCombo) == [.maximize, .almostMaximize])
        #expect(target.sharedShortcutCount == 1)
    }

    @Test("Sleep and lock suspension while inactive is a safe no-op")
    func powerSuspensionWhileInactive() {
        #expect(!TilingFeature.isActive)
        TilingFeature.suspendForSleepOrLock()
        TilingFeature.resumeFromSleepOrLock()
        #expect(!TilingFeature.isSuspendedForPower)
    }
}

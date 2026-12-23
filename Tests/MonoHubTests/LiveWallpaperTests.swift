import CoreGraphics
import Foundation
import Metal
import Testing
@testable import MonoHub

@Suite("LiveWallpaper")
struct LiveWallpaperTests {
    @Test("LiveWallpaper feature is opt-in by default")
    @MainActor
    func featureIsOptIn() {
        #expect(!HubFeature.liveWallpaper.isEnabledByDefault)
        #expect(SidebarItem.liveWallpaper.feature == .liveWallpaper)
    }

    @Test("SmartPause evaluates lock, sleep, low power, thermal, battery, and occlusion policies")
    func powerEvaluatorDecisions() {
        let policy = WallpaperPowerPolicy(
            pauseWhenOccluded: true,
            occlusionCoverageThreshold: 0.85,
            pauseOnlyOccludedDisplay: true,
            pauseInLowPowerMode: true,
            batteryBehavior: .pauseBelowThreshold,
            batteryPauseThresholdPercent: 30,
            pauseOnThermalPressure: true,
            pauseOnScreenLockOrSleep: true,
            videoPlaybackRate: 1.0
        )

        // Nominal AC power, unobstructed
        let playing = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: policy,
            snapshot: PowerEnvironmentSnapshot(),
            baseShaderFPS: 24
        )
        #expect(playing.shouldPlay)
        #expect(playing.reason == .playing)
        #expect(playing.effectiveShaderFPS == 24)

        // Manual pause
        let manual = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: policy,
            snapshot: PowerEnvironmentSnapshot(isUserPaused: true),
            baseShaderFPS: 24
        )
        #expect(!manual.shouldPlay)
        #expect(manual.reason == .userPaused)

        // Screen locked
        let locked = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: policy,
            snapshot: PowerEnvironmentSnapshot(isScreenLocked: true),
            baseShaderFPS: 24
        )
        #expect(!locked.shouldPlay)
        #expect(locked.reason == .screenLocked)

        // Low Power Mode
        let lowPower = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: policy,
            snapshot: PowerEnvironmentSnapshot(isLowPowerMode: true),
            baseShaderFPS: 24
        )
        #expect(!lowPower.shouldPlay)
        #expect(lowPower.reason == .lowPowerMode)

        // Thermal pressure
        let thermal = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: policy,
            snapshot: PowerEnvironmentSnapshot(thermalState: .serious),
            baseShaderFPS: 24
        )
        #expect(!thermal.shouldPlay)
        #expect(thermal.reason == .thermalPressure)

        // Battery below threshold
        let lowBatt = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: policy,
            snapshot: PowerEnvironmentSnapshot(isOnBattery: true, batteryPercent: 25),
            baseShaderFPS: 24
        )
        #expect(!lowBatt.shouldPlay)
        #expect(lowBatt.reason == .batteryBelowThreshold)

        // Battery throttle mode
        var throttlePolicy = policy
        throttlePolicy.batteryBehavior = .throttleOnBattery
        let throttled = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: throttlePolicy,
            snapshot: PowerEnvironmentSnapshot(isOnBattery: true, batteryPercent: 75),
            baseShaderFPS: 30
        )
        #expect(throttled.shouldPlay)
        #expect(throttled.effectiveRate == 0.75)
        #expect(throttled.effectiveShaderFPS == 15)

        // Per-display independent occlusion
        let snapOccluded = PowerEnvironmentSnapshot(
            occludedDisplayIDs: ["display-1"],
            anyDisplayOccluded: true
        )
        let d1 = WallpaperPowerEvaluator.evaluate(
            displayID: "display-1",
            policy: policy,
            snapshot: snapOccluded,
            baseShaderFPS: 24
        )
        let d2 = WallpaperPowerEvaluator.evaluate(
            displayID: "display-2",
            policy: policy,
            snapshot: snapOccluded,
            baseShaderFPS: 24
        )
        #expect(d1.reason == .occludedByWindow)
        #expect(d2.reason == .playing)
    }

    @Test("Occlusion detector detects single maximized window and side-by-side tiled coverage")
    func occlusionDetectionMath() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        let smallWindow = CGRect(x: 100, y: 100, width: 600, height: 400)
        #expect(!SmartPauseMonitor.isDisplayOccluded(displayFrame: screen, windowRects: [smallWindow], threshold: 0.85))

        let maximized = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        #expect(SmartPauseMonitor.isDisplayOccluded(displayFrame: screen, windowRects: [maximized], threshold: 0.85))

        let leftHalf = CGRect(x: 0, y: 0, width: 960, height: 1080)
        let rightHalf = CGRect(x: 960, y: 0, width: 960, height: 1080)
        #expect(SmartPauseMonitor.isDisplayOccluded(displayFrame: screen, windowRects: [leftHalf, rightHalf], threshold: 0.85))
    }

    @Test("Catalog parsers decode Aerial JSON, MonoHub JSON, Pexels, and Pixabay feeds")
    func catalogParsers() {
        let aerialSource = WallpaperSource(
            id: "test-aerial",
            name: "Aerial Test",
            kind: .aerialJSON,
            endpointURL: "https://example.com/entries.json",
            preferredQuality: .hd1080
        )
        let aerialJSON = """
        {
          "assets": [
            {
              "id": "a1",
              "accessibilityLabel": "San Francisco Bay",
              "timeOfDay": "day",
              "url-1080-SDR": "http://example.com/sf_1080.mov",
              "url-4K-SDR": "https://example.com/sf_4k.mov"
            }
          ]
        }
        """.data(using: .utf8)!
        let parsedAerial = WallpaperCatalogService.parseAerialJSON(data: aerialJSON, source: aerialSource)
        #expect(parsedAerial.count == 1)
        #expect(parsedAerial.first?.title == "San Francisco Bay")
        #expect(parsedAerial.first?.videoURL == "https://example.com/sf_1080.mov")

        let customSource = WallpaperSource(
            id: "test-custom",
            name: "Custom Feed",
            kind: .monoHubJSON,
            endpointURL: "https://example.com/feed.json"
        )
        let customJSON = """
        [
          {
            "id": "c1",
            "title": "Neon Rain",
            "videoURL": "https://example.com/neon.mp4",
            "category": "Cyberpunk",
            "resolution": "4K",
            "codec": "HEVC"
          }
        ]
        """.data(using: .utf8)!
        let parsedCustom = WallpaperCatalogService.parseMonoHubJSON(data: customJSON, source: customSource)
        #expect(parsedCustom.count == 1)
        #expect(parsedCustom.first?.title == "Neon Rain")
        #expect(parsedCustom.first?.codecLabel == "HEVC")

        let pexelsSource = WallpaperSource(
            id: "test-pexels",
            name: "Pexels",
            kind: .pexelsAPI,
            endpointURL: "https://api.pexels.com/videos/search"
        )
        let pexelsJSON = """
        {
          "videos": [
            {
              "id": 42,
              "duration": 15,
              "image": "https://example.com/thumb.jpg",
              "user": { "name": "Jane" },
              "video_files": [
                { "width": 1920, "height": 1080, "file_type": "video/mp4", "link": "https://example.com/1080.mp4" }
              ]
            }
          ]
        }
        """.data(using: .utf8)!
        let parsedPexels = WallpaperCatalogService.parsePexelsJSON(data: pexelsJSON, source: pexelsSource)
        #expect(parsedPexels.count == 1)
        #expect(parsedPexels.first?.videoURL == "https://example.com/1080.mp4")

        let pixabaySource = WallpaperSource(
            id: "test-pixabay",
            name: "Pixabay",
            kind: .pixabayAPI,
            endpointURL: "https://pixabay.com/api/videos/"
        )
        let pixabayJSON = """
        {
          "hits": [
            {
              "id": 99,
              "tags": "ocean waves",
              "duration": 12,
              "videos": {
                "medium": { "url": "https://example.com/ocean.mp4", "width": 1920, "height": 1080 }
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let parsedPixabay = WallpaperCatalogService.parsePixabayJSON(data: pixabayJSON, source: pixabaySource)
        #expect(parsedPixabay.count == 1)
        #expect(parsedPixabay.first?.videoURL == "https://example.com/ocean.mp4")
    }

    @Test("Built-in Metal shader library compiles all 5 fragment presets")
    func metalShadersCompile() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            return
        }
        let library = try device.makeLibrary(source: MetalShaderLibrarySource.mslSource, options: nil)
        #expect(library.makeFunction(name: "fullscreenVertex") != nil)
        for preset in MetalShaderPresetID.allCases {
            #expect(library.makeFunction(name: preset.fragmentFunctionName) != nil)
        }
    }

    @Test("WallpaperLibraryStore persists sources and edited state cleanly")
    func libraryStorePersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonoHubLiveWallpaperTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = WallpaperLibraryStore(baseDirectory: tempDir)
        var state = LiveWallpaperPersistedState()
        state.sources.append(WallpaperSource(
            id: "custom-1",
            name: "My Custom Feed",
            kind: .monoHubJSON,
            endpointURL: "https://example.com/my.json"
        ))
        state.shaderConfig.fpsCap = 15
        state.powerPolicy.batteryPauseThresholdPercent = 40

        store.saveState(state)
        let loaded = store.loadState()

        #expect(loaded.sources.contains(where: { $0.id == "custom-1" && $0.name == "My Custom Feed" }))
        #expect(loaded.shaderConfig.fpsCap == 15)
        #expect(loaded.powerPolicy.batteryPauseThresholdPercent == 40)
    }

    @Test("Disabling Metal shaders clears shader items and shader default assignment")
    @MainActor
    func metalShadersToggle() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonoHubLiveWallpaperMetalToggle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = WallpaperEngine(store: WallpaperLibraryStore(baseDirectory: tempDir))
        #expect(engine.metalShadersEnabled)
        #expect(engine.shaderItems.count == MetalShaderPresetID.allCases.count)

        engine.metalShadersEnabled = false
        #expect(engine.shaderItems.isEmpty)
        #expect(engine.defaultWallpaperID == WallpaperEngine.noneWallpaperID)
    }

    @Test("Deactivating LiveWallpaperFeature closes gate and stops engine completely")
    @MainActor
    func zeroCostTeardownInvariant() {
        LiveWallpaperFeature.deactivate()
        #expect(!LiveWallpaperGate.isOpen)
        #expect(!WallpaperEngine.shared.isRunning)
        #expect(WallpaperEngine.shared.displayDecisions.isEmpty)
    }

    @Test("Tab reordering updates order and resets to defaults cleanly")
    @MainActor
    func tabOrderManagement() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonoHubLiveWallpaperTabs-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = WallpaperEngine(store: WallpaperLibraryStore(baseDirectory: tempDir))
        #expect(engine.tabOrder == LiveWallpaperSubTab.allCases)

        engine.moveTab(.catalog, before: .library)
        #expect(engine.tabOrder.first == .catalog)

        engine.moveTab(.catalog, offset: 1)
        #expect(engine.tabOrder[1] == .catalog)

        engine.resetTabOrder()
        #expect(engine.tabOrder == LiveWallpaperSubTab.allCases)
    }

    @Test("Internet Archive parser decodes public pixel/retro loops with thumbnails")
    func archiveOrgParser() {
        let source = WallpaperSource(
            id: "test-archive",
            name: "Internet Archive",
            kind: .archiveOrg,
            endpointURL: "https://archive.org/advancedsearch.php",
            defaultCategory: "Pixel & Retro"
        )
        let json = """
        {
          "response": {
            "docs": [
              { "identifier": "yellowpixelmanvjloop", "title": "Yellow Pixel Man VJ Loop", "runtime": "00:20", "item_size": 12000000 },
              { "identifier": "longpodcast99", "title": "Cyberpunk Podcast Episode 12", "runtime": "45:00", "item_size": 400000000 }
            ]
          }
        }
        """.data(using: .utf8)!
        let parsed = WallpaperCatalogService.parseArchiveOrgJSON(data: json, source: source)
        #expect(parsed.count == 1)
        #expect(parsed.first?.videoURL == "archive-id://yellowpixelmanvjloop")
        #expect(parsed.first?.thumbnailURL == "https://archive.org/services/img/yellowpixelmanvjloop")
        #expect(parsed.first?.durationSeconds == 20.0)
    }

    @Test("WallpaperMediaGuard filters out long, oversized, portrait, and non-wallpaper entries")
    func mediaGuardFiltering() {
        #expect(WallpaperMediaGuard.isSuitableLoop(title: "Ocean Waves Loop", durationSeconds: 25, sizeBytes: 18_000_000, width: 1920, height: 1080))
        #expect(!WallpaperMediaGuard.isSuitableLoop(title: "Long Documentary", durationSeconds: 240, sizeBytes: 18_000_000, width: 1920, height: 1080))
        #expect(!WallpaperMediaGuard.isSuitableLoop(title: "Huge File", durationSeconds: 30, sizeBytes: 300_000_000, width: 3840, height: 2160))
        #expect(!WallpaperMediaGuard.isSuitableLoop(title: "Portrait Phone Clip", durationSeconds: 15, sizeBytes: 8_000_000, width: 1080, height: 1920))
        #expect(!WallpaperMediaGuard.isSuitableLoop(title: "Space Briefing Episode 4", durationSeconds: 20, sizeBytes: 10_000_000, width: 1920, height: 1080))
        #expect(WallpaperMediaGuard.parseRuntimeSeconds("01:15") == 75.0)
        #expect(WallpaperMediaGuard.parseRuntimeSeconds("00:00:30") == 30.0)
    }

    @Test("Hide/unhide wallpapers and permanently deleting any built-in source work cleanly")
    @MainActor
    func hideAndDeleteSource() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonoHubLiveWallpaperHide-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = WallpaperEngine(store: WallpaperLibraryStore(baseDirectory: tempDir))
        engine.toggleHidden("item-123")
        #expect(engine.isHidden("item-123"))
        engine.toggleHidden("item-123")
        #expect(!engine.isHidden("item-123"))

        let builtIn = engine.sources.first!
        engine.deleteSource(builtIn)
        #expect(!engine.sources.contains(where: { $0.id == builtIn.id }))
    }

    @Test("Catalog pagination slices 24 items per page and computes compact page tokens")
    func catalogPagination() {
        let items = (1...75).map { idx in
            CatalogWallpaperItem(
                id: "lucid-\(idx)",
                title: "Lucid Clip \(idx)",
                subtitle: "ESA/Webb",
                category: "Space",
                videoURL: "https://example.com/\(idx).mp4",
                thumbnailURL: "https://example.com/\(idx).jpg",
                sourceID: "builtin-lucid-curated",
                sourceName: "Lucid Curated"
            )
        }

        let page1 = WallpaperCatalogPage(allItems: items, page: 1)
        #expect(page1.pageSize == 24)
        #expect(page1.totalPages == 4)
        #expect(page1.items.count == 24)
        #expect(page1.startIndex == 1)
        #expect(page1.endIndex == 24)
        #expect(!page1.hasPrevious)
        #expect(page1.hasNext)
        #expect(page1.items.first?.id == "lucid-1")
        #expect(page1.items.last?.id == "lucid-24")

        let page4 = WallpaperCatalogPage(allItems: items, page: 99)
        #expect(page4.currentPage == 4)
        #expect(page4.items.count == 3)
        #expect(page4.startIndex == 73)
        #expect(page4.endIndex == 75)
        #expect(page4.hasPrevious)
        #expect(!page4.hasNext)

        // Large catalog (240 items = 10 pages) uses ellipsis tokens
        let many = Array(1...240)
        let middle = WallpaperCatalogPage(allItems: many, page: 5)
        #expect(middle.totalPages == 10)
        #expect(middle.visiblePageTokens == [1, nil, 4, 5, 6, nil, 10])

        let empty = WallpaperCatalogPage(allItems: [Int](), page: 1)
        #expect(empty.totalPages == 1)
        #expect(empty.startIndex == 0)
        #expect(empty.endIndex == 0)
        #expect(empty.items.isEmpty)
    }

    @Test("WallpaperStableID produces deterministic IDs across calls")
    func stableIDDeterminism() {
        let id1 = WallpaperStableID.make(prefix: "local", seed: "/Users/test/ocean.mp4")
        let id2 = WallpaperStableID.make(prefix: "local", seed: "/Users/test/ocean.mp4")
        let id3 = WallpaperStableID.make(prefix: "local", seed: "/Users/test/space.mp4")
        #expect(id1 == id2)
        #expect(id1 != id3)
        #expect(id1.hasPrefix("local-"))
    }

    @Test("Per-display assignments isolate individual monitors and respect explicit static override")
    @MainActor
    func perDisplayAssignmentsAndStaticOverride() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonoHubLiveWallpaperMultiDisplay-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = WallpaperEngine(store: WallpaperLibraryStore(baseDirectory: tempDir))
        let aurora = MetalShaderPresetID.liquidAurora.toWallpaperItem()
        let nebula = MetalShaderPresetID.deepSpaceNebula.toWallpaperItem()

        engine.assignWallpaper(aurora, toDisplayID: nil)
        #expect(engine.effectiveWallpaperID(for: "display-A") == aurora.id)
        #expect(engine.effectiveWallpaperID(for: "display-B") == aurora.id)

        // Assign different animation to display-B only
        engine.assignWallpaper(nebula, toDisplayID: "display-B")
        #expect(engine.effectiveWallpaperID(for: "display-A") == aurora.id)
        #expect(engine.effectiveWallpaperID(for: "display-B") == nebula.id)

        // Clear display-A to static macOS wallpaper without affecting display-B
        engine.clearWallpaper(forDisplayID: "display-A")
        #expect(engine.effectiveWallpaperID(for: "display-A") == WallpaperEngine.noneWallpaperID)
        #expect(engine.effectiveWallpaperID(for: "display-B") == nebula.id)
    }

    @Test("Multi-monitor occlusion fast-rejects windows on other displays")
    func multiMonitorOcclusionIsolation() {
        let leftScreen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let rightScreen = CGRect(x: 1920, y: 0, width: 2560, height: 1440)
        let maximizedOnRight = CGRect(x: 1920, y: 0, width: 2560, height: 1440)

        #expect(!SmartPauseMonitor.isDisplayOccluded(displayFrame: leftScreen, windowRects: [maximizedOnRight], threshold: 0.85))
        #expect(SmartPauseMonitor.isDisplayOccluded(displayFrame: rightScreen, windowRects: [maximizedOnRight], threshold: 0.85))
    }
}

import AppKit
import Metal
import MetalKit
import simd

private struct ShaderUniformsPayload {
    var time: Float
    var speed: Float
    var resolution: SIMD2<Float>
    var colorA: SIMD3<Float>
    var _padA: Float = 0
    var colorB: SIMD3<Float>
    var _padB: Float = 0
    var colorC: SIMD3<Float>
    var _padC: Float = 0
}

@MainActor
final class MetalWallpaperResources {
    static let shared = MetalWallpaperResources()

    private(set) var device: (any MTLDevice)?
    private(set) var commandQueue: (any MTLCommandQueue)?
    private var library: (any MTLLibrary)?
    private var pipelineCache: [MetalShaderPresetID: any MTLRenderPipelineState] = [:]

    private init() {}

    func ensureDevice() -> (any MTLDevice)? {
        if let device { return device }
        let created = MTLCreateSystemDefaultDevice()
        self.device = created
        self.commandQueue = created?.makeCommandQueue()
        return created
    }

    func pipeline(for preset: MetalShaderPresetID, pixelFormat: MTLPixelFormat) -> (any MTLRenderPipelineState)? {
        if let cached = pipelineCache[preset] {
            return cached
        }
        guard let device = ensureDevice() else { return nil }
        if library == nil {
            library = try? device.makeLibrary(source: MetalShaderLibrarySource.mslSource, options: nil)
        }
        guard let library,
              let vertexFunc = library.makeFunction(name: "fullscreenVertex"),
              let fragmentFunc = library.makeFunction(name: preset.fragmentFunctionName) else {
            return nil
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunc
        descriptor.fragmentFunction = fragmentFunc
        descriptor.colorAttachments[0].pixelFormat = pixelFormat

        guard let state = try? device.makeRenderPipelineState(descriptor: descriptor) else {
            return nil
        }
        pipelineCache[preset] = state
        return state
    }

    func releaseResources() {
        pipelineCache.removeAll()
        library = nil
        commandQueue = nil
        device = nil
    }
}

@MainActor
final class MetalShaderWallpaperView: NSView, MTKViewDelegate {
    private let metalView: MTKView

    private var preset: MetalShaderPresetID = .liquidAurora
    private var config: MetalShaderConfig = .default
    private var elapsedTime: Double = 0
    private var lastFrameTimestamp: CFTimeInterval = CACurrentMediaTime()
    private var lastDrawableSize: CGSize = .zero

    override init(frame frameRect: NSRect) {
        let device = MetalWallpaperResources.shared.ensureDevice()
        self.metalView = MTKView(frame: frameRect, device: device)

        super.init(frame: frameRect)
        wantsLayer = true

        metalView.delegate = self
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.clearColor = MTLClearColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1.0)
        metalView.enableSetNeedsDisplay = false
        metalView.autoResizeDrawable = false
        metalView.framebufferOnly = true
        metalView.preferredFramesPerSecond = config.fpsCap
        metalView.autoresizingMask = [.width, .height]
        addSubview(metalView)
        updateDrawableSizeIfNeeded()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        metalView.frame = bounds
        updateDrawableSizeIfNeeded()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSizeIfNeeded()
    }

    func configure(preset: MetalShaderPresetID, config: MetalShaderConfig, effectiveFPS: Int, paused: Bool) {
        self.preset = preset
        let scaleChanged = self.config.renderScale != config.renderScale
        self.config = config
        if scaleChanged || lastDrawableSize == .zero {
            updateDrawableSizeIfNeeded()
        }
        if paused || effectiveFPS <= 0 {
            if !metalView.isPaused {
                metalView.isPaused = true
            }
        } else {
            let clampedFPS = max(1, min(60, effectiveFPS))
            if metalView.preferredFramesPerSecond != clampedFPS {
                metalView.preferredFramesPerSecond = clampedFPS
            }
            if metalView.isPaused {
                lastFrameTimestamp = CACurrentMediaTime()
                metalView.isPaused = false
            }
        }
    }

    func stop() {
        metalView.isPaused = true
        metalView.delegate = nil
        metalView.removeFromSuperview()
    }

    private func updateDrawableSizeIfNeeded() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let clampedScale = max(0.35, min(1.0, config.renderScale))
        let width = max(64, (bounds.width * scale * clampedScale).rounded())
        let height = max(64, (bounds.height * scale * clampedScale).rounded())
        let target = CGSize(width: width, height: height)
        guard abs(target.width - lastDrawableSize.width) >= 1 ||
              abs(target.height - lastDrawableSize.height) >= 1 else {
            return
        }
        lastDrawableSize = target
        metalView.drawableSize = target
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let resources = MetalWallpaperResources.shared
        guard let pipelineState = resources.pipeline(for: preset, pixelFormat: view.colorPixelFormat),
              let commandQueue = resources.commandQueue,
              let renderPass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        // Fullscreen triangle overwrites 100% of pixels — skip tile clear on Apple Silicon TBDR
        renderPass.colorAttachments[0].loadAction = .dontCare

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else {
            return
        }

        let now = CACurrentMediaTime()
        let dt = min(0.1, max(0, now - lastFrameTimestamp))
        lastFrameTimestamp = now
        elapsedTime += dt

        let (cA, cB, cC) = config.palette.colors
        var uniforms = ShaderUniformsPayload(
            time: Float(elapsedTime),
            speed: Float(config.speed),
            resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            colorA: cA,
            colorB: cB,
            colorC: cC
        )

        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniformsPayload>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

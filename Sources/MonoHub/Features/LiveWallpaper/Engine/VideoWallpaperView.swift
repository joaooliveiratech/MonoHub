import AppKit
import AVFoundation

@MainActor
final class VideoWallpaperView: NSView {
    private let playerLayer = AVPlayerLayer()
    private var queuePlayer: AVQueuePlayer?
    private var playerLooper: AVPlayerLooper?
    private var loadedURL: URL?
    private var targetRate: Float = 1.0
    private var isPaused = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.needsDisplayOnBoundsChange = false
        layer?.addSublayer(playerLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateContentsScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateContentsScale()
    }

    private func updateContentsScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        if playerLayer.contentsScale != scale {
            playerLayer.contentsScale = scale
        }
    }

    func load(url: URL, playbackRate: Double, scaling: WallpaperScalingMode, paused: Bool) {
        targetRate = max(0.1, Float(playbackRate))
        isPaused = paused
        let desiredGravity: AVLayerVideoGravity = (scaling == .fit) ? .resizeAspect : .resizeAspectFill
        if playerLayer.videoGravity != desiredGravity {
            playerLayer.videoGravity = desiredGravity
        }

        if loadedURL == url, let queuePlayer {
            applyPlaybackState(to: queuePlayer)
            return
        }

        teardownPlayer()
        loadedURL = url

        let asset = AVURLAsset(url: url, options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: false
        ])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 1.5

        let player = AVQueuePlayer(playerItem: item)
        player.isMuted = true
        player.volume = 0
        player.allowsExternalPlayback = false
        player.actionAtItemEnd = .none
        player.automaticallyWaitsToMinimizeStalling = false
        player.preventsDisplaySleepDuringVideoPlayback = false

        let looper = AVPlayerLooper(player: player, templateItem: item)

        self.queuePlayer = player
        self.playerLooper = looper
        playerLayer.player = player

        applyPlaybackState(to: player)
    }

    func stop() {
        teardownPlayer()
        loadedURL = nil
    }

    private func applyPlaybackState(to player: AVQueuePlayer) {
        if isPaused {
            if player.rate != 0 {
                player.pause()
            }
        } else {
            if abs(player.rate - targetRate) > 0.01 {
                player.playImmediately(atRate: targetRate)
            }
        }
    }

    private func teardownPlayer() {
        queuePlayer?.pause()
        playerLooper?.disableLooping()
        playerLooper = nil
        queuePlayer?.removeAllItems()
        queuePlayer = nil
        playerLayer.player = nil
    }
}

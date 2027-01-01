import AppKit
import AVFoundation
import LiveDeskCore

/// One desktop-level window per screen, each with its own looping player so
/// a covered screen can pause while another keeps playing.
final class WallpaperScreen {
    let window: NSWindow

    private let player: AVQueuePlayer
    private let looper: AVPlayerLooper
    private let playerLayer: AVPlayerLayer
    private let watchdog: PlaybackWatchdog
    private var isPlaying = false

    init(screen: NSScreen, videoURL: URL) {
        player = AVQueuePlayer()
        player.isMuted = true
        // Nothing should stall the desktop; drop frames rather than buffer.
        player.automaticallyWaitsToMinimizeStalling = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: videoURL))
        watchdog = PlaybackWatchdog(player: player)

        playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        let bounds = NSRect(origin: .zero, size: screen.frame.size)
        window = NSWindow(
            contentRect: bounds,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        // Above the system wallpaper, below the desktop icons.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true

        let host = NSView(frame: bounds)
        host.wantsLayer = true
        host.layer = CALayer()
        playerLayer.frame = host.bounds
        host.layer?.addSublayer(playerLayer)
        window.contentView = host

        window.orderFrontRegardless()
    }

    /// Reconciles playback with the policy. Calling this repeatedly is cheap:
    /// it only touches the player when the decision actually changes.
    func update(power: PowerState, screenState: ScreenState, batteryThreshold: Int) {
        let display = DisplayState(
            desktopVisible: window.occlusionState.contains(.visible),
            screenLocked: screenState.locked,
            screensaverActive: screenState.screensaverActive,
            displayAsleep: screenState.displayAsleep
        )

        let wanted = PlaybackPolicy.shouldPlay(
            display: display,
            power: power,
            batteryThreshold: batteryThreshold
        )
        guard wanted != isPlaying else { return }
        isPlaying = wanted

        if wanted {
            watchdog.setExpectedToPlay(true)
            player.play()
        } else {
            // Pause first: if this call hangs, the watchdog is still armed.
            player.pause()
            watchdog.setExpectedToPlay(false)
        }
    }

    func teardown() {
        player.pause()
        watchdog.stop()
        window.orderOut(nil)
    }
}

/// Screen conditions that apply to every display at once.
struct ScreenState {
    var locked = false
    var screensaverActive = false
    var displayAsleep = false
}

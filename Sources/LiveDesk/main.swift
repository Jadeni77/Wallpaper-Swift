import AppKit
import LiveDeskCore

let defaultVideoPath = NSString(
    string: "~/Library/Application Support/LiveDesk/wallpaper.mov"
).expandingTildeInPath

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var screens: [WallpaperScreen] = []
    private let power = PowerReader()
    private var screenState = ScreenState()
    private var videoURL = URL(fileURLWithPath: defaultVideoPath)
    private var batteryThreshold = 30

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadSettings()

        guard FileManager.default.fileExists(atPath: videoURL.path) else {
            FileHandle.standardError.write(
                Data("LiveDesk: no video at \(videoURL.path)\n".utf8)
            )
            NSApp.terminate(nil)
            return
        }

        rebuildScreens()
        observeEverything()
        updateAll()
    }

    // MARK: - Settings

    private func loadSettings() {
        let defaults = UserDefaults.standard
        if let path = defaults.string(forKey: "VideoPath"), !path.isEmpty {
            videoURL = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
        }
        if defaults.object(forKey: "BatteryThreshold") != nil {
            batteryThreshold = min(100, max(0, defaults.integer(forKey: "BatteryThreshold")))
        }
    }

    // MARK: - Screens

    private func rebuildScreens() {
        screens.forEach { $0.teardown() }
        screens = NSScreen.screens.map { WallpaperScreen(screen: $0, videoURL: videoURL) }
    }

    private func updateAll() {
        let currentPower = power.read()
        for screen in screens {
            screen.update(
                power: currentPower,
                screenState: screenState,
                batteryThreshold: batteryThreshold
            )
        }
    }

    // MARK: - Observation

    private func observeEverything() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let center = NotificationCenter.default

        // Occlusion is the main battery win: covered desktop stops decoding.
        center.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.updateAll() }

        center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.rebuildScreens()
            self?.updateAll()
        }

        center.addObserver(
            forName: NSNotification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in self?.updateAll() }

        observe(distributed, "com.apple.screenIsLocked") { $0.screenState.locked = true }
        observe(distributed, "com.apple.screenIsUnlocked") { $0.screenState.locked = false }
        observe(distributed, "com.apple.screensaver.didstart") { $0.screenState.screensaverActive = true }
        observe(distributed, "com.apple.screensaver.didstop") { $0.screenState.screensaverActive = false }

        observe(workspace, NSWorkspace.screensDidSleepNotification.rawValue) {
            $0.screenState.displayAsleep = true
        }
        observe(workspace, NSWorkspace.screensDidWakeNotification.rawValue) {
            $0.screenState.displayAsleep = false
        }

        power.startMonitoring { [weak self] in
            DispatchQueue.main.async { self?.updateAll() }
        }
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: String,
        _ apply: @escaping (AppDelegate) -> Void
    ) {
        center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) {
            [weak self] _ in
            guard let self else { return }
            apply(self)
            self.updateAll()
        }
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()

import AVFoundation
import LiveDeskCore

/// Restarts LiveDesk when its player hangs.
///
/// AVFoundation can deadlock against the system's video decoder. The player
/// then still claims to be playing, and even asking for its current time may
/// never return. So the question is asked on a queue of its own, and no answer
/// counts as no movement. Cleaning up a hung player can hang too, which is why
/// this exits and lets launchd start a fresh process (KeepAlive in install.sh).
final class PlaybackWatchdog {
    private static let interval: TimeInterval = 3
    private static let limit = 4

    private let player: AVPlayer
    private let timer: DispatchSourceTimer
    private let probeQueue = DispatchQueue(label: "com.xiaobin.livedesk.probe")

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "com.xiaobin.livedesk.watchdog")
    private var detector = StallDetector(limit: PlaybackWatchdog.limit)
    private var expectedToPlay = false
    private var probePending = false
    private var position: Double?

    init(player: AVPlayer) {
        self.player = player
        timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + Self.interval,
            repeating: Self.interval,
            leeway: .milliseconds(500)
        )
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.activate()
    }

    func setExpectedToPlay(_ expected: Bool) {
        queue.async { self.expectedToPlay = expected }
    }

    func stop() {
        timer.cancel()
    }

    /// Judges the answer to the previous probe, then sends the next one.
    private func tick() {
        if detector.check(position: position, expectedToPlay: expectedToPlay) {
            FileHandle.standardError.write(
                Data("\(Date()) LiveDesk: video stopped moving, restarting\n".utf8)
            )
            // Not exit(): its cleanup handlers could block on the hung player.
            _exit(1)
        }

        position = nil
        guard expectedToPlay, !probePending else { return }
        probePending = true
        probeQueue.async { [weak self, player] in
            let seconds = player.currentTime().seconds
            self?.queue.async {
                self?.probePending = false
                self?.position = seconds.isFinite ? seconds : nil
            }
        }
    }
}

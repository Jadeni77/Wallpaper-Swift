/// Decides when a video that should be playing has stopped moving.
///
/// Counts checks rather than elapsed time, so a busy machine that delays the
/// checks themselves doesn't look like a frozen video.
public struct StallDetector: Sendable {
    private let limit: Int
    private var lastPosition: Double?
    private var hasPlayed = false
    private var misses = 0

    /// - Parameter limit: consecutive checks without movement that count as a stall.
    public init(limit: Int) {
        self.limit = limit
    }

    /// - Parameter position: the playback position, or nil if the player
    ///   didn't answer.
    /// - Returns: true once the video is stalled.
    public mutating func check(position: Double?, expectedToPlay: Bool) -> Bool {
        let moved = position != nil && lastPosition != nil && position != lastPosition
        if let position { lastPosition = position }

        if moved { hasPlayed = true }
        guard expectedToPlay, !moved else {
            misses = 0
            return false
        }
        // A file that never played won't be fixed by a restart, and treating
        // it as a stall would have launchd relaunching us forever.
        guard hasPlayed else { return false }

        misses += 1
        return misses >= limit
    }
}

import XCTest
@testable import LiveDeskCore

/// A false positive restarts the wallpaper for no reason; a false negative
/// leaves it frozen. Both directions are covered here.
final class StallDetectorTests: XCTestCase {
    /// Feeds one check per position and returns the verdict of each.
    private func verdicts(
        _ detector: inout StallDetector,
        _ positions: [Double?],
        expectedToPlay: Bool = true
    ) -> [Bool] {
        positions.map { detector.check(position: $0, expectedToPlay: expectedToPlay) }
    }

    func testAdvancingVideoIsNeverStalled() {
        var detector = StallDetector(limit: 3)
        XCTAssertFalse(verdicts(&detector, [0, 3, 6, 9, 12, 15]).contains(true))
    }

    func testLoopingBackToTheStartCountsAsProgress() {
        var detector = StallDetector(limit: 1)
        XCTAssertFalse(verdicts(&detector, [12, 15, 0.25, 3.25]).contains(true))
    }

    func testFrozenPositionStallsAtTheLimit() {
        var detector = StallDetector(limit: 3)
        XCTAssertEqual(verdicts(&detector, [1, 4, 4, 4, 4]), [false, false, false, false, true])
    }

    func testUnansweredChecksStallAtTheLimit() {
        var detector = StallDetector(limit: 3)
        XCTAssertEqual(verdicts(&detector, [1, 4, nil, nil, nil]), [false, false, false, false, true])
    }

    func testProgressResetsTheCount() {
        var detector = StallDetector(limit: 3)
        XCTAssertFalse(verdicts(&detector, [1, 4, 4, nil, 5, 5, nil, 6]).contains(true))
    }

    func testPausedVideoIsNeverStalled() {
        var detector = StallDetector(limit: 2)
        _ = verdicts(&detector, [1, 4])
        XCTAssertFalse(verdicts(&detector, [4, 4, nil, 4, 4], expectedToPlay: false).contains(true))
    }

    func testPauseResetsTheCount() {
        var detector = StallDetector(limit: 2)
        _ = verdicts(&detector, [1, 4, 4])
        _ = verdicts(&detector, [4], expectedToPlay: false)
        XCTAssertEqual(verdicts(&detector, [4, 4]), [false, true])
    }

    /// An unplayable file must not put launchd into an endless restart loop.
    func testVideoThatNeverPlayedIsNotStalled() {
        var detector = StallDetector(limit: 2)
        XCTAssertFalse(verdicts(&detector, [nil, 0, 0, nil, 0, 0]).contains(true))
    }
}

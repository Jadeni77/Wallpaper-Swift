import XCTest
@testable import LiveDeskCore

/// The policy is the only place a battery-life bug can hide, so it gets the
/// full truth table. Defaults are "desktop visible, on AC, awake" so each
/// test varies exactly one thing.
final class PlaybackPolicyTests: XCTestCase {
    private let threshold = 30

    private func shouldPlay(
        display: DisplayState = DisplayState(),
        power: PowerState = PowerState(),
        threshold: Int? = nil
    ) -> Bool {
        PlaybackPolicy.shouldPlay(
            display: display,
            power: power,
            batteryThreshold: threshold ?? self.threshold
        )
    }

    func testPlaysWhenDesktopVisibleOnACAndAwake() {
        XCTAssertTrue(shouldPlay())
    }

    func testPausesWhenDesktopIsCovered() {
        XCTAssertFalse(shouldPlay(display: DisplayState(desktopVisible: false)))
    }

    func testPausesWhenLowPowerModeIsOn() {
        XCTAssertFalse(shouldPlay(power: PowerState(lowPowerMode: true)))
    }

    func testPausesOnBatteryAtOrBelowThreshold() {
        XCTAssertFalse(shouldPlay(power: PowerState(onBattery: true, batteryPercent: 29)))
        XCTAssertFalse(shouldPlay(power: PowerState(onBattery: true, batteryPercent: 30)))
    }

    func testPlaysOnBatteryAboveThreshold() {
        XCTAssertTrue(shouldPlay(power: PowerState(onBattery: true, batteryPercent: 31)))
    }

    func testBatteryLevelIsIgnoredOnAC() {
        XCTAssertTrue(shouldPlay(power: PowerState(onBattery: false, batteryPercent: 5)))
    }

    func testThresholdOf100PlaysOnlyOnAC() {
        XCTAssertFalse(shouldPlay(power: PowerState(onBattery: true, batteryPercent: 100), threshold: 100))
        XCTAssertTrue(shouldPlay(power: PowerState(onBattery: false, batteryPercent: 100), threshold: 100))
    }

    func testThresholdOf0IgnoresBatteryLevel() {
        XCTAssertTrue(shouldPlay(power: PowerState(onBattery: true, batteryPercent: 1), threshold: 0))
    }

    func testPausesWhenScreenIsLocked() {
        XCTAssertFalse(shouldPlay(display: DisplayState(screenLocked: true)))
    }

    func testPausesWhenScreensaverIsRunning() {
        XCTAssertFalse(shouldPlay(display: DisplayState(screensaverActive: true)))
    }

    func testPausesWhenDisplayIsAsleep() {
        XCTAssertFalse(shouldPlay(display: DisplayState(displayAsleep: true)))
    }

    /// A covered desktop must stay paused even on AC with a full battery --
    /// occlusion is never overridden by good power conditions.
    func testOcclusionWinsOverHealthyPower() {
        XCTAssertFalse(
            shouldPlay(
                display: DisplayState(desktopVisible: false),
                power: PowerState(onBattery: false, batteryPercent: 100)
            )
        )
    }
}

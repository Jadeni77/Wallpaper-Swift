import Foundation

/// What the screen is currently doing. Sourced from AppKit/distributed
/// notifications, but kept free of AppKit so the policy stays testable.
public struct DisplayState: Sendable {
    public var desktopVisible: Bool
    public var screenLocked: Bool
    public var screensaverActive: Bool
    public var displayAsleep: Bool

    public init(
        desktopVisible: Bool = true,
        screenLocked: Bool = false,
        screensaverActive: Bool = false,
        displayAsleep: Bool = false
    ) {
        self.desktopVisible = desktopVisible
        self.screenLocked = screenLocked
        self.screensaverActive = screensaverActive
        self.displayAsleep = displayAsleep
    }
}

/// Where the machine's power is coming from. Sourced from IOPowerSources
/// and ProcessInfo.
public struct PowerState: Sendable {
    public var onBattery: Bool
    public var batteryPercent: Int
    public var lowPowerMode: Bool

    public init(onBattery: Bool = false, batteryPercent: Int = 100, lowPowerMode: Bool = false) {
        self.onBattery = onBattery
        self.batteryPercent = batteryPercent
        self.lowPowerMode = lowPowerMode
    }
}

public enum PlaybackPolicy {
    /// Whether the wallpaper video should be decoding right now.
    ///
    /// - Parameter batteryThreshold: pause on battery at or below this
    ///   percentage. 100 means AC-only; 0 effectively ignores battery level.
    public static func shouldPlay(
        display: DisplayState,
        power: PowerState,
        batteryThreshold: Int
    ) -> Bool {
        guard display.desktopVisible else { return false }
        guard !display.screenLocked, !display.screensaverActive else { return false }
        guard !display.displayAsleep else { return false }
        guard !power.lowPowerMode else { return false }
        if power.onBattery && power.batteryPercent <= batteryThreshold { return false }
        return true
    }
}

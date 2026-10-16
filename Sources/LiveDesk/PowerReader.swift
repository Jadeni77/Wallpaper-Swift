import Foundation
import IOKit.ps
import LiveDeskCore

/// Reads the live power situation and calls back when it changes.
final class PowerReader {
    private var runLoopSource: CFRunLoopSource?
    private var onChange: (() -> Void)?

    /// Current AC/battery state. Falls back to "on AC, full" when there is no
    /// battery to read, so a desktop Mac never gets gated off.
    func read() -> PowerState {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

        guard
            let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return PowerState(onBattery: false, batteryPercent: 100, lowPowerMode: lowPower)
        }

        for source in sources {
            guard
                let description = IOPSGetPowerSourceDescription(blob, source)?
                    .takeUnretainedValue() as? [String: Any]
            else { continue }

            let state = description[kIOPSPowerSourceStateKey] as? String
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 100
            let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = maximum > 0 ? Int((Double(current) / Double(maximum)) * 100.0) : 100

            return PowerState(
                onBattery: state == kIOPSBatteryPowerValue,
                batteryPercent: percent,
                lowPowerMode: lowPower
            )
        }

        return PowerState(onBattery: false, batteryPercent: 100, lowPowerMode: lowPower)
    }

    /// Fires on AC plug/unplug and on battery level changes.
    func startMonitoring(_ handler: @escaping () -> Void) {
        onChange = handler

        let context = Unmanaged.passUnretained(self).toOpaque()
        guard
            let source = IOPSNotificationCreateRunLoopSource(
                { context in
                    guard let context else { return }
                    let reader = Unmanaged<PowerReader>.fromOpaque(context).takeUnretainedValue()
                    reader.onChange?()
                },
                context
            )?.takeRetainedValue()
        else { return }

        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    deinit {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        }
    }
}

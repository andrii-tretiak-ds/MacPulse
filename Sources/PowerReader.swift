import Foundation

struct FanReading: Equatable, Sendable {
    let rpm: Double
    let maximumRPM: Double?
}

struct PowerSample: Equatable, Sendable {
    /// Whole-system power draw (SMC `PSTR`), nil if unavailable.
    var systemWatts: Double?
    var fans: [FanReading] = []
    /// False on fanless Macs (`FNum` = 0 or missing).
    var hasFans = false
}

/// System power and fan speeds from the SMC.
///
/// `PSTR` was cross-checked on M4 Pro against the battery controller's independent
/// `PowerTelemetryData.SystemLoad` (AppleSmartBattery), which matches its moving average.
///
/// Must be used from a single thread (the sampling queue).
final class PowerReader {
    private struct Keys {
        var systemPower: UInt32?
        var fans: [(actual: UInt32, maximumRPM: Double?)] = []
    }

    private static let plausibleWatts: ClosedRange<Float> = 0.1...1000
    private static let plausibleRPM: ClosedRange<Float> = 0...20000

    private let smc = SMC()
    private lazy var keys = discoverKeys()

    func read() -> PowerSample {
        guard let smc else { return PowerSample() }
        var sample = PowerSample(hasFans: !keys.fans.isEmpty)
        if let key = keys.systemPower, let watts = smc.readFloat(key), Self.plausibleWatts.contains(watts) {
            sample.systemWatts = Double(watts)
        }
        for fan in keys.fans {
            guard let rpm = smc.readFloat(fan.actual), Self.plausibleRPM.contains(rpm) else { continue }
            sample.fans.append(FanReading(rpm: Double(rpm), maximumRPM: fan.maximumRPM))
        }
        return sample
    }

    private func discoverKeys() -> Keys {
        var keys = Keys()
        guard let smc else { return keys }
        let float = FourCC.code("flt ")

        func isFloat(_ key: UInt32) -> Bool {
            guard let info = smc.info(for: key) else { return false }
            return info.type == float && info.size == 4
        }

        let systemPower = FourCC.code("PSTR")
        if isFloat(systemPower) { keys.systemPower = systemPower }

        let fanCount = min(Int(smc.readUInt8(FourCC.code("FNum")) ?? 0), 9)
        for index in 0..<fanCount {
            let actual = FourCC.code("F\(index)Ac")
            guard isFloat(actual) else { continue }
            let maximumKey = FourCC.code("F\(index)Mx")
            let maximum = isFloat(maximumKey) ? smc.readFloat(maximumKey).flatMap { $0 > 0 ? Double($0) : nil } : nil
            keys.fans.append((actual, maximum))
        }
        return keys
    }
}

import Foundation

struct SensorReading: Equatable, Sendable {
    let average: Double
    let maximum: Double
    let sensorCount: Int
}

enum TemperatureValue: Equatable, Sendable {
    case pending
    case unavailable(String)
    case reading(SensorReading)

    var reading: SensorReading? {
        if case .reading(let reading) = self { return reading }
        return nil
    }
}

struct TemperatureSample: Equatable, Sendable {
    var cpu: TemperatureValue = .pending
    var performanceCores: TemperatureValue = .pending
    var efficiencyCores: TemperatureValue = .pending
    var gpu: TemperatureValue = .pending
    var soc: TemperatureValue = .pending
}

/// Reads real hardware temperatures on Apple Silicon.
///
/// CPU and GPU come from the SMC: every `flt ` key is enumerated once and classified by the
/// Apple Silicon naming families `Tp*` (P-cores), `Te*` (E-cores) and `Tg*` (GPU). No sensor
/// list or value is hardcoded, so new chips only need the same naming convention.
/// SoC comes from the PMU on-die sensors (`PMU tdie*`), see `PMUDieSensors`.
///
/// Must be used from a single thread (the sampling queue).
final class TemperatureReader {
    /// Power-gated clusters report garbage such as -4, 0, 2 or 5 °C (observed on M4 Pro),
    /// so anything outside a physically plausible die range is discarded, never displayed.
    static let plausibleRange: ClosedRange<Float> = 15...125

    private struct SMCSensors {
        var performance: [UInt32] = []
        var efficiency: [UInt32] = []
        var gpu: [UInt32] = []
    }

    private struct Accumulator {
        var sum: Float = 0
        var maximum: Float = -.infinity
        var count = 0

        mutating func add(_ value: Float) {
            sum += value
            maximum = max(maximum, value)
            count += 1
        }

        func merged(with other: Accumulator) -> Accumulator {
            Accumulator(sum: sum + other.sum, maximum: max(maximum, other.maximum), count: count + other.count)
        }

        var reading: SensorReading? {
            count > 0 ? SensorReading(average: Double(sum / Float(count)), maximum: Double(maximum), sensorCount: count) : nil
        }
    }

    private static let noValidValue = "Sensors returned no plausible value (cluster likely power-gated while idle)."

    private let smc = SMC()
    private lazy var sensors = discoverSensors()
    private lazy var dieSensors = PMUDieSensors()

    func read(includeGPUAndSoC: Bool) -> TemperatureSample {
        guard let smc else {
            let reason = "Cannot open the AppleSMC service."
            return TemperatureSample(
                cpu: .unavailable(reason), performanceCores: .unavailable(reason),
                efficiencyCores: .unavailable(reason), gpu: .unavailable(reason),
                soc: includeGPUAndSoC ? socValue() : .pending
            )
        }

        let performance = accumulate(sensors.performance, smc)
        let efficiency = accumulate(sensors.efficiency, smc)
        var sample = TemperatureSample()
        sample.performanceCores = value(performance, hasSensors: !sensors.performance.isEmpty)
        sample.efficiencyCores = value(efficiency, hasSensors: !sensors.efficiency.isEmpty)
        sample.cpu = value(performance.merged(with: efficiency),
                           hasSensors: !(sensors.performance.isEmpty && sensors.efficiency.isEmpty))
        if includeGPUAndSoC {
            sample.gpu = value(accumulate(sensors.gpu, smc), hasSensors: !sensors.gpu.isEmpty)
            sample.soc = socValue()
        }
        return sample
    }

    private func socValue() -> TemperatureValue {
        if let reason = dieSensors.unavailableReason { return .unavailable(reason) }
        var accumulator = Accumulator()
        dieSensors.forEachReading { celsius in
            let value = Float(celsius)
            if Self.plausibleRange.contains(value) { accumulator.add(value) }
        }
        return value(accumulator, hasSensors: true)
    }

    private func accumulate(_ keys: [UInt32], _ smc: SMC) -> Accumulator {
        var accumulator = Accumulator()
        for key in keys {
            if let value = smc.readFloat(key), Self.plausibleRange.contains(value) {
                accumulator.add(value)
            }
        }
        return accumulator
    }

    private func value(_ accumulator: Accumulator, hasSensors: Bool) -> TemperatureValue {
        guard hasSensors else { return .unavailable("No matching hardware sensors on this Mac.") }
        return accumulator.reading.map(TemperatureValue.reading) ?? .unavailable(Self.noValidValue)
    }

    /// One-time scan of all SMC keys (~3,400 on M4 Pro, ~12 ms).
    private func discoverSensors() -> SMCSensors {
        var result = SMCSensors()
        guard let smc, let count = smc.keyCount() else { return result }

        let float = FourCC.code("flt ")
        let performance = FourCC.prefixCode("Tp")
        let efficiency = FourCC.prefixCode("Te")
        let gpu = FourCC.prefixCode("Tg")
        let aggregateMarker = UInt8(ascii: "x")

        for index in 0..<count {
            guard let key = smc.key(at: index) else { continue }
            let prefix = FourCC.prefix(key)
            guard prefix == performance || prefix == efficiency || prefix == gpu else { continue }
            // `Tpx*` / `Tex*` are SMC-derived per-cluster aggregates (e.g. Tex1 == max(Te04…Te06)),
            // not physical sensors; including them would double count in the average.
            guard FourCC.character(key, at: 2) != aggregateMarker else { continue }
            guard let info = smc.info(for: key), info.type == float, info.size == 4 else { continue }

            switch prefix {
            case performance: result.performance.append(key)
            case efficiency: result.efficiency.append(key)
            default: result.gpu.append(key)
            }
        }
        return result
    }
}

/// PMU on-die temperature sensors (`PMU tdie1…n`) exposed through IOHIDEventSystemClient.
///
/// These IOKit functions are exported but not declared in the public SDK (private API).
/// They are resolved with `dlsym`, so if a future macOS removes them the SoC reading
/// degrades to N/A instead of the app failing to launch.
private final class PMUDieSensors {
    private typealias CreateClient = @convention(c) (UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    private typealias SetMatching = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> Int32
    private typealias CopyServices = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
    private typealias CopyProperty = @convention(c) (UnsafeRawPointer, UnsafeRawPointer) -> UnsafeMutableRawPointer?
    private typealias CopyEvent = @convention(c) (UnsafeRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias GetFloatValue = @convention(c) (UnsafeRawPointer, Int32) -> Double

    private static let temperatureEventType: Int64 = 15 // kIOHIDEventTypeTemperature
    private static let temperatureField = Int32(15 << 16)

    private(set) var unavailableReason: String?
    private var client: UnsafeMutableRawPointer?
    /// Retains the service objects referenced by `services`.
    private var serviceArray: CFArray?
    private var services: [UnsafeRawPointer] = []
    private var copyEvent: CopyEvent?
    private var getFloatValue: GetFloatValue?

    init() {
        guard
            let create: CreateClient = Self.symbol("IOHIDEventSystemClientCreate"),
            let setMatching: SetMatching = Self.symbol("IOHIDEventSystemClientSetMatching"),
            let copyServices: CopyServices = Self.symbol("IOHIDEventSystemClientCopyServices"),
            let copyProperty: CopyProperty = Self.symbol("IOHIDServiceClientCopyProperty"),
            let copyEvent: CopyEvent = Self.symbol("IOHIDServiceClientCopyEvent"),
            let getFloatValue: GetFloatValue = Self.symbol("IOHIDEventGetFloatValue")
        else {
            unavailableReason = "The HID sensor interface is not available on this macOS version."
            return
        }
        guard let client = create(nil) else {
            unavailableReason = "Cannot create an HID event system client."
            return
        }
        self.client = client
        self.copyEvent = copyEvent
        self.getFloatValue = getFloatValue

        // Apple vendor usage page 0xff00, usage 5 = temperature sensors.
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = setMatching(client, Unmanaged.passUnretained(matching).toOpaque())

        guard let rawArray = copyServices(client) else {
            unavailableReason = "No HID temperature services found."
            return
        }
        let array = Unmanaged<CFArray>.fromOpaque(rawArray).takeRetainedValue()
        let productKey = Unmanaged.passUnretained("Product" as CFString).toOpaque()
        for index in 0..<CFArrayGetCount(array) {
            guard let service = CFArrayGetValueAtIndex(array, index),
                  let rawName = copyProperty(service, productKey) else { continue }
            let name = Unmanaged<AnyObject>.fromOpaque(rawName).takeRetainedValue() as? String
            if name?.hasPrefix("PMU tdie") == true { services.append(service) }
        }
        serviceArray = array
        if services.isEmpty { unavailableReason = "No PMU die temperature sensors found." }
    }

    deinit {
        if let client { Unmanaged<AnyObject>.fromOpaque(client).release() }
    }

    func forEachReading(_ body: (Double) -> Void) {
        guard let copyEvent, let getFloatValue else { return }
        for service in services {
            guard let event = copyEvent(service, Self.temperatureEventType, 0, 0) else { continue }
            body(getFloatValue(event, Self.temperatureField))
            Unmanaged<AnyObject>.fromOpaque(event).release()
        }
    }

    private static func symbol<T>(_ name: String) -> T? {
        // RTLD_DEFAULT: IOKit is already linked into the process.
        guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
}

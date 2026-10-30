import Foundation
import IOKit

struct CPUSample: Equatable, Sendable {
    /// Fractions in 0...1, averaged over all logical CPUs of the group.
    var total: Double
    var performance: Double?
    var efficiency: Double?
}

/// CPU utilisation from per-core Mach tick counters (`host_processor_info`), computed as the
/// delta between two consecutive samples. P/E cluster membership is read once from the device tree.
///
/// Must be used from a single thread (the sampling queue).
final class CPUReader {
    private enum Cluster { case performance, efficiency }

    private let host = mach_host_self()
    private let clusters: [Cluster]
    /// Previous `cpu_ticks` per logical CPU, flattened (`CPU_STATE_MAX` entries per CPU).
    private var previousTicks: [UInt32] = []

    init() {
        clusters = Self.discoverClusters()
    }

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    /// Forget the previous sample, e.g. after sleep, so no delta spans a pause.
    func reset() {
        previousTicks.removeAll(keepingCapacity: true)
    }

    /// Returns nil for the first call after a reset (no delta yet) or on API failure.
    func sample() -> CPUSample? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        let states = Int(CPU_STATE_MAX)
        let tickCount = Int(cpuCount) * states
        guard previousTicks.count == tickCount else {
            previousTicks = (0..<tickCount).map { UInt32(bitPattern: info[$0]) }
            return nil
        }

        var busy = (all: UInt64(0), performance: UInt64(0), efficiency: UInt64(0))
        var total = (all: UInt64(0), performance: UInt64(0), efficiency: UInt64(0))
        let hasClusters = clusters.count == Int(cpuCount)

        for cpu in 0..<Int(cpuCount) {
            var cpuBusy: UInt64 = 0
            var cpuTotal: UInt64 = 0
            for state in 0..<states {
                let index = cpu * states + state
                let ticks = UInt32(bitPattern: info[index])
                let delta = UInt64(ticks &- previousTicks[index]) // counters wrap
                previousTicks[index] = ticks
                cpuTotal += delta
                if state != Int(CPU_STATE_IDLE) { cpuBusy += delta }
            }
            busy.all += cpuBusy
            total.all += cpuTotal
            guard hasClusters else { continue }
            switch clusters[cpu] {
            case .performance:
                busy.performance += cpuBusy
                total.performance += cpuTotal
            case .efficiency:
                busy.efficiency += cpuBusy
                total.efficiency += cpuTotal
            }
        }

        guard total.all > 0 else { return nil }
        func fraction(_ busy: UInt64, _ total: UInt64) -> Double? {
            total > 0 ? Double(busy) / Double(total) : nil
        }
        return CPUSample(
            total: Double(busy.all) / Double(total.all),
            performance: fraction(busy.performance, total.performance),
            efficiency: fraction(busy.efficiency, total.efficiency)
        )
    }

    /// Maps logical CPU id → cluster using `IODeviceTree:/cpus/*` (`logical-cpu-id`, `cluster-type`).
    /// Returns an empty array if the layout cannot be determined; only the total is reported then.
    private static func discoverClusters() -> [Cluster] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [] }
        defer { IOObjectRelease(cpus) }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var clusterByID: [Int: Cluster] = [:]
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != 0 else { break }
            defer { IOObjectRelease(entry) }
            guard let id = property(entry, "logical-cpu-id") as? Int,
                  let type = (property(entry, "cluster-type") as? Data)?.first else { continue }
            switch type {
            case UInt8(ascii: "P"): clusterByID[id] = .performance
            case UInt8(ascii: "E"): clusterByID[id] = .efficiency
            default: return []
            }
        }
        // Logical ids must be contiguous from 0 to line up with host_processor_info's order.
        let ordered = (0..<clusterByID.count).compactMap { clusterByID[$0] }
        return ordered.count == clusterByID.count ? ordered : []
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

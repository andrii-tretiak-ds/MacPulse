import Foundation

enum MemoryPressure: Sendable {
    case normal, warning, critical, unknown

    var title: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        case .unknown: "N/A"
        }
    }
}

struct MemorySample: Equatable, Sendable {
    var used: UInt64
    var total: UInt64
    var swapUsed: UInt64?
    var pressure: MemoryPressure

    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

/// Physical memory usage from `host_statistics64`, using Activity Monitor's definition of
/// "Memory Used": app memory (anonymous minus purgeable) + wired + compressed.
///
/// Must be used from a single thread (the sampling queue).
final class MemoryReader {
    private let host = mach_host_self()
    private let pageSize: UInt64
    private let total = ProcessInfo.processInfo.physicalMemory

    init() {
        var size: vm_size_t = 0
        pageSize = host_page_size(host, &size) == KERN_SUCCESS && size > 0 ? UInt64(size) : UInt64(getpagesize())
    }

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    func sample() -> MemorySample? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }

        let anonymous = UInt64(stats.internal_page_count)
        let appPages = anonymous - min(UInt64(stats.purgeable_count), anonymous)
        let usedPages = appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)

        return MemorySample(
            used: min(usedPages * pageSize, total),
            total: total,
            swapUsed: Self.swapUsed(),
            pressure: Self.pressure()
        )
    }

    private static func swapUsed() -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? usage.xsu_used : nil
    }

    /// The kernel's VM pressure level, the same signal behind Activity Monitor's pressure colour.
    private static func pressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .unknown }
        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return .unknown
        }
    }
}

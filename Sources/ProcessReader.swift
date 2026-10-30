import Foundation

struct ProcessUsage: Equatable, Sendable, Identifiable {
    let pid: pid_t
    let name: String
    /// CPU as a fraction of one core (1.5 = 150 %, like Activity Monitor), nil on the first sample.
    let cpu: Double?
    /// Physical footprint, the "Memory" column in Activity Monitor.
    let memory: UInt64

    var id: pid_t { pid }
}

struct ProcessSample: Equatable, Sendable {
    var topCPU: [ProcessUsage] = []
    var topMemory: [ProcessUsage] = []
    /// Processes of other users (root daemons, WindowServer…) that macOS does not expose without
    /// administrator rights.
    var hiddenCount = 0
}

/// The heaviest processes by CPU and memory, from `proc_pid_rusage`. Only used while the dashboard
/// is open (~2 ms per scan of ~500 processes).
///
/// Must be used from a single thread (the sampling queue).
final class ProcessReader {
    private var pids = [pid_t](repeating: 0, count: 4096)
    private var previousCPUTime: [pid_t: UInt64] = [:]
    private var previousWallTime: UInt64 = 0
    private var names: [pid_t: String] = [:]
    private let ticksToNanoseconds: Double

    init() {
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        ticksToNanoseconds = timebase.denom > 0 ? Double(timebase.numer) / Double(timebase.denom) : 1
    }

    /// Forget previous CPU times so the next CPU figures are not averaged over a long pause.
    func reset() {
        previousCPUTime.removeAll(keepingCapacity: true)
        previousWallTime = 0
    }

    func sample(limit: Int = 3) -> ProcessSample {
        let byteCount = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        let count = min(max(Int(byteCount), 0), pids.count)
        let now = DispatchTime.now().uptimeNanoseconds
        let wallDelta = previousWallTime > 0 ? Double(now - previousWallTime) : 0

        var usages: [ProcessUsage] = []
        usages.reserveCapacity(count)
        var cpuTimes: [pid_t: UInt64] = [:]
        cpuTimes.reserveCapacity(count)
        var hidden = 0

        for pid in pids.prefix(count) where pid > 0 {
            var info = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard status == 0 else {
                hidden += 1
                continue
            }
            let cpuTime = UInt64(Double(info.ri_user_time + info.ri_system_time) * ticksToNanoseconds)
            cpuTimes[pid] = cpuTime
            var cpu: Double?
            if wallDelta > 0, let previous = previousCPUTime[pid], cpuTime >= previous {
                cpu = Double(cpuTime - previous) / wallDelta
            }
            usages.append(ProcessUsage(pid: pid, name: name(of: pid), cpu: cpu, memory: info.ri_phys_footprint))
        }

        previousCPUTime = cpuTimes
        previousWallTime = now
        names = names.filter { cpuTimes[$0.key] != nil } // drop exited processes

        let hasCPU = wallDelta > 0
        return ProcessSample(
            topCPU: hasCPU ? Array(usages.sorted { ($0.cpu ?? 0) > ($1.cpu ?? 0) }.prefix(limit)) : [],
            topMemory: Array(usages.sorted { $0.memory > $1.memory }.prefix(limit)),
            hiddenCount: hidden
        )
    }

    private func name(of pid: pid_t) -> String {
        if let cached = names[pid] { return cached }
        var buffer = [UInt8](repeating: 0, count: Int(4 * MAXPATHLEN))
        let name: String
        let pathLength = Int(proc_pidpath(pid, &buffer, UInt32(buffer.count)))
        if pathLength > 0 {
            name = (String(decoding: buffer.prefix(pathLength), as: UTF8.self) as NSString).lastPathComponent
        } else {
            let nameLength = Int(proc_name(pid, &buffer, UInt32(buffer.count)))
            name = nameLength > 0 ? String(decoding: buffer.prefix(nameLength), as: UTF8.self) : "pid \(pid)"
        }
        names[pid] = name
        return name
    }
}

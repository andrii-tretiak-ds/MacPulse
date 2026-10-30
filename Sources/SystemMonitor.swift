import Foundation

/// What the menu bar label shows, already rounded so that unchanged values never
/// trigger a redraw.
struct MenuBarSummary: Equatable {
    enum Temperature: Equatable {
        case pending, unavailable, celsius(Int)

        init(_ value: TemperatureValue) {
            switch value {
            case .pending: self = .pending
            case .unavailable: self = .unavailable
            case .reading(let reading): self = .celsius(Int(reading.average.rounded()))
            }
        }
    }

    var cpuPercent: Int?
    var memoryUsedGB: Int?
    var memoryPressure: MemoryPressure = .unknown
    var cpuTemperature: Temperature = .pending
    var gpuTemperature: Temperature = .pending
    var socTemperature: Temperature = .pending
}

/// Coordinates sampling. Readers run on a background queue; results are published on the main
/// actor. Sampling follows what is visible: CPU/RAM every 2 s, temperatures every 10 s for the
/// menu bar and every 5 s while the dashboard is open. A metric that is neither in the menu bar
/// nor on screen in the dashboard is not sampled. Everything stops while the screens or the
/// system sleep.
@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var cpu: CPUSample?
    @Published private(set) var memory: MemorySample?
    @Published private(set) var temperature = TemperatureSample()
    @Published private(set) var thermalPressure: ThermalPressure?

    /// Not `@Published`: the status item is AppKit and is driven by `onMenuBarChange`,
    /// so label updates never invalidate SwiftUI views.
    private(set) var menuBarSummary = MenuBarSummary()
    /// Called after the summary or the menu bar visibility preferences changed.
    var onMenuBarChange: (() -> Void)?

    let preferences = Preferences()

    private let engine: SamplingEngine
    private let thermal = ThermalMonitor()
    private var dashboardVisible = false
    private var suspended = false
    private var running = false

    // Latest values, published to the dashboard properties only while it is visible.
    private var latestCPU: CPUSample?
    private var latestMemory: MemorySample?
    private var latestTemperature = TemperatureSample()
    private var lastCPULabelChange: TimeInterval = 0

    init() {
        let engine = SamplingEngine()
        self.engine = engine
        engine.onFastSample = { [weak self] cpu, memory in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(cpu: cpu, memory: memory) } }
        }
        engine.onTemperatureSample = { [weak self] sample in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(temperature: sample) } }
        }
        preferences.onChange = { [weak self] in
            self?.updatePlan()
            self?.onMenuBarChange?()
        }
        thermal.onChange = { [weak self] pressure in self?.thermalPressure = pressure }
    }

    func start() {
        guard !running else { return }
        running = true
        thermal.start()
        updatePlan()
    }

    func stop() {
        running = false
        thermal.stop()
        updatePlan()
    }

    /// Pause all sampling while nobody can see the values (screen/system sleep, session switch).
    func setSuspended(_ suspended: Bool) {
        guard suspended != self.suspended else { return }
        self.suspended = suspended
        updatePlan()
    }

    func setDashboardVisible(_ visible: Bool) {
        guard visible != dashboardVisible else { return }
        dashboardVisible = visible
        if visible {
            publish(\.cpu, latestCPU)
            publish(\.memory, latestMemory)
            publish(\.temperature, latestTemperature)
            preferences.refreshLoginItem()
        }
        updatePlan()
    }

    private func updatePlan() {
        guard running, !suspended else {
            engine.apply(.idle)
            return
        }
        let fast = dashboardVisible || preferences.showCPU || preferences.showMemory
        let temperature: SamplingEngine.TemperaturePlan
        if dashboardVisible {
            temperature = .sample(includeGPUAndSoC: true, interval: .dashboard)
        } else if preferences.showGPUTemperature || preferences.showSoCTemperature {
            temperature = .sample(includeGPUAndSoC: true, interval: .menuBar)
        } else if preferences.showCPUTemperature {
            temperature = .sample(includeGPUAndSoC: false, interval: .menuBar)
        } else {
            temperature = .off
        }
        engine.apply(SamplingEngine.Plan(fast: fast, temperature: temperature))
    }

    private func receive(cpu: CPUSample?, memory: MemorySample?) {
        latestCPU = cpu
        latestMemory = memory
        var summary = menuBarSummary
        summary.cpuPercent = menuBarCPUPercent(cpu.map { Int(($0.total * 100).rounded()) })
        summary.memoryUsedGB = memory.map { Int((Double($0.used) / 1_073_741_824).rounded()) }
        summary.memoryPressure = memory?.pressure ?? .unknown
        publishSummary(summary)
        if dashboardVisible {
            publish(\.cpu, cpu)
            publish(\.memory, memory)
        }
    }

    private func receive(temperature sample: TemperatureSample) {
        // A CPU-only sample must not wipe the last GPU/SoC readings; when they are needed again
        // (dashboard opened, menu bar setting enabled) they are re-read immediately.
        var merged = sample
        if sample.gpu == .pending { merged.gpu = latestTemperature.gpu }
        if sample.soc == .pending { merged.soc = latestTemperature.soc }
        latestTemperature = merged

        var summary = menuBarSummary
        summary.cpuTemperature = .init(merged.cpu)
        summary.gpuTemperature = .init(merged.gpu)
        summary.socTemperature = .init(merged.soc)
        publishSummary(summary)
        if dashboardVisible { publish(\.temperature, merged) }
    }

    /// Redrawing the menu bar item costs far more than sampling (macOS re-snapshots it for every
    /// display, ~3–8 ms), so ±1 point jitter is not redrawn. Changes of 2+ points are shown at once,
    /// smaller ones after at most 10 s. The dashboard always shows the exact value.
    private func menuBarCPUPercent(_ new: Int?) -> Int? {
        let now = ProcessInfo.processInfo.systemUptime
        guard let new, let shown = menuBarSummary.cpuPercent else {
            lastCPULabelChange = now
            return new
        }
        guard new != shown, abs(new - shown) >= 2 || now - lastCPULabelChange >= 10 else { return shown }
        lastCPULabelChange = now
        return new
    }

    private func publishSummary(_ summary: MenuBarSummary) {
        guard menuBarSummary != summary else { return }
        menuBarSummary = summary
        onMenuBarChange?()
    }

    /// Assigns only when the value actually changed, avoiding needless `objectWillChange`.
    private func publish<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<SystemMonitor, Value>, _ value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }
}

/// Owns the readers and timers. All mutable state is confined to `queue`.
private final class SamplingEngine: @unchecked Sendable {
    enum TemperatureInterval: Equatable { case menuBar, dashboard }

    enum TemperaturePlan: Equatable {
        case off
        case sample(includeGPUAndSoC: Bool, interval: TemperatureInterval)
    }

    struct Plan: Equatable {
        var fast: Bool
        var temperature: TemperaturePlan
        static let idle = Plan(fast: false, temperature: .off)
    }

    private static let fastInterval: DispatchTimeInterval = .seconds(2)
    private static let menuBarTemperatureInterval: DispatchTimeInterval = .seconds(10)
    private static let dashboardTemperatureInterval: DispatchTimeInterval = .seconds(5)

    /// Set once before the first `apply`; invoked on `queue`.
    var onFastSample: (@Sendable (CPUSample?, MemorySample?) -> Void)?
    var onTemperatureSample: (@Sendable (TemperatureSample) -> Void)?

    private let queue = DispatchQueue(label: "MacPulse.sampling", qos: .utility)
    private var plan = Plan.idle
    private var fastTimer: DispatchSourceTimer?
    private var temperatureTimer: DispatchSourceTimer?
    private lazy var cpuReader = CPUReader()
    private lazy var memoryReader = MemoryReader()
    private lazy var temperatureReader = TemperatureReader()

    func apply(_ plan: Plan) {
        queue.async { self.reschedule(plan) }
    }

    private func reschedule(_ newPlan: Plan) {
        let oldPlan = plan
        plan = newPlan

        if newPlan.fast != oldPlan.fast {
            fastTimer?.cancel()
            fastTimer = nil
            if newPlan.fast {
                cpuReader.reset()
                fastTimer = makeTimer(interval: Self.fastInterval, leeway: .milliseconds(200)) { [weak self] in
                    guard let self else { return }
                    onFastSample?(cpuReader.sample(), memoryReader.sample())
                }
            }
        }

        if newPlan.temperature != oldPlan.temperature {
            temperatureTimer?.cancel()
            temperatureTimer = nil
            if case .sample(let includeGPUAndSoC, let interval) = newPlan.temperature {
                let period = interval == .dashboard ? Self.dashboardTemperatureInterval : Self.menuBarTemperatureInterval
                temperatureTimer = makeTimer(interval: period, leeway: .seconds(1)) { [weak self] in
                    guard let self else { return }
                    onTemperatureSample?(temperatureReader.read(includeGPUAndSoC: includeGPUAndSoC))
                }
            }
        }
    }

    /// Fires immediately, then every `interval`. Generous leeway lets macOS coalesce wakeups.
    private func makeTimer(interval: DispatchTimeInterval, leeway: DispatchTimeInterval,
                           handler: @escaping () -> Void) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: interval, leeway: leeway)
        timer.setEventHandler(handler: handler)
        timer.resume()
        return timer
    }
}

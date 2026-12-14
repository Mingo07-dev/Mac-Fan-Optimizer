import FanCore
import Foundation
import ServiceManagement
import SwiftUI

enum HelperStatus: Equatable {
    case checking, missing, outdated, ready
}

struct HistorySample: Identifiable {
    let id = UUID()
    let date: Date
    let control: Double
    let hottest: Double
    let fanPercent: Double
}

/// Owns sensor polling, the control loop and persisted settings.
@MainActor
final class AppModel: ObservableObject {
    static let tick: TimeInterval = 2

    @Published private(set) var sensors: [Sensor] = []
    @Published private(set) var groups: [SensorGroupSummary] = []
    @Published private(set) var fans: [FanInfo] = []
    @Published private(set) var helperStatus: HelperStatus = .checking
    @Published private(set) var lastError: String?
    @Published private(set) var history: [HistorySample] = []
    @Published private(set) var autoOutput: Double = 0

    /// Mode of all fans when `manual.synced`, otherwise the default for fans without their own.
    @Published var mode: ControlMode = .system { didSet { modeChanged(); save() } }
    @Published var fanModes: [Int: ControlMode] = [:] { didSet { save() } }
    @Published var manual = ManualSettings() { didSet { save() } }
    @Published var auto = AutoSettings() { didSet { controller.settings = auto; save() } }
    @Published var presets: [FanPreset] = FanPreset.templates { didSet { save() } }

    private var controller = AutoController(settings: AutoSettings())
    private let io = DispatchQueue(label: "smc.io")
    private var smc: SMC?
    private var reader: SensorReader?
    private let client = HelperClient()
    private var forced = Set<Int>()
    private var applied: [Int: Double] = [:]
    private var timer: Timer?
    private var loading = true

    init() {
        load()
        controller.settings = auto
        loading = false
        io.async { [weak self] in
            let smc = try? SMC()
            let reader = smc.map(SensorReader.init)
            DispatchQueue.main.async {
                self?.smc = smc
                self?.reader = reader
                if smc == nil { self?.lastError = "Impossibile accedere all'SMC" }
                self?.refreshHelperStatus()
                self?.tick()
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    // MARK: Derived values

    var synced: Bool {
        get { manual.synced }
        set {
            manual.synced = newValue
            if !newValue { for fan in fans where fanModes[fan.index] == nil { fanModes[fan.index] = mode } }
        }
    }

    func effectiveMode(for fan: Int) -> ControlMode {
        synced ? mode : (fanModes[fan] ?? mode)
    }

    var hottestChip: Double? { TemperatureSource.chipMaximum.value(from: groups) }

    var menuBarTemperature: String {
        guard let t = TemperatureSource.chipHottestAverage.value(from: groups) else { return "--" }
        return "\(Int(t.rounded()))°"
    }

    func preset(_ id: UUID) -> FanPreset? { presets.first { $0.id == id } }

    func modeName(_ mode: ControlMode) -> String {
        switch mode {
        case .system: return "Default"
        case .auto: return "Auto"
        case .manual: return "Manuale"
        case .preset(let id): return preset(id)?.name ?? "Preset"
        }
    }

    /// Sets the mode for every fan (and re-applies it per fan when unsynced).
    func setModeForAll(_ newMode: ControlMode) {
        mode = newMode
        if !synced { for fan in fans { fanModes[fan.index] = newMode } }
    }

    func setMode(_ newMode: ControlMode, fan: Int) {
        if synced { mode = newMode } else { fanModes[fan] = newMode; modeChanged() }
    }

    /// Slider in the menu / window: switches the fan(s) to manual.
    func setManual(percent: Double, fan: Int?) {
        if let fan, !synced {
            manual.perFan[fan] = percent
            if fanModes[fan] != .manual { setMode(.manual, fan: fan) }
        } else {
            manual.all = percent
            if mode != .manual { setModeForAll(.manual) }
        }
        tick()
    }

    // MARK: Control loop

    private func modeChanged() {
        guard !loading else { return }
        let usesAuto = fans.contains { effectiveMode(for: $0.index) == .auto } || mode == .auto
        if usesAuto && autoOutput == 0 {
            let current = fans.map(\.percent).max() ?? 0
            controller.reset(startingAt: current)
        }
        let needsHelper = fans.contains { effectiveMode(for: $0.index) != .system } || mode != .system
        if needsHelper && helperStatus != .ready { installHelper() }
        tick()
    }

    func tick() {
        guard let smc, let reader else { return }
        io.async { [weak self] in
            let sensors = reader.readAll()
            let fans = FanReader(smc: smc).fans()
            DispatchQueue.main.async { self?.apply(sensors: sensors, fans: fans) }
        }
    }

    private func apply(sensors: [Sensor], fans: [FanInfo]) {
        self.sensors = sensors
        self.fans = fans
        groups = SensorGroupSummary.summarize(sensors)
        let hottest = hottestChip ?? 0
        let control = auto.source.value(from: groups) ?? hottest
        autoOutput = controller.update(temperature: control, hottest: hottest, dt: Self.tick)

        var commands: [HelperRequest] = []
        for fan in fans {
            guard let percent = desiredPercent(for: fan.index) else {
                if forced.contains(fan.index) {
                    commands.append(HelperRequest(command: .release, fan: fan.index))
                    forced.remove(fan.index)
                    applied[fan.index] = nil
                }
                continue
            }
            applied[fan.index] = percent
            forced.insert(fan.index)
            commands.append(HelperRequest(command: .setRPM, fan: fan.index, rpm: fan.rpm(forPercent: percent)))
        }
        send(commands)

        history.append(HistorySample(date: Date(), control: control, hottest: hottest,
                                     fanPercent: fans.map(\.percent).reduce(0, +) / Double(max(fans.count, 1))))
        if history.count > 450 { history.removeFirst(history.count - 450) }
    }

    private func desiredPercent(for fan: Int) -> Double? {
        switch effectiveMode(for: fan) {
        case .system:
            return nil
        case .manual:
            return manual.percent(for: fan)
        case .auto:
            return autoOutput
        case .preset(let id):
            guard let p = preset(id), let t = p.source.value(from: groups) else { return nil }
            let target = p.curve.percent(at: t)
            // Slow down decreases so short dips do not make the fans pump.
            if let last = applied[fan], target < last { return max(target, last - 2.5 * Self.tick) }
            return target
        }
    }

    private func send(_ commands: [HelperRequest]) {
        guard !commands.isEmpty, helperStatus == .ready else { return }
        io.async { [weak self, client] in
            var error: String?
            for c in commands {
                do { try client.send(c) } catch let e { error = "\(e)" }
            }
            DispatchQueue.main.async { self?.lastError = error }
        }
    }

    /// Gives every fan back to macOS (used on quit).
    func releaseAll() {
        guard !forced.isEmpty else { return }
        _ = try? client.send(HelperRequest(command: .release))
        forced.removeAll()
    }

    // MARK: Helper

    func refreshHelperStatus() {
        io.async { [weak self, client] in
            let version = client.installedVersion()
            DispatchQueue.main.async {
                guard let self else { return }
                switch version {
                case nil: self.helperStatus = .missing
                case HelperConstants.version?: self.helperStatus = .ready
                default: self.helperStatus = .outdated
                }
                if self.helperStatus != .ready, self.mode != .system || self.fanModes.values.contains(where: { $0 != .system }) {
                    self.installHelper()
                }
            }
        }
    }

    func installHelper() {
        client.disconnect()
        do {
            try HelperInstaller.install()
            lastError = nil
        } catch {
            lastError = "\(error)"
        }
        refreshHelperStatusAfterInstall()
    }

    private func refreshHelperStatusAfterInstall() {
        io.asyncAfter(deadline: .now() + 1) { [weak self, client] in
            let version = client.installedVersion()
            DispatchQueue.main.async {
                self?.helperStatus = version == HelperConstants.version ? .ready : .missing
            }
        }
    }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                lastError = "Avvio al login: \(error.localizedDescription)"
            }
            objectWillChange.send()
        }
    }

    // MARK: Presets

    func addPreset(from template: FanPreset) -> FanPreset {
        var p = template
        p.id = UUID()
        p.name = template.name + (presets.contains { $0.name == template.name } ? " copia" : "")
        presets.append(p)
        return p
    }

    func deletePreset(_ id: UUID) {
        presets.removeAll { $0.id == id }
        if mode == .preset(id) { mode = .system }
        for (fan, m) in fanModes where m == .preset(id) { fanModes[fan] = .system }
    }

    // MARK: Persistence

    private struct Stored: Codable {
        var mode: ControlMode
        var fanModes: [Int: ControlMode]
        var manual: ManualSettings
        var auto: AutoSettings
        var presets: [FanPreset]
    }

    private let defaultsKey = "settings.v1"

    private func save() {
        guard !loading else { return }
        let stored = Stored(mode: mode, fanModes: fanModes, manual: manual, auto: auto, presets: presets)
        if let data = try? JSONEncoder().encode(stored) { UserDefaults.standard.set(data, forKey: defaultsKey) }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        mode = s.mode
        fanModes = s.fanModes
        manual = s.manual
        auto = s.auto
        presets = s.presets
    }
}

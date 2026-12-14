import Foundation

/// A point of a fan curve: at `temperature` °C the fans run at `percent` of their range.
public struct CurvePoint: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var temperature: Double
    public var percent: Double

    public init(_ temperature: Double, _ percent: Double) {
        self.temperature = temperature
        self.percent = percent
    }
}

public struct FanCurve: Codable, Equatable, Sendable {
    public var points: [CurvePoint]

    public init(points: [CurvePoint]) {
        self.points = points.sorted { $0.temperature < $1.temperature }
    }

    /// Linear interpolation between points; flat beyond the first and last point.
    public func percent(at temperature: Double) -> Double {
        let sorted = points.sorted { $0.temperature < $1.temperature }
        guard let first = sorted.first, let last = sorted.last else { return 0 }
        if temperature <= first.temperature { return first.percent }
        if temperature >= last.temperature { return last.percent }
        for (a, b) in zip(sorted, sorted.dropFirst()) where temperature <= b.temperature {
            guard b.temperature > a.temperature else { return b.percent }
            let t = (temperature - a.temperature) / (b.temperature - a.temperature)
            return a.percent + (b.percent - a.percent) * t
        }
        return last.percent
    }
}

/// Which temperature drives a curve or the auto controller.
public enum TemperatureSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case chipHottestAverage = "Chip (media del gruppo più caldo)"
    case chipMaximum = "Chip (sensore più caldo)"
    case cpuAverage = "CPU P-cores (media)"
    case gpuAverage = "GPU (media)"

    public var id: String { rawValue }

    public func value(from groups: [SensorGroupSummary]) -> Double? {
        let chip = groups.filter { SensorGroup.chip.contains($0.group) }
        switch self {
        case .chipHottestAverage: return chip.map(\.average).max()
        case .chipMaximum: return chip.map(\.maximum).max()
        case .cpuAverage: return groups.first { $0.group == .cpuPerformance }?.average
        case .gpuAverage: return groups.first { $0.group == .gpu }?.average
        }
    }
}

public struct FanPreset: Codable, Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var name: String
    public var curve: FanCurve
    public var source: TemperatureSource

    public init(id: UUID = UUID(), name: String, curve: FanCurve, source: TemperatureSource = .chipHottestAverage) {
        self.id = id
        self.name = name
        self.curve = curve
        self.source = source
    }

    public static let templates: [FanPreset] = [
        FanPreset(name: "Silenzioso", curve: FanCurve(points: [CurvePoint(50, 0), CurvePoint(70, 20), CurvePoint(85, 60), CurvePoint(95, 100)])),
        FanPreset(name: "Bilanciato", curve: FanCurve(points: [CurvePoint(45, 0), CurvePoint(60, 30), CurvePoint(75, 70), CurvePoint(85, 100)])),
        FanPreset(name: "IA / Carico pesante", curve: FanCurve(points: [CurvePoint(40, 10), CurvePoint(55, 50), CurvePoint(65, 85), CurvePoint(72, 100)])),
    ]
}

/// Settings of the automatic mode. Defaults come from the load tests on this Mac.
public struct AutoSettings: Codable, Equatable, Sendable {
    /// Temperature the controller tries to hold, °C.
    public var target: Double = 65
    public var source: TemperatureSource = .chipHottestAverage
    /// Above this reading on any chip sensor fans go to 100 % immediately.
    public var emergency: Double = 95
    /// Lowest level used while auto is active, %.
    public var floor: Double = 0

    public init() {}
}

/// PI controller with asymmetric slew: ramps up fast, slows down gently, so short load bursts
/// are caught early and fans do not pump up and down. Output is 0–100 % of the fan range.
public struct AutoController: Sendable {
    public var settings: AutoSettings
    public private(set) var output: Double = 0
    private var integral: Double = 0
    private var smoothed: Double?

    // Tuning: at the target the proportional part alone gives `bias` %, each degree above adds
    // `kp` %; the integral removes the residual error over tens of seconds.
    let bias = 55.0
    let kp = 7.0
    let ki = 0.6
    let upRate = 25.0   // % per second
    let downRate = 2.5  // % per second
    let smoothing = 0.5 // EMA weight of the newest sample

    public init(settings: AutoSettings) { self.settings = settings }

    /// Restarts from the fans' current level, so switching to auto does not drop speed abruptly.
    public mutating func reset(startingAt percent: Double = 0) {
        output = min(max(percent, 0), 100)
        integral = 0
        smoothed = nil
    }

    /// - Parameters:
    ///   - temperature: reading of `settings.source`.
    ///   - hottest: hottest chip sensor, for the emergency override.
    ///   - dt: seconds since the previous update.
    public mutating func update(temperature: Double, hottest: Double, dt: Double) -> Double {
        let t = smoothed.map { $0 + (temperature - $0) * smoothing } ?? temperature
        smoothed = t
        let error = t - settings.target
        // Integrate only while it helps: never wind up below 0 % or above 100 %.
        let unclamped = bias + kp * error + integral
        if (unclamped < 100 || error < 0) && (unclamped > 0 || error > 0) {
            integral = min(max(integral + ki * error * dt, -bias), 100 - bias)
        }
        var desired = min(max(bias + kp * error + integral, settings.floor), 100)
        if hottest >= settings.emergency { desired = 100 }
        let step = desired > output ? min(desired - output, upRate * dt) : -min(output - desired, downRate * dt)
        output = min(max(output + step, 0), 100)
        return output
    }
}

/// The user's choice in the menu / window.
public enum ControlMode: Codable, Hashable, Sendable {
    /// macOS manages the fans.
    case system
    case auto
    case manual
    case preset(UUID)
}

/// Manual levels. With `synced`, `all` drives every fan; otherwise `perFan[index]`.
public struct ManualSettings: Codable, Equatable, Sendable {
    public var synced = true
    public var all: Double = 50
    public var perFan: [Int: Double] = [:]

    public init() {}

    public func percent(for fan: Int) -> Double {
        synced ? all : (perFan[fan] ?? all)
    }
}

import Foundation

/// Sensor families used for grouping in the menu and for fan curves.
public enum SensorGroup: String, CaseIterable, Codable, Sendable, Identifiable {
    case cpuPerformance = "CPU P-cores"
    case cpuEfficiency = "CPU E-cores"
    case gpu = "GPU"
    case memory = "Memoria"
    case soc = "SoC (altri)"
    case ssd = "SSD"
    case battery = "Batteria"
    case power = "Alimentazione"
    case enclosure = "Scocca"
    case wireless = "Wi-Fi"
    case other = "Altri"

    public var id: String { rawValue }

    /// Groups that represent the chip and drive fan decisions.
    public static let chip: [SensorGroup] = [.cpuPerformance, .cpuEfficiency, .gpu]
}

public struct Sensor: Sendable, Identifiable, Equatable {
    public let key: String
    public let name: String
    public let group: SensorGroup
    public let value: Double
    public var id: String { key }
}

/// Classifies SMC temperature keys. Known keys get descriptive names; others fall back to
/// prefix-based grouping.
public enum SensorCatalog {
    static let named: [String: String] = [
        "TCMz": "CPU massima (SMC)", "TCMb": "CPU media (SMC)", "TCHP": "CPU package",
        "TAOL": "Ambiente", "Ts0P": "Poggiapolsi sinistro", "Ts1P": "Poggiapolsi destro",
        "TaLP": "Flusso aria sinistro", "TaRF": "Flusso aria destro", "TaTP": "Flusso aria superiore",
        "TW0P": "Modulo Wi-Fi", "TH0x": "SSD (max)", "TB0T": "Batteria", "TB1T": "Batteria cella 1",
        "TB2T": "Batteria cella 2",
    ]

    /// Key naming on M1 Max / macOS 27: Tp* P-cluster, Te* E-cluster, Tg* GPU, Tm* memory,
    /// TC/Td/Th/Ts<digit> other SoC die sensors, TP/TR/TV power delivery.
    public static func classify(_ key: String) -> (name: String, group: SensorGroup) {
        let group = groupFor(key)
        if let name = named[key] { return (name, group) }
        return ("\(group.rawValue) \(key.dropFirst(2))", group)
    }

    static func groupFor(_ key: String) -> SensorGroup {
        let p2 = String(key.prefix(2))
        let third = key.dropFirst(2).first ?? " "
        switch p2 {
        case "Tp": return .cpuPerformance
        case "Te": return .cpuEfficiency
        case "Tg": return .gpu
        case "Tm": return .memory
        case "TC" where key.hasPrefix("TCM") || key == "TCHP" || key == "TCDX": return .cpuPerformance
        case "TC", "Td", "Th": return .soc
        case "Ts" where third.isNumber && key.last != "P": return .soc
        case "TH": return .ssd
        case "TB": return .battery
        case "TW": return .wireless
        case "TP", "TV", "TR", "Tr", "TM", "TS": return .power
        case "Ts", "Ta", "TA": return .enclosure
        default: return .other
        }
    }

    /// Plausible temperature range: filters disconnected sensors and delta/placeholder keys.
    public static func isPlausible(_ value: Double) -> Bool { value > 15 && value < 130 }
}

/// Reads all temperature sensors. Key discovery runs once, at init. Same threading rule as `SMC`.
public final class SensorReader: @unchecked Sendable {
    private let smc: SMC
    public let keys: [String]

    public init(smc: SMC) {
        self.smc = smc
        keys = smc.allKeys().filter { key in
            guard key.hasPrefix("T"), let v = try? smc.read(key), v.type == "flt " || v.type == "sp78",
                  let d = v.double else { return false }
            return SensorCatalog.isPlausible(d)
        }
    }

    public func readAll() -> [Sensor] {
        keys.compactMap { key in
            guard let v = smc.double(key), SensorCatalog.isPlausible(v) else { return nil }
            let c = SensorCatalog.classify(key)
            return Sensor(key: key, name: c.name, group: c.group, value: v)
        }
    }
}

/// One line of the menu summary: e.g. "CPU P-cores 72 °C (max 78)".
public struct SensorGroupSummary: Sendable, Identifiable, Equatable {
    public let group: SensorGroup
    public let average: Double
    public let maximum: Double
    public let count: Int
    public var id: SensorGroup { group }

    public static func summarize(_ sensors: [Sensor]) -> [SensorGroupSummary] {
        let byGroup = Dictionary(grouping: sensors, by: \.group)
        return SensorGroup.allCases.compactMap { g in
            guard let list = byGroup[g], !list.isEmpty else { return nil }
            let values = list.map(\.value)
            return SensorGroupSummary(group: g, average: values.reduce(0, +) / Double(values.count),
                                      maximum: values.max()!, count: values.count)
        }
    }
}

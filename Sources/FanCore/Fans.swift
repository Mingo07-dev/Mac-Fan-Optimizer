import Foundation

/// Snapshot of one fan as reported by the SMC.
public struct FanInfo: Sendable, Equatable, Identifiable, Codable {
    public let index: Int
    public var actual: Double
    public var minimum: Double
    public var maximum: Double
    public var target: Double
    /// 0 = system (automatic), 1 = forced/manual.
    public var mode: Int

    public var id: Int { index }

    public init(index: Int, actual: Double, minimum: Double, maximum: Double, target: Double, mode: Int) {
        self.index = index
        self.actual = actual
        self.minimum = minimum
        self.maximum = maximum
        self.target = target
        self.mode = mode
    }

    /// Converts a 0–100 % level into RPM within this fan's range.
    public func rpm(forPercent percent: Double) -> Double {
        let p = min(max(percent, 0), 100) / 100
        return (minimum + (maximum - minimum) * p).rounded()
    }

    public var percent: Double {
        guard maximum > minimum else { return 0 }
        return min(max((actual - minimum) / (maximum - minimum) * 100, 0), 100)
    }
}

/// Reads fan state (no privileges needed).
public struct FanReader {
    let smc: SMC

    public init(smc: SMC) { self.smc = smc }

    public func fans() -> [FanInfo] {
        let count = Int(smc.double("FNum") ?? 0)
        return (0..<count).map { i in
            FanInfo(index: i,
                    actual: smc.double("F\(i)Ac") ?? 0,
                    minimum: smc.double("F\(i)Mn") ?? 0,
                    maximum: smc.double("F\(i)Mx") ?? 0,
                    target: smc.double("F\(i)Tg") ?? 0,
                    mode: Int(smc.double("F\(i)Md") ?? 0))
        }
    }
}

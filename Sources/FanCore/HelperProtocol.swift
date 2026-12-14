import Foundation

/// Wire protocol between the app and the root helper: one JSON object per line.
public enum HelperConstants {
    public static let label = "com.mingo.macfanoptimizer.helper"
    public static let socketPath = "/var/run/com.mingo.macfanoptimizer.sock"
    public static let installedBinary = "/Library/PrivilegedHelperTools/com.mingo.macfanoptimizer.helper"
    public static let launchdPlist = "/Library/LaunchDaemons/com.mingo.macfanoptimizer.helper.plist"
    /// Bump when the protocol or helper behaviour changes: the app reinstalls on mismatch.
    public static let version = 1
    /// Without commands for this long, the helper gives control back to macOS.
    public static let idleTimeout: TimeInterval = 15
}

public struct HelperRequest: Codable, Sendable {
    public enum Command: String, Codable, Sendable {
        case ping
        /// Force a fan to `rpm` (clamped to its range).
        case setRPM
        /// Give one fan (or all, when `fan` is nil) back to macOS.
        case release
    }

    public var command: Command
    public var fan: Int?
    public var rpm: Double?

    public init(command: Command, fan: Int? = nil, rpm: Double? = nil) {
        self.command = command
        self.fan = fan
        self.rpm = rpm
    }
}

public struct HelperResponse: Codable, Sendable {
    public var ok: Bool
    public var version: Int
    public var error: String?

    public init(ok: Bool, version: Int = HelperConstants.version, error: String? = nil) {
        self.ok = ok
        self.version = version
        self.error = error
    }
}

/// Fan writes that need root. Shared by the helper; kept here so it can be exercised in tests
/// through the `FanWriting` seam.
public protocol FanWriting {
    func setRPM(fan: Int, rpm: Double) throws
    func release(fan: Int?) throws
}

public final class SMCFanWriter: FanWriting {
    private let smc: SMC

    public init(smc: SMC) { self.smc = smc }

    public func setRPM(fan: Int, rpm: Double) throws {
        let info = FanReader(smc: smc).fans()
        guard info.indices.contains(fan) else { throw SMCError.badValue(key: "F\(fan)") }
        let clamped = min(max(rpm, info[fan].minimum), info[fan].maximum)
        if info[fan].mode != 1 { try smc.write("F\(fan)Md", value: 1) }
        try smc.write("F\(fan)Tg", value: clamped)
    }

    public func release(fan: Int?) throws {
        let count = Int(smc.double("FNum") ?? 0)
        for i in fan.map({ [$0] }) ?? Array(0..<count) {
            try smc.write("F\(i)Md", value: 0)
        }
    }
}

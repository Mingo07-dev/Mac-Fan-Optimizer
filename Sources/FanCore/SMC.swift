import Foundation
import IOKit

/// Errors raised while talking to the System Management Controller.
public enum SMCError: Error, CustomStringConvertible {
    case serviceNotFound
    case openFailed(kern_return_t)
    case callFailed(key: String, kern_return_t)
    case smcResult(key: String, UInt8)
    case badValue(key: String)

    public var description: String {
        switch self {
        case .serviceNotFound: return "AppleSMC service not found"
        case .openFailed(let r): return "IOServiceOpen failed (\(r))"
        case .callFailed(let k, let r): return "SMC call for \(k) failed (\(r))"
        case .smcResult(let k, let r): return "SMC returned \(r) for \(k)"
        case .badValue(let k): return "Unsupported value for \(k)"
        }
    }
}

/// Raw value read from an SMC key.
public struct SMCValue: Sendable {
    public let key: String
    public let type: String
    public let bytes: [UInt8]

    /// Numeric interpretation for the common SMC data types; nil if not numeric.
    public var double: Double? {
        switch type {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ", "flag":
            return bytes.first.map(Double.init)
        case "ui16":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case "ui32":
            guard bytes.count >= 4 else { return nil }
            return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
        case "ioft":
            guard bytes.count >= 8 else { return nil }
            var raw: UInt64 = 0
            for i in 0..<8 { raw |= UInt64(bytes[i]) << (8 * UInt64(i)) }
            return Double(raw) / 65536
        default:
            return nil
        }
    }
}

private typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

/// Mirror of the kernel's `SMCKeyData_t` (80 bytes). `padding` keeps the Swift layout
/// identical to C, where `keyInfo` occupies 12 bytes.
private struct SMCKeyData {
    struct Version { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
    struct PLimit { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
    struct KeyInfo { var dataSize: UInt32 = 0; var dataType: UInt32 = 0; var dataAttributes: UInt8 = 0 }

    var key: UInt32 = 0
    var vers = Version()
    var pLimit = PLimit()
    var keyInfo = KeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                           0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

private enum SMCCommand: UInt8 {
    case readKey = 5
    case writeKey = 6
    case keyFromIndex = 8
    case keyInfo = 9
}

func fourCC(_ s: String) -> UInt32 {
    s.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
}

func fourCCString(_ v: UInt32) -> String {
    let chars = [24, 16, 8, 0].map { Character(UnicodeScalar(UInt8((v >> UInt32($0)) & 0xFF))) }
    return String(chars)
}

/// Thin synchronous wrapper around the AppleSMC user client. Not thread-safe: callers must use it
/// from one serial queue (hence `@unchecked Sendable`).
public final class SMC: @unchecked Sendable {
    private var connection: io_connect_t = 0
    private var infoCache: [String: SMCKeyData.KeyInfo] = [:]

    public init() throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { throw SMCError.serviceNotFound }
        defer { IOObjectRelease(service) }
        let r = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard r == kIOReturnSuccess else { throw SMCError.openFailed(r) }
    }

    deinit { IOServiceClose(connection) }

    private func call(_ input: inout SMCKeyData, key: String) throws -> SMCKeyData {
        var output = SMCKeyData()
        var outSize = MemoryLayout<SMCKeyData>.stride
        let r = IOConnectCallStructMethod(connection, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outSize)
        guard r == kIOReturnSuccess else { throw SMCError.callFailed(key: key, r) }
        guard output.result == 0 else { throw SMCError.smcResult(key: key, output.result) }
        return output
    }

    private func info(_ key: String) throws -> SMCKeyData.KeyInfo {
        if let cached = infoCache[key] { return cached }
        var input = SMCKeyData()
        input.key = fourCC(key)
        input.data8 = SMCCommand.keyInfo.rawValue
        let info = try call(&input, key: key).keyInfo
        infoCache[key] = info
        return info
    }

    public func read(_ key: String) throws -> SMCValue {
        let info = try info(key)
        var input = SMCKeyData()
        input.key = fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = SMCCommand.readKey.rawValue
        var output = try call(&input, key: key)
        let count = min(Int(info.dataSize), 32)
        let bytes = withUnsafeBytes(of: &output.bytes) { Array($0.prefix(count)) }
        return SMCValue(key: key, type: fourCCString(info.dataType), bytes: bytes)
    }

    public func double(_ key: String) -> Double? {
        (try? read(key))?.double
    }

    public func write(_ key: String, bytes: [UInt8]) throws {
        let info = try info(key)
        guard bytes.count == Int(info.dataSize) else { throw SMCError.badValue(key: key) }
        var input = SMCKeyData()
        input.key = fourCC(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = SMCCommand.writeKey.rawValue
        withUnsafeMutableBytes(of: &input.bytes) { buf in
            for (i, b) in bytes.enumerated() { buf[i] = b }
        }
        _ = try call(&input, key: key)
    }

    /// Writes a number using the key's own data type.
    public func write(_ key: String, value: Double) throws {
        let type = fourCCString(try info(key).dataType)
        switch type {
        case "flt ":
            let bits = Float(value).bitPattern
            try write(key, bytes: [UInt8(bits & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits >> 16 & 0xFF), UInt8(bits >> 24)])
        case "ui8 ", "flag":
            try write(key, bytes: [UInt8(clamping: Int(value))])
        case "fpe2":
            let raw = UInt16(clamping: Int(value * 4))
            try write(key, bytes: [UInt8(raw >> 8), UInt8(raw & 0xFF)])
        default:
            throw SMCError.badValue(key: key)
        }
    }

    public func keyCount() -> Int {
        Int(double("#KEY") ?? 0)
    }

    public func key(at index: Int) throws -> String {
        var input = SMCKeyData()
        input.data8 = SMCCommand.keyFromIndex.rawValue
        input.data32 = UInt32(index)
        return fourCCString(try call(&input, key: "#\(index)").key)
    }

    public func allKeys() -> [String] {
        (0..<keyCount()).compactMap { try? key(at: $0) }
    }
}

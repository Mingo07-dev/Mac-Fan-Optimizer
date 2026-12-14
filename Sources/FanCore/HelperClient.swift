import Foundation

/// Persistent connection to the root helper. The helper releases the fans when this
/// connection closes, so keep one instance alive while controlling fans.
public final class HelperClient: @unchecked Sendable {
    private var fd: Int32 = -1
    private let lock = NSLock()

    public init() {}

    deinit { disconnect() }

    public var isConnected: Bool { fd >= 0 }

    private func connectIfNeeded() throws {
        guard fd < 0 else { return }
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { throw HelperClientError.unavailable }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (i, b) in HelperConstants.socketPath.utf8.enumerated() where i < buf.count - 1 { buf[i] = b }
        }
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard r == 0 else { close(s); throw HelperClientError.unavailable }
        var noSigPipe: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        fd = s
    }

    public func disconnect() {
        lock.lock(); defer { lock.unlock() }
        if fd >= 0 { close(fd); fd = -1 }
    }

    @discardableResult
    public func send(_ request: HelperRequest) throws -> HelperResponse {
        lock.lock(); defer { lock.unlock() }
        do {
            return try exchange(request)
        } catch {
            // One retry on a fresh connection (helper restarted, idle close...).
            if fd >= 0 { close(fd); fd = -1 }
            return try exchange(request)
        }
    }

    private func exchange(_ request: HelperRequest) throws -> HelperResponse {
        try connectIfNeeded()
        var data = try JSONEncoder().encode(request)
        data.append(0x0A)
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
        guard written == data.count else { throw HelperClientError.io }
        var reply = Data()
        var byte: UInt8 = 0
        while true {
            let n = read(fd, &byte, 1)
            guard n == 1 else { throw HelperClientError.io }
            if byte == 0x0A { break }
            reply.append(byte)
        }
        let response = try JSONDecoder().decode(HelperResponse.self, from: reply)
        if !response.ok { throw HelperClientError.rejected(response.error ?? "unknown") }
        return response
    }

    /// Installed helper version, or nil when no helper answers.
    public func installedVersion() -> Int? {
        (try? send(HelperRequest(command: .ping)))?.version
    }
}

public enum HelperClientError: Error, CustomStringConvertible {
    case unavailable, io, rejected(String)
    public var description: String {
        switch self {
        case .unavailable: return "Helper non disponibile"
        case .io: return "Errore di comunicazione con l'helper"
        case .rejected(let m): return "Helper: \(m)"
        }
    }
}

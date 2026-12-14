import FanCore
import Foundation
import SystemConfiguration

// Root LaunchDaemon. Listens on a Unix socket, accepts only root and the console user, and
// writes fan targets. Gives fans back to macOS when the last client disconnects, after
// `idleTimeout` without commands, and on SIGTERM.

let log = { (msg: String) in FileHandle.standardError.write("fanhelper: \(msg)\n".data(using: .utf8)!) }

let lock = NSLock()
let writer: SMCFanWriter
do { writer = SMCFanWriter(smc: try SMC()) } catch { log("\(error)"); exit(1) }

var clients = 0
var lastCommand = Date()
var forced = false

func releaseAll(reason: String) {
    guard forced else { return }
    do { try writer.release(fan: nil); forced = false; log("released fans (\(reason))") } catch { log("release failed: \(error)") }
}

func consoleUID() -> uid_t? {
    var uid: uid_t = 0
    guard SCDynamicStoreCopyConsoleUser(nil, &uid, nil) != nil else { return nil }
    return uid
}

func handle(_ request: HelperRequest) -> HelperResponse {
    lock.lock(); defer { lock.unlock() }
    lastCommand = Date()
    do {
        switch request.command {
        case .ping: break
        case .setRPM:
            guard let fan = request.fan, let rpm = request.rpm else { return HelperResponse(ok: false, error: "fan/rpm missing") }
            try writer.setRPM(fan: fan, rpm: rpm)
            forced = true
        case .release:
            try writer.release(fan: request.fan)
            if request.fan == nil { forced = false }
        }
        return HelperResponse(ok: true)
    } catch {
        return HelperResponse(ok: false, error: "\(error)")
    }
}

func serve(_ fd: Int32) {
    defer {
        close(fd)
        lock.lock(); clients -= 1; if clients == 0 { releaseAll(reason: "client disconnected") }; lock.unlock()
    }
    let input = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
    var buffer = Data()
    while true {
        let chunk = input.availableData
        if chunk.isEmpty { return }
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            let response: HelperResponse
            if let request = try? JSONDecoder().decode(HelperRequest.self, from: line) {
                response = handle(request)
            } else {
                response = HelperResponse(ok: false, error: "bad request")
            }
            var out = (try? JSONEncoder().encode(response)) ?? Data()
            out.append(0x0A)
            _ = out.withUnsafeBytes { write(fd, $0.baseAddress, out.count) }
        }
        if buffer.count > 65_536 { return }
    }
}


// Socket setup.
unlink(HelperConstants.socketPath)
let server = socket(AF_UNIX, SOCK_STREAM, 0)
guard server >= 0 else { log("socket failed"); exit(1) }
var addr = sockaddr_un()
addr.sun_family = sa_family_t(AF_UNIX)
withUnsafeMutableBytes(of: &addr.sun_path) { buf in
    let path = Array(HelperConstants.socketPath.utf8)
    for (i, b) in path.enumerated() where i < buf.count - 1 { buf[i] = b }
}
let bound = withUnsafePointer(to: &addr) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
}
guard bound == 0, listen(server, 4) == 0 else { log("bind/listen failed: \(errno)"); exit(1) }
chmod(HelperConstants.socketPath, 0o666) // access is enforced per connection via getpeereid

signal(SIGPIPE, SIG_IGN)
for sig in [SIGTERM, SIGINT] {
    signal(sig) { _ in
        try? writer.release(fan: nil)
        unlink(HelperConstants.socketPath)
        exit(0)
    }
}

// Watchdog: hand fans back to macOS if the app stops talking.
Thread.detachNewThread {
    while true {
        Thread.sleep(forTimeInterval: 2)
        lock.lock()
        if Date().timeIntervalSince(lastCommand) > HelperConstants.idleTimeout { releaseAll(reason: "idle timeout") }
        lock.unlock()
    }
}

log("listening on \(HelperConstants.socketPath), version \(HelperConstants.version)")
while true {
    let fd = accept(server, nil, nil)
    if fd < 0 { continue }
    var uid: uid_t = 0, gid: gid_t = 0
    guard getpeereid(fd, &uid, &gid) == 0, uid == 0 || uid == consoleUID() else {
        log("rejected connection from uid \(uid)")
        close(fd)
        continue
    }
    lock.lock(); clients += 1; lock.unlock()
    Thread.detachNewThread { serve(fd) }
}

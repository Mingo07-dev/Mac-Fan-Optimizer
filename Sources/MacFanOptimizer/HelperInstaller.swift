import FanCore
import Foundation

enum HelperInstallError: Error, CustomStringConvertible {
    case resourcesMissing
    case failed(String)

    var description: String {
        switch self {
        case .resourcesMissing: return "Helper non trovato nel bundle dell'app"
        case .failed(let m): return "Installazione helper non riuscita: \(m)"
        }
    }
}

/// Installs the bundled root helper through the standard administrator prompt.
enum HelperInstaller {
    static func install() throws {
        guard let helper = Bundle.main.url(forResource: "fanhelper", withExtension: nil),
              let script = Bundle.main.url(forResource: "install-helper", withExtension: "sh") else {
            throw HelperInstallError.resourcesMissing
        }
        // Copy out of the bundle: a root shell may not be allowed to read protected folders.
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("macfanoptimizer-install-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let stagedHelper = staging.appendingPathComponent("fanhelper")
        let stagedScript = staging.appendingPathComponent("install-helper.sh")
        try fm.copyItem(at: helper, to: stagedHelper)
        try fm.copyItem(at: script, to: stagedScript)

        let command = "/bin/sh \(quoted(stagedScript.path)) \(quoted(stagedHelper.path))"
        let source = "do shell script \"\(command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges with prompt \"Mac Fan Optimizer deve installare il suo helper per controllare le ventole.\""
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            throw HelperInstallError.failed(error[NSAppleScript.errorMessage] as? String ?? "\(error)")
        }
    }

    private static func quoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

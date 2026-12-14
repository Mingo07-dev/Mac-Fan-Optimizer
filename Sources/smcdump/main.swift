import FanCore
import Foundation

// Dev tool: `smcdump keys` lists every key with value; `smcdump temps` lists temperature keys;
// `smcdump fans` shows fan state; `smcdump watch` prints grouped temps + fans every 2 s.
let smc = try SMC()
let command = CommandLine.arguments.dropFirst().first ?? "fans"

func printFans() {
    for fan in FanReader(smc: smc).fans() {
        print("Fan \(fan.index): \(Int(fan.actual)) rpm (min \(Int(fan.minimum)) max \(Int(fan.maximum)) target \(Int(fan.target)) mode \(fan.mode))")
    }
}

switch command {
case "keys":
    for key in smc.allKeys() {
        guard let v = try? smc.read(key) else { continue }
        let num = v.double.map { String(format: "%.2f", $0) } ?? v.bytes.map { String(format: "%02x", $0) }.joined()
        print("\(key) [\(v.type)] \(num)")
    }
case "temps":
    for s in SensorReader(smc: smc).readAll() {
        print(String(format: "%@  %-28@ %6.1f °C  (%@)", s.key, s.name, s.value, s.group.rawValue))
    }
case "watch":
    let reader = SensorReader(smc: smc)
    while true {
        let groups = SensorGroupSummary.summarize(reader.readAll())
        let line = groups.map { "\($0.group.rawValue)=\(Int($0.maximum.rounded()))" }.joined(separator: " ")
        let fans = FanReader(smc: smc).fans().map { "F\($0.index)=\(Int($0.actual))" }.joined(separator: " ")
        print("\(ISO8601DateFormatter().string(from: Date())) \(line) \(fans)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: 2)
    }
case "set":
    // smcdump set <percent> [seconds]: force all fans via the helper, logging temps meanwhile.
    let percent = Double(CommandLine.arguments[2]) ?? 50
    let seconds = Int(CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "60") ?? 60
    let client = HelperClient()
    let reader = SensorReader(smc: smc)
    for t in stride(from: 0, through: seconds, by: 5) {
        for fan in FanReader(smc: smc).fans() {
            try client.send(HelperRequest(command: .setRPM, fan: fan.index, rpm: fan.rpm(forPercent: percent)))
        }
        let g = SensorGroupSummary.summarize(reader.readAll())
        let cpu = g.first { $0.group == .cpuPerformance }
        let gpu = g.first { $0.group == .gpu }
        let fans = FanReader(smc: smc).fans().map { "\(Int($0.actual))" }.joined(separator: "/")
        print(String(format: "t=%3ds  CPU avg %.1f max %.1f  GPU max %.1f  fans %@", t, cpu?.average ?? 0, cpu?.maximum ?? 0, gpu?.maximum ?? 0, fans))
        fflush(stdout)
        if t < seconds { Thread.sleep(forTimeInterval: 5) }
    }
case "release":
    try HelperClient().send(HelperRequest(command: .release))
    printFans()
default:
    printFans()
}

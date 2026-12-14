@testable import FanCore
import XCTest

final class FanCurveTests: XCTestCase {
    let curve = FanCurve(points: [CurvePoint(70, 50), CurvePoint(50, 0), CurvePoint(90, 100)])

    func testFlatBeyondEnds() {
        XCTAssertEqual(curve.percent(at: 20), 0)
        XCTAssertEqual(curve.percent(at: 120), 100)
    }

    func testInterpolatesBetweenUnsortedPoints() {
        XCTAssertEqual(curve.percent(at: 60), 25, accuracy: 0.001)
        XCTAssertEqual(curve.percent(at: 80), 75, accuracy: 0.001)
    }

    func testEmptyCurveIsZero() {
        XCTAssertEqual(FanCurve(points: []).percent(at: 80), 0)
    }
}

final class FanInfoTests: XCTestCase {
    func testPercentToRPM() {
        let fan = FanInfo(index: 0, actual: 3000, minimum: 1200, maximum: 5800, target: 0, mode: 0)
        XCTAssertEqual(fan.rpm(forPercent: 0), 1200)
        XCTAssertEqual(fan.rpm(forPercent: 50), 3500)
        XCTAssertEqual(fan.rpm(forPercent: 150), 5800)
    }
}

final class SensorTests: XCTestCase {
    func testGroupsMatchM1MaxKeys() {
        XCTAssertEqual(SensorCatalog.classify("Tp0A").group, .cpuPerformance)
        XCTAssertEqual(SensorCatalog.classify("Te01").group, .cpuEfficiency)
        XCTAssertEqual(SensorCatalog.classify("Tg0T").group, .gpu)
        XCTAssertEqual(SensorCatalog.classify("TH0x").group, .ssd)
        XCTAssertEqual(SensorCatalog.classify("Th01").group, .soc)
        XCTAssertEqual(SensorCatalog.classify("Ts01").group, .soc)
        XCTAssertEqual(SensorCatalog.classify("Ts0P").group, .enclosure)
        XCTAssertEqual(SensorCatalog.classify("TCMz").group, .cpuPerformance)
    }

    func testSummaryAverageAndMax() {
        let sensors = [
            Sensor(key: "Tp00", name: "", group: .cpuPerformance, value: 60),
            Sensor(key: "Tp01", name: "", group: .cpuPerformance, value: 80),
            Sensor(key: "Tg00", name: "", group: .gpu, value: 50),
        ]
        let s = SensorGroupSummary.summarize(sensors)
        XCTAssertEqual(s.map(\.group), [.cpuPerformance, .gpu])
        XCTAssertEqual(s[0].average, 70)
        XCTAssertEqual(s[0].maximum, 80)
        XCTAssertEqual(TemperatureSource.chipHottestAverage.value(from: s), 70)
        XCTAssertEqual(TemperatureSource.chipMaximum.value(from: s), 80)
    }
}

final class AutoControllerTests: XCTestCase {
    func run(_ c: inout AutoController, temp: Double, hottest: Double? = nil, seconds: Int) -> Double {
        var out = 0.0
        for _ in 0..<(seconds / 2) { out = c.update(temperature: temp, hottest: hottest ?? temp, dt: 2) }
        return out
    }

    func testCoolChipSettlesAtFloor() {
        var c = AutoController(settings: AutoSettings())
        XCTAssertEqual(run(&c, temp: 45, seconds: 120), 0, accuracy: 0.5)
    }

    func testHotChipReachesFullSpeedQuickly() {
        var c = AutoController(settings: AutoSettings())
        XCTAssertEqual(run(&c, temp: 85, seconds: 10), 100, accuracy: 0.5)
    }

    func testRampsDownSlowly() {
        var c = AutoController(settings: AutoSettings())
        _ = run(&c, temp: 85, seconds: 20)
        let after = c.update(temperature: 40, hottest: 40, dt: 2)
        XCTAssertGreaterThanOrEqual(after, 94)
    }

    func testIntegralRaisesOutputOnPersistentOvershoot() {
        var c = AutoController(settings: AutoSettings())
        let early = run(&c, temp: 67, seconds: 6)
        let late = run(&c, temp: 67, seconds: 60)
        XCTAssertGreaterThan(late, early + 10)
    }

    func testEmergencyOverride() {
        var c = AutoController(settings: AutoSettings())
        XCTAssertEqual(run(&c, temp: 50, hottest: 99, seconds: 10), 100, accuracy: 0.5)
    }

    func testFloorRespected() {
        var s = AutoSettings()
        s.floor = 30
        var c = AutoController(settings: s)
        XCTAssertEqual(run(&c, temp: 40, seconds: 60), 30, accuracy: 0.5)
    }
}

final class ManualSettingsTests: XCTestCase {
    func testSyncedUsesAll() {
        var m = ManualSettings()
        m.all = 70
        m.perFan[1] = 20
        XCTAssertEqual(m.percent(for: 1), 70)
        m.synced = false
        XCTAssertEqual(m.percent(for: 1), 20)
        XCTAssertEqual(m.percent(for: 0), 70)
    }
}

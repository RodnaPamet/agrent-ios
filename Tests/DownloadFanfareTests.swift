import XCTest
@testable import Agrent

/// The download fanfare (owner, 2026-12-19): inflect's rain on the first PDF
/// or zip of the day, from where every file lands.
@MainActor
final class DownloadFanfareTests: XCTestCase {
    /// Its own suite, so the phone's real «played today» is never touched.
    private let defaults = UserDefaults(suiteName: "fanfare-\(UUID().uuidString)")!

    func testOncePerLocalDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Sofia")!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 8))!
        let night = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 23))!
        let tomorrow = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 0, minute: 5))!
        XCTAssertTrue(DownloadFanfare.claim(now: morning, defaults: defaults, calendar: calendar))
        XCTAssertFalse(DownloadFanfare.claim(now: night, defaults: defaults, calendar: calendar))
        XCTAssertTrue(DownloadFanfare.claim(now: tomorrow, defaults: defaults, calendar: calendar))
        XCTAssertEqual(DownloadFanfare.day(morning, calendar: calendar), "2026-12-19")
    }

    func testTheRainIsInflects() {
        XCTAssertEqual(ConfettiMotion.bursts.map(\.x), [0.2, 0.5, 0.8])
        XCTAssertEqual(ConfettiMotion.bursts.map(\.at), [0, 0.5, 1.0])
        XCTAssertEqual(ConfettiMotion.perBurst, 40)
        XCTAssertEqual(ConfettiMotion.pieces(at: 0.1, width: 400).count, 40, "the first burst only")
        XCTAssertEqual(ConfettiMotion.pieces(at: 1.2, width: 400).count, 120)
        XCTAssertTrue(ConfettiMotion.pieces(at: ConfettiMotion.end + 0.1, width: 400).isEmpty)
    }

    func testThePiecesFallAndFade() {
        let early = ConfettiMotion.pieces(at: 0.3, width: 400)[0]
        let late = ConfettiMotion.pieces(at: ConfettiMotion.life - 0.05, width: 400)[0]
        XCTAssertGreaterThan(late.position.y, early.position.y)
        XCTAssertLessThan(late.opacity, 0.1)
    }

    /// Both places a file lands play it.
    func testEveryFileLandingPlaysIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for file in ["Agrent/API/FarmRecordAPI.swift", "Agrent/API/ExportsAPI.swift"] {
            let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            XCTAssertTrue(text.contains("DownloadFanfare.downloaded()"), file)
        }
    }
}

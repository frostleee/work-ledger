import Foundation
import XCTest
@testable import WorkLedgerCore

final class IdlePausePolicyTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
    private let threshold: TimeInterval = 10 * 60

    private func candidate(
        elapsed: TimeInterval,
        idle: TimeInterval,
        threshold limit: TimeInterval? = nil
    ) -> Date? {
        IdlePausePolicy.pauseTime(
            for: ActiveTimer(projectID: UUID(), start: start),
            detectedAt: start.addingTimeInterval(elapsed),
            systemIdleSeconds: idle,
            thresholdSeconds: limit ?? threshold
        )
    }

    func testWaitsForBothTheTimerAgeAndSystemInactivityThresholds() {
        XCTAssertNil(candidate(elapsed: 1800, idle: threshold - 1))
        XCTAssertNil(candidate(elapsed: threshold - 1, idle: 1800))
        XCTAssertNil(candidate(elapsed: -60, idle: 1800))
        XCTAssertEqual(
            candidate(elapsed: 1800, idle: threshold),
            start.addingTimeInterval(1200)
        )
        XCTAssertEqual(candidate(elapsed: threshold, idle: threshold), start)
    }

    func testInactivityBeforeTheTimerStartCannotBackdateTheTimer() {
        XCTAssertEqual(candidate(elapsed: 720, idle: 3600), start)
        // A large but finite idle estimate is bounded by the current segment.
        XCTAssertEqual(candidate(elapsed: 720, idle: .greatestFiniteMagnitude), start)
    }

    func testDelayedCheckStillExcludesAllIdleTime() {
        XCTAssertEqual(candidate(elapsed: 3600, idle: 942), start.addingTimeInterval(2658))
    }

    func testInvalidMeasurementsAndThresholdsDoNotStopTheTimer() {
        for invalid in [-1, TimeInterval.nan, .infinity, -.infinity] {
            XCTAssertNil(candidate(elapsed: 1800, idle: invalid))
            XCTAssertNil(candidate(elapsed: 1800, idle: 1800, threshold: invalid))
        }
        XCTAssertNil(candidate(elapsed: 1800, idle: 1800, threshold: 0))
        XCTAssertNil(candidate(elapsed: .infinity, idle: threshold))
    }

    func testIdlePauseSavesOnlyActiveTimeAndPermitsAnExplicitRestart() throws {
        let project = Project(name: "Example")
        var ledger = Ledger(projects: [project])
        try ledger.start(projectID: project.id, at: start)
        let now = start.addingTimeInterval(1800)
        let timer = try XCTUnwrap(ledger.active)
        let end = try XCTUnwrap(
            IdlePausePolicy.pauseTime(
                for: timer, detectedAt: now, systemIdleSeconds: threshold, thresholdSeconds: threshold
            )
        )
        XCTAssertEqual(ledger.active, timer, "Evaluation does not modify the ledger")

        try ledger.stop(at: end)
        XCTAssertNil(ledger.active)
        XCTAssertEqual(ledger.sessions.count, 1)
        XCTAssertEqual(ledger.sessions.first?.start, start)
        XCTAssertEqual(ledger.sessions.first?.end, start.addingTimeInterval(1200))

        try ledger.start(projectID: project.id, at: now)
        XCTAssertEqual(ledger.active?.start, now)
        XCTAssertEqual(ledger.sessions.count, 1)
    }

    func testIdleFromTheStartDoesNotWriteAnEmptySession() throws {
        let project = Project(name: "Example")
        var ledger = Ledger(projects: [project])
        try ledger.start(projectID: project.id, at: start)
        let end = try XCTUnwrap(candidate(elapsed: 720, idle: 800))
        try ledger.stop(at: end)
        XCTAssertNil(ledger.active)
        XCTAssertTrue(ledger.sessions.isEmpty)
    }
}

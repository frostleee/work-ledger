import Foundation
import WorkLedgerCore
import XCTest

final class LedgerTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 1_767_225_600)

    private func time(_ minutes: Int) -> Date {
        epoch.addingTimeInterval(TimeInterval(minutes * 60))
    }

    private func projects() -> (Ledger, Project, Project) {
        let alpha = Project(name: "Alpha")
        let beta = Project(name: "Beta")
        return (Ledger(projects: [alpha, beta]), alpha, beta)
    }

    private func range(_ from: Int, _ to: Int) -> DateInterval {
        DateInterval(start: time(from), end: time(to))
    }

    func testSwitchEndsPreviousTimerAndStartsNextAtSameInstant() throws {
        var (ledger, alpha, beta) = projects()
        try ledger.start(projectID: alpha.id, at: time(0))
        try ledger.start(projectID: beta.id, at: time(35))

        XCTAssertEqual(ledger.sessions.count, 1)
        XCTAssertEqual(ledger.sessions.first?.projectID, alpha.id)
        XCTAssertEqual(ledger.sessions.first?.start, time(0))
        XCTAssertEqual(ledger.sessions.first?.end, time(35))
        XCTAssertEqual(ledger.active?.projectID, beta.id)
        XCTAssertEqual(ledger.active?.start, time(35))

        try ledger.stop(at: time(55))
        XCTAssertNil(ledger.active)
        XCTAssertEqual(ledger.duration(projectID: beta.id, in: range(0, 60), now: time(60)), 20 * 60)
    }

    func testUnknownProjectSwitchLeavesCurrentTimerUntouched() throws {
        var (ledger, alpha, _) = projects()
        try ledger.start(projectID: alpha.id, at: time(1))
        let original = ledger
        XCTAssertThrowsError(try ledger.start(projectID: UUID(), at: time(25)))
        XCTAssertEqual(ledger, original)
    }

    func testManualEntryRejectsOverlapAcrossProjectsButAllowsAdjacentEntries() throws {
        var (ledger, alpha, beta) = projects()
        let first = Session(projectID: alpha.id, start: time(10), end: time(30), note: "First")
        try ledger.saveSession(first)
        let original = ledger
        XCTAssertThrowsError(
            try ledger.saveSession(Session(projectID: beta.id, start: time(29), end: time(36), note: "Overlap"))
        )
        XCTAssertEqual(ledger, original)

        let adjacent = Session(projectID: beta.id, start: time(30), end: time(36), note: "Adjacent")
        try ledger.saveSession(adjacent)
        XCTAssertEqual(ledger.sessions.count, 2)

        var edited = adjacent
        edited.note = "Revised"
        try ledger.saveSession(edited)
        XCTAssertEqual(ledger.sessions.count, 2)
        XCTAssertEqual(ledger.sessions.first { $0.id == adjacent.id }?.note, "Revised")
        ledger.deleteSession(id: first.id)
        XCTAssertEqual(ledger.sessions.map(\.id), [adjacent.id])
    }

    func testManualEntryOverlapWithRunningTimerDoesNotMutateLedger() throws {
        var (ledger, alpha, beta) = projects()
        try ledger.start(projectID: alpha.id, at: time(60))
        let original = ledger
        XCTAssertThrowsError(
            try ledger.saveSession(Session(projectID: beta.id, start: time(45), end: time(75), note: "Overlap"))
        )
        XCTAssertEqual(ledger, original)

        try ledger.saveSession(Session(projectID: beta.id, start: time(40), end: time(60), note: "Before"))
        XCTAssertEqual(ledger.sessions.count, 1)
        XCTAssertEqual(ledger.active?.projectID, alpha.id)
    }

    func testLoggedAndLiveTimeIsClippedAtMidnightAndMonthEnd() throws {
        var (ledger, alpha, _) = projects()
        let midnight = time(0) // 2026-01-01 00:00 UTC
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let day = try XCTUnwrap(utc.dateInterval(of: .day, for: midnight))
        let january = try XCTUnwrap(utc.dateInterval(of: .month, for: midnight))
        let december = try XCTUnwrap(utc.dateInterval(of: .month, for: time(-1)))
        XCTAssertEqual(day.start, midnight)
        XCTAssertEqual(december.end, january.start)

        try ledger.saveSession(Session(projectID: alpha.id, start: time(-15), end: time(25), note: "Crosses midnight"))
        let liveStart = january.end.addingTimeInterval(-15 * 60)
        let liveNow = january.end.addingTimeInterval(10 * 60)
        let february = try XCTUnwrap(utc.dateInterval(of: .month, for: liveNow))
        try ledger.start(projectID: alpha.id, at: liveStart)

        XCTAssertEqual(ledger.duration(projectID: alpha.id, in: december, now: liveNow), 15 * 60)
        XCTAssertEqual(ledger.duration(projectID: alpha.id, in: day, now: liveNow), 25 * 60)
        XCTAssertEqual(ledger.duration(projectID: alpha.id, in: january, now: liveNow), 40 * 60)
        XCTAssertEqual(ledger.duration(projectID: alpha.id, in: february, now: liveNow), 10 * 60)
    }

    func testBillableFilterCountsBillableTimeAndLiveTimerOnly() throws {
        var (ledger, alpha, beta) = projects()
        try ledger.saveSession(Session(projectID: alpha.id, start: time(0), end: time(15), note: "Billable"))
        try ledger.saveSession(Session(projectID: alpha.id, start: time(15), end: time(25), note: "Unpaid", billable: false))
        try ledger.saveSession(Session(projectID: beta.id, start: time(25), end: time(35), note: "Another project"))
        try ledger.start(projectID: alpha.id, at: time(40))

        XCTAssertEqual(ledger.duration(projectID: alpha.id, in: range(0, 60), now: time(50)), 35 * 60)
        XCTAssertEqual(ledger.duration(projectID: alpha.id, in: range(0, 60), now: time(50), billableOnly: true), 25 * 60)
    }

    func testRestartRestoresContractsEntriesAndRunningTimer() throws {
        let url = try storageURL()
        var ledger = Ledger()
        let fixed = Project(name: "Fixed contract", kind: .fixed, currency: "EUR", rate: Decimal(3200),
                            dailyMinutes: 240, monthlyMinutes: 4800, extraHourlyRate: Decimal(40))
        try ledger.saveProject(fixed)
        try ledger.saveSession(Session(projectID: fixed.id, start: time(7), end: time(27), note: "Review", billable: false))
        try ledger.start(projectID: fixed.id, at: time(31))

        try LedgerStore(url: url).save(ledger)
        let reopenedStore = LedgerStore(url: url)
        var reopened = try reopenedStore.load()
        XCTAssertEqual(reopened, ledger)
        XCTAssertEqual(reopened.duration(projectID: fixed.id, in: range(0, 100), now: time(61)), 50 * 60)

        try reopened.stop(at: time(61))
        try reopenedStore.save(reopened)
        XCTAssertEqual(try LedgerStore(url: url).load(), reopened)
        XCTAssertNil(reopened.active)
        XCTAssertEqual(reopened.sessions.count, 2)
    }

    func testCorruptLedgerThrowsAndLeavesOriginalBytesIntact() throws {
        let url = try storageURL()
        let corruptBytes = Data("{not valid json".utf8)
        try corruptBytes.write(to: url)
        XCTAssertThrowsError(try LedgerStore(url: url).load())
        XCTAssertEqual(try Data(contentsOf: url), corruptBytes)
    }

    func testFixedEstimateDoesNotTreatPotentialOverageAsAgreedAmount() {
        let project = Project(name: "Fixed", kind: .fixed, rate: 3_200,
                              dailyMinutes: 240, monthlyMinutes: 4_800, extraHourlyRate: 40)
        let withinLimit = project.monthlyEstimate(billableSeconds: 80 * 3_600)
        XCTAssertEqual(withinLimit.baseAmount, 3_200)
        XCTAssertEqual(withinLimit.unapprovedExtraSeconds, 0)
        XCTAssertNil(withinLimit.potentialExtraAmount)

        let overtime = project.monthlyEstimate(billableSeconds: 81.5 * 3_600)
        XCTAssertEqual(overtime.baseAmount, 3_200)
        XCTAssertEqual(overtime.unapprovedExtraSeconds, 90 * 60)
        XCTAssertEqual(overtime.potentialExtraAmount, 60)
    }

    func testHourlyEstimateUsesFractionalBillableHours() {
        let project = Project(name: "Hourly", kind: .hourly, rate: 40)
        let estimate = project.monthlyEstimate(billableSeconds: 2.25 * 3_600)
        XCTAssertEqual(estimate.baseAmount, 90)
        XCTAssertEqual(estimate.unapprovedExtraSeconds, 0)
        XCTAssertNil(estimate.potentialExtraAmount)
    }

    private func storageURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("ledger.json")
    }
}

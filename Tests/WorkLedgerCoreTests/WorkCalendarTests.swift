import Foundation
import XCTest
@testable import WorkLedgerCore

final class WorkCalendarTests: XCTestCase {
    private func date(_ string: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: string))
    }

    func testSessionSplitsAtMidnightAndMonthEnd() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Dubai"))
        let project = Project(name: "Example")
        let start = try date("2026-07-31T23:40:00+04:00")
        let midnight = try date("2026-08-01T00:00:00+04:00")
        let end = try date("2026-08-01T00:20:00+04:00")
        let ledger = Ledger(projects: [project], sessions: [
            Session(projectID: project.id, start: start, end: end, note: "Notes", billable: false)
        ])
        let july = try XCTUnwrap(calendar.dateInterval(of: .month, for: start))
        let august = try XCTUnwrap(calendar.dateInterval(of: .month, for: end))
        let julyReport = ledger.workByDay(in: july, calendar: calendar, now: end)
        let julyEntry = try XCTUnwrap(julyReport[calendar.startOfDay(for: start)]?.first)
        let augustEntry = try XCTUnwrap(ledger.workByDay(in: august, calendar: calendar, now: end)[midnight]?.first)
        XCTAssertEqual(julyEntry.duration, 1200)
        XCTAssertEqual(augustEntry.duration, 1200)
        XCTAssertEqual(julyEntry.end, midnight)
        XCTAssertEqual(augustEntry.start, midnight)
        XCTAssertEqual(augustEntry.note, "Notes")
        XCTAssertFalse(augustEntry.billable)
    }

    func testProjectFilterCountsChildrenAndRunningOnce() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "GMT"))
        let parent = Project(name: "Client")
        let child = Project(name: "API", parentID: parent.id)
        let other = Project(name: "Other")
        let day = try date("2026-08-01T00:00:00Z")
        let now = day.addingTimeInterval(660)
        let ledger = Ledger(projects: [parent, child, other], sessions: [
            Session(projectID: parent.id, start: day, end: day.addingTimeInterval(120)),
            Session(projectID: other.id, start: day.addingTimeInterval(120), end: day.addingTimeInterval(360))
        ], active: ActiveTimer(projectID: child.id, start: day.addingTimeInterval(360)))
        let month = try XCTUnwrap(calendar.dateInterval(of: .month, for: day))
        let all = ledger.workByDay(in: month, calendar: calendar, now: now)[day] ?? []
        let rolled = ledger.workByDay(in: month, calendar: calendar, now: now, projectID: parent.id)[day] ?? []
        let direct = ledger.workByDay(in: month, calendar: calendar, now: now, projectID: child.id)[day] ?? []
        XCTAssertEqual(all.map(\.duration), [120, 240, 300])
        XCTAssertEqual(rolled.map(\.duration), [120, 300])
        XCTAssertEqual(direct.map(\.duration), [300])
        XCTAssertTrue(direct.first?.running == true)
        XCTAssertTrue(ledger.workByDay(in: month, calendar: calendar, now: now, projectID: UUID()).isEmpty)
    }

    func testDayBoundaryDuringDaylightSavingTransition() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let project = Project(name: "DST")
        let start = try date("2026-03-08T00:00:00-05:00")
        let end = try date("2026-03-09T01:00:00-04:00")
        let ledger = Ledger(projects: [project], sessions: [Session(projectID: project.id, start: start, end: end)])
        let month = try XCTUnwrap(calendar.dateInterval(of: .month, for: start))
        let report = ledger.workByDay(in: month, calendar: calendar, now: end)
        XCTAssertEqual(report[start]?.first?.duration, 23 * 3600)
        XCTAssertEqual(report[calendar.startOfDay(for: end)]?.first?.duration, 3600)
    }
}

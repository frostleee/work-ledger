import Foundation
import XCTest
@testable import WorkLedgerCore

final class OvertimeMonitorTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    func testDailyCrossingIsExactAndNotRepeatedOnRestart() throws {
        let project = Project(name: "Main", dailyMinutes: 5)
        var ledger = Ledger(projects: [project])
        var monitor = OvertimeMonitor()
        try ledger.start(projectID: project.id, at: date(2, 9))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 9), calendar: calendar))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 9, 4, 59), calendar: calendar))
        XCTAssertEqual(monitor.update(ledger: ledger, at: date(2, 9, 5), calendar: calendar),
                       OvertimeNotice(projectName: "Main", limit: .daily))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 9, 6), calendar: calendar))
        try ledger.stop(at: date(2, 9, 7))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 9, 7), calendar: calendar))
        try ledger.start(projectID: project.id, at: date(2, 10))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10), calendar: calendar))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10, 1), calendar: calendar))
    }

    func testRestoredOverLimitAndMissingLimitsDoNotNotify() throws {
        let project = Project(name: "Main", dailyMinutes: 5)
        let other = Project(name: "No limit")
        var ledger = Ledger(projects: [project, other])
        var monitor = OvertimeMonitor()
        try ledger.start(projectID: project.id, at: date(2, 9))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 9, 6), calendar: calendar))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 9, 7), calendar: calendar))
        try ledger.start(projectID: other.id, at: date(2, 10))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10), calendar: calendar))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 11), calendar: calendar))
    }

    func testParentRollupAndFixedMonthlyBillableTime() throws {
        let parent = Project(name: "Contract", kind: .fixed, dailyMinutes: 20, monthlyMinutes: 10)
        let child = Project(name: "Task", parentID: parent.id)
        let sessions = [
            Session(projectID: child.id, start: date(2, 9), end: date(2, 9, 6)),
            Session(projectID: parent.id, start: date(2, 9, 7), end: date(2, 9, 17), billable: false)
        ]
        var ledger = Ledger(projects: [parent, child], sessions: sessions)
        var monitor = OvertimeMonitor()
        try ledger.start(projectID: child.id, at: date(2, 10))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10), calendar: calendar))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10, 3, 59), calendar: calendar))
        XCTAssertEqual(monitor.update(ledger: ledger, at: date(2, 10, 4), calendar: calendar),
                       OvertimeNotice(projectName: "Contract", limit: .monthly))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10, 5), calendar: calendar))
    }

    func testDailyResetsAcrossMidnightWhileTimerKeepsRunning() throws {
        let project = Project(name: "Main", dailyMinutes: 2)
        var ledger = Ledger(projects: [project])
        var monitor = OvertimeMonitor()
        try ledger.start(projectID: project.id, at: date(2, 23, 55))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 23, 55), calendar: calendar))
        XCTAssertEqual(monitor.update(ledger: ledger, at: date(2, 23, 57), calendar: calendar)?.limit, .daily)
        XCTAssertNil(monitor.update(ledger: ledger, at: date(3, 0, 1), calendar: calendar))
        XCTAssertEqual(monitor.update(ledger: ledger, at: date(3, 0, 2), calendar: calendar)?.limit, .daily)
    }

    func testNoNoticeWithoutActiveTimerOrForBackdatedEdits() throws {
        let project = Project(name: "Main", dailyMinutes: 5)
        var ledger = Ledger(projects: [project])
        var monitor = OvertimeMonitor()
        try ledger.start(projectID: project.id, at: date(2, 10))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10), calendar: calendar))
        try ledger.saveSession(Session(projectID: project.id, start: date(2, 9), end: date(2, 9, 6)))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10, 1), calendar: calendar))
        try ledger.stop(at: date(2, 10, 2))
        XCTAssertNil(monitor.update(ledger: ledger, at: date(2, 10, 2), calendar: calendar))
    }
}

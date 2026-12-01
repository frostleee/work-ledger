import Foundation
import WorkLedgerCore
import XCTest

final class HierarchyTests: XCTestCase {
    private let epoch = Date(timeIntervalSinceReferenceDate: 750_000_000)

    private func time(_ minute: Int) -> Date {
        epoch.addingTimeInterval(TimeInterval(minute * 60))
    }

    private func family() throws -> (Ledger, Project, Project, Project) {
        var ledger = Ledger()
        let root = Project(name: "Client")
        var first = Project(name: "Backend")
        var second = Project(name: "Support")
        first.parentID = root.id
        second.parentID = root.id
        try ledger.saveProject(root)
        try ledger.saveProject(first)
        try ledger.saveProject(second)
        return (ledger, root, first, second)
    }

    func testOlderJSONWithoutParentIDLoadsAndStaysFlat() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("ledger.json")
        let older = """
        {
          "projects": [{"id":"65B20061-8D66-4841-BCBD-ACF6326EB883","name":"Old client","kind":"hourly","currency":"EUR","rate":45}],
          "sessions": [{"id":"574E5D27-95D2-41F4-BDE6-A75BFB1B7DD7","projectID":"65B20061-8D66-4841-BCBD-ACF6326EB883","start":100,"end":200,"note":"Old entry","billable":true}],
          "active": null
        }
        """
        try Data(older.utf8).write(to: url)
        let store = LedgerStore(url: url)
        let ledger = try store.load()
        let project = try XCTUnwrap(ledger.projects.first)
        XCTAssertNil(project.parentID)
        XCTAssertTrue(ledger.children(of: project.id).isEmpty)
        XCTAssertEqual(ledger.sessions.first?.note, "Old entry")
        XCTAssertEqual(ledger.sessions.first?.projectID, project.id)
        try store.save(ledger)
        XCTAssertEqual(try store.load(), ledger)
    }

    func testParentRollupIncludesOwnChildAndActiveTimeExactlyOnce() throws {
        var (ledger, parent, child, sibling) = try family()
        try ledger.saveSession(Session(projectID: parent.id, start: time(0), end: time(10)))
        try ledger.saveSession(Session(projectID: child.id, start: time(10), end: time(40)))
        try ledger.saveSession(Session(projectID: child.id, start: time(40), end: time(60), billable: false))
        try ledger.start(projectID: sibling.id, at: time(60))

        let now = time(90)
        let interval = DateInterval(start: time(5), end: time(100))
        XCTAssertEqual(Set(ledger.children(of: parent.id).map(\.id)), [child.id, sibling.id])
        XCTAssertEqual(Set(ledger.projectIDs(includingChildrenOf: parent.id)), [parent.id, child.id, sibling.id])
        XCTAssertEqual(ledger.duration(projectID: parent.id, in: interval, now: now), 85 * 60)
        XCTAssertEqual(ledger.duration(projectID: parent.id, in: interval, now: now, billableOnly: true), 65 * 60)
        XCTAssertEqual(ledger.duration(projectID: parent.id, in: interval, now: now, includeChildren: false), 5 * 60)
        XCTAssertEqual(ledger.duration(projectID: child.id, in: interval, now: now), 50 * 60)
        XCTAssertEqual(ledger.duration(projectID: child.id, in: interval, now: now, billableOnly: true), 30 * 60)
    }

    func testLeafDeleteKeepsParentSiblingAndTheirHistory() throws {
        var (ledger, parent, child, sibling) = try family()
        try ledger.saveSession(Session(projectID: parent.id, start: time(0), end: time(10)))
        try ledger.saveSession(Session(projectID: child.id, start: time(10), end: time(20)))
        try ledger.saveSession(Session(projectID: sibling.id, start: time(20), end: time(30)))
        try ledger.start(projectID: sibling.id, at: time(30))

        try ledger.deleteProject(id: child.id)
        XCTAssertEqual(Set(ledger.projects.map(\.id)), [parent.id, sibling.id])
        XCTAssertEqual(Set(ledger.sessions.map(\.projectID)), [parent.id, sibling.id])
        XCTAssertEqual(ledger.active?.projectID, sibling.id)
    }

    func testParentDeleteCascadesOnlyAfterDescendantTimerStops() throws {
        var (ledger, parent, child, sibling) = try family()
        let independent = Project(name: "Independent")
        try ledger.saveProject(independent)
        try ledger.saveSession(Session(projectID: parent.id, start: time(0), end: time(10)))
        try ledger.saveSession(Session(projectID: child.id, start: time(10), end: time(20)))
        try ledger.saveSession(Session(projectID: independent.id, start: time(20), end: time(30)))
        try ledger.start(projectID: sibling.id, at: time(30))

        let running = ledger
        XCTAssertThrowsError(try ledger.deleteProject(id: parent.id))
        XCTAssertThrowsError(try ledger.deleteProject(id: sibling.id))
        XCTAssertEqual(ledger, running)

        try ledger.stop(at: time(40))
        try ledger.deleteProject(id: parent.id)
        XCTAssertEqual(ledger.projects.map(\.id), [independent.id])
        XCTAssertEqual(ledger.sessions.map(\.projectID), [independent.id])
        XCTAssertNil(ledger.active)
    }

    func testRejectsDeepCyclicAndMissingParentsWithoutChangingLedger() throws {
        var (ledger, parent, child, _) = try family()
        let original = ledger
        var deep = Project(name: "Deep")
        deep.parentID = child.id
        XCTAssertThrowsError(try ledger.saveProject(deep))

        var cyclic = parent
        cyclic.parentID = child.id
        XCTAssertThrowsError(try ledger.saveProject(cyclic))

        var selfParent = Project(name: "Self cycle")
        selfParent.parentID = selfParent.id
        XCTAssertThrowsError(try ledger.saveProject(selfParent))

        var missing = Project(name: "Missing")
        missing.parentID = UUID()
        XCTAssertThrowsError(try ledger.saveProject(missing))
        XCTAssertEqual(ledger, original)
    }
}

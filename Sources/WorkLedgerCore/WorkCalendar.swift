import Foundation

/// A session's portion that falls on one local calendar day.
public struct CalendarWorkEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let projectID: UUID
    public let start: Date
    public let end: Date
    public let note: String
    public let billable: Bool
    public let running: Bool

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

extension Ledger {
    /// Returns only worked days; keys are local starts of day.
    public func workByDay(
        in interval: DateInterval, calendar: Calendar, now: Date, projectID: UUID? = nil
    ) -> [Date: [CalendarWorkEntry]] {
        let projectIDs = projectID.map { self.projectIDs(includingChildrenOf: $0) }
        var result: [Date: [CalendarWorkEntry]] = [:]

        func record(_ id: UUID, _ owner: UUID, _ start: Date, _ end: Date,
                    note: String, billable: Bool, running: Bool) {
            guard projectIDs?.contains(owner) ?? true else { return }
            var cursor = max(start, interval.start)
            let limit = min(end, interval.end)
            while cursor < limit {
                guard let day = calendar.dateInterval(of: .day, for: cursor) else { break }
                let boundary = min(day.end, limit)
                guard boundary > cursor else { break }
                result[day.start, default: []].append(CalendarWorkEntry(
                    id: id, projectID: owner, start: cursor, end: boundary,
                    note: note, billable: billable, running: running
                ))
                cursor = boundary
            }
        }

        for session in sessions {
            record(session.id, session.projectID, session.start, session.end,
                   note: session.note, billable: session.billable, running: false)
        }
        if let active {
            record(active.projectID, active.projectID, active.start, now,
                   note: "", billable: true, running: true)
        }
        return result.mapValues { $0.sorted { $0.start < $1.start } }
    }
}

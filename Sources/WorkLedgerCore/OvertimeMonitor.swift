import Foundation

public enum OvertimeLimit: Hashable, Sendable {
    case daily
    case monthly

    fileprivate var component: Calendar.Component {
        switch self {
        case .daily: .day
        case .monthly: .month
        }
    }
}

public struct OvertimeNotice: Equatable, Sendable {
    public let projectName: String
    public let limit: OvertimeLimit
}

/// Emits a notice on a live crossing, at most once per project's day or month.
/// State is intentionally in-memory: opening the app on an already-over-limit timer is silent.
public struct OvertimeMonitor {
    private struct Observation {
        let active: ActiveTimer
        let date: Date
    }

    private struct Occurrence: Hashable {
        let projectID: UUID
        let limit: OvertimeLimit
        let intervalStart: Date
    }

    private var previous: Observation?
    private var sent: Set<Occurrence> = []

    public init() {}

    public mutating func update(
        ledger: Ledger, at now: Date, calendar: Calendar = .current
    ) -> OvertimeNotice? {
        let day = calendar.dateInterval(of: .day, for: now)
        let month = calendar.dateInterval(of: .month, for: now)
        // Keep only current occurrences so old projects and periods do not accumulate.
        sent = sent.filter { key in
            key.intervalStart == (key.limit == .daily ? day?.start : month?.start)
        }

        let last = previous
        previous = ledger.active.map { Observation(active: $0, date: now) }
        guard let active = ledger.active, let last, last.active == active,
              now > last.date, now >= active.start,
              let activeProject = ledger.projects.first(where: { $0.id == active.projectID }),
              let project = ledger.projects.first(where: { $0.id == activeProject.parentID ?? activeProject.id })
        else { return nil }

        var notice: OvertimeNotice?
        let limits: [(OvertimeLimit, Int?, DateInterval?, Bool)] = [
            (.monthly, project.monthlyMinutes, month, project.kind == .fixed),
            (.daily, project.dailyMinutes, day, false)
        ]
        for (limit, minutes, interval, billableOnly) in limits {
            guard let minutes, minutes > 0, let interval else { continue }
            let key = Occurrence(projectID: project.id, limit: limit, intervalStart: interval.start)
            guard !sent.contains(key) else { continue }
            let cap = Double(minutes) * 60
            // Compare the same journal twice so an edit that backdates extra time
            // cannot by itself look like an elapsed-time crossing.
            let before = ledger.duration(
                projectID: project.id, in: interval, now: max(last.date, interval.start),
                billableOnly: billableOnly
            )
            guard before < cap else { continue }
            let elapsed = ledger.duration(
                projectID: project.id, in: interval, now: now, billableOnly: billableOnly
            )
            if elapsed >= cap {
                sent.insert(key)
                // A simultaneous crossing needs only one banner (prefer the month).
                if notice == nil {
                    notice = OvertimeNotice(projectName: project.name, limit: limit)
                }
            }
        }
        return notice
    }
}

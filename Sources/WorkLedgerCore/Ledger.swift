import Foundation

public enum ContractKind: String, Codable, CaseIterable, Sendable {
    case hourly
    case fixed
}

public struct Project: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: ContractKind
    public var currency: String
    /// Hourly rate for hourly contracts; total monthly fee for fixed contracts.
    public var rate: Decimal
    public var dailyMinutes: Int?
    public var monthlyMinutes: Int?
    public var extraHourlyRate: Decimal?
    public var parentID: UUID?

    public init(
        id: UUID = UUID(), name: String, kind: ContractKind = .hourly,
        currency: String = "EUR", rate: Decimal = 0, dailyMinutes: Int? = nil,
        monthlyMinutes: Int? = nil, extraHourlyRate: Decimal? = nil, parentID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.currency = currency
        self.rate = rate
        self.dailyMinutes = dailyMinutes
        self.monthlyMinutes = monthlyMinutes
        self.extraHourlyRate = extraHourlyRate
        self.parentID = parentID
    }
}

public struct Session: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var projectID: UUID
    public var start: Date
    public var end: Date
    public var note: String
    public var billable: Bool

    public init(
        id: UUID = UUID(), projectID: UUID, start: Date, end: Date,
        note: String = "", billable: Bool = true
    ) {
        self.id = id
        self.projectID = projectID
        self.start = start
        self.end = end
        self.note = note
        self.billable = billable
    }
}

public struct ActiveTimer: Codable, Equatable, Sendable {
    public var projectID: UUID
    public var start: Date

    public init(projectID: UUID, start: Date) {
        self.projectID = projectID
        self.start = start
    }
}

public enum LedgerError: LocalizedError, Equatable, Sendable {
    case invalidProjectName, invalidCurrency, invalidRate, invalidLimit
    case missingProject, invalidTimeRange, overlappingSession
    case invalidParent, projectHasActiveTimer

    public var errorDescription: String? {
        switch self {
        case .invalidProjectName: "Enter a project name."
        case .invalidCurrency: "Enter a three-letter currency code, such as EUR."
        case .invalidRate: "Rates must be nonnegative numbers."
        case .invalidLimit: "Time limits must be greater than zero."
        case .missingProject: "That project no longer exists."
        case .invalidParent: "Choose an existing top-level project as the parent. A project with subprojects must remain top-level."
        case .projectHasActiveTimer: "Stop the running timer before deleting this project."
        case .invalidTimeRange: "Check that the end time is after the start time."
        case .overlappingSession: "That time overlaps another entry or the running timer."
        }
    }
}

public struct Ledger: Codable, Equatable, Sendable {
    public var projects: [Project]
    public var sessions: [Session]
    public var active: ActiveTimer?

    public init(projects: [Project] = [], sessions: [Session] = [], active: ActiveTimer? = nil) {
        self.projects = projects
        self.sessions = sessions
        self.active = active
    }

    /// Starts a timer or switches projects at one timestamp. Starting the running project is a no-op.
    public mutating func start(projectID: UUID, at date: Date) throws {
        guard projects.contains(where: { $0.id == projectID }) else { throw LedgerError.missingProject }
        guard date.timeIntervalSinceReferenceDate.isFinite else { throw LedgerError.invalidTimeRange }
        guard active?.projectID != projectID else { return }
        guard !sessions.contains(where: { $0.end > date }) else { throw LedgerError.overlappingSession }
        var copy = self
        try copy.stop(at: date)
        copy.active = ActiveTimer(projectID: projectID, start: date)
        self = copy
    }

    /// An immediate stop produces no empty session.
    public mutating func stop(at date: Date) throws {
        guard let timer = active else { return }
        guard date.timeIntervalSinceReferenceDate.isFinite, date >= timer.start else {
            throw LedgerError.invalidTimeRange
        }
        var copy = self
        copy.active = nil
        if date > timer.start {
            try copy.saveSession(Session(projectID: timer.projectID, start: timer.start, end: date))
        }
        self = copy
    }

    public mutating func saveProject(_ project: Project) throws {
        var clean = project
        clean.name = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
        clean.currency = project.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.name.isEmpty else { throw LedgerError.invalidProjectName }
        let currencyBytes = clean.currency.utf8
        guard currencyBytes.count == 3, currencyBytes.allSatisfy({ (65...90).contains($0) }) else {
            throw LedgerError.invalidCurrency
        }
        guard !clean.rate.isNaN, clean.rate >= 0,
              clean.extraHourlyRate.map({ !$0.isNaN && $0 >= 0 }) ?? true
        else { throw LedgerError.invalidRate }
        guard clean.dailyMinutes.map({ $0 > 0 }) ?? true,
              clean.monthlyMinutes.map({ $0 > 0 }) ?? true
        else { throw LedgerError.invalidLimit }
        if let parentID = clean.parentID {
            guard parentID != clean.id,
                  let parent = projects.first(where: { $0.id == parentID }),
                  parent.parentID == nil,
                  !projects.contains(where: { $0.parentID == clean.id })
            else { throw LedgerError.invalidParent }
        }
        if let index = projects.firstIndex(where: { $0.id == clean.id }) {
            projects[index] = clean
        } else {
            projects.append(clean)
        }
    }

    public func children(of id: UUID) -> [Project] {
        projects.filter { $0.parentID == id }
    }

    /// The project and its direct children, if any. Hierarchy mutations are limited to one level.
    public func projectIDs(includingChildrenOf id: UUID) -> Set<UUID> {
        Set([id] + children(of: id).map(\.id))
    }

    /// Deletes the project, its subprojects, and their entries. A running timer blocks deletion.
    public mutating func deleteProject(id: UUID) throws {
        guard projects.contains(where: { $0.id == id }) else { throw LedgerError.missingProject }
        let ids = projectIDs(includingChildrenOf: id)
        if let active, ids.contains(active.projectID) { throw LedgerError.projectHasActiveTimer }
        projects.removeAll { ids.contains($0.id) }
        sessions.removeAll { ids.contains($0.projectID) }
    }

    /// Intervals are half-open: touching endpoints are allowed. The active timer is open ended.
    public mutating func saveSession(_ session: Session) throws {
        guard projects.contains(where: { $0.id == session.projectID }) else { throw LedgerError.missingProject }
        guard session.start.timeIntervalSinceReferenceDate.isFinite,
              session.end.timeIntervalSinceReferenceDate.isFinite,
              session.end > session.start else { throw LedgerError.invalidTimeRange }
        guard !sessions.contains(where: {
            $0.id != session.id && $0.start < session.end && session.start < $0.end
        }), active.map({ session.end <= $0.start }) ?? true else { throw LedgerError.overlappingSession }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.append(session)
        }
    }

    public mutating func deleteSession(id: UUID) {
        sessions.removeAll { $0.id == id }
    }

    public func duration(
        projectID: UUID, in interval: DateInterval, now: Date, billableOnly: Bool = false,
        includeChildren: Bool = true
    ) -> TimeInterval {
        func seconds(_ start: Date, _ end: Date) -> TimeInterval {
            max(0, min(interval.end, end).timeIntervalSince(max(interval.start, start)))
        }
        let ids = includeChildren ? projectIDs(includingChildrenOf: projectID) : [projectID]
        var result: TimeInterval = 0
        for session in sessions where ids.contains(session.projectID) && (!billableOnly || session.billable) {
            result += seconds(session.start, session.end)
        }
        if let active, ids.contains(active.projectID) {
            result += seconds(active.start, now)
        }
        return result
    }
}

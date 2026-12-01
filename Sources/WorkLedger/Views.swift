import AppKit
import Foundation
import SwiftUI
import WorkLedgerCore

struct MenuPanel: View {
    @Environment(\.workLedgerLanguage) private var language
    @ObservedObject var model: AppModel
    var openDashboard: () -> Void
    var openCalendar: () -> Void
    var openSettings: () -> Void
    @State private var query = ""
    @FocusState private var searching: Bool

    private var filteredProjects: [Project] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let ordered = LedgerPresentation.orderedProjects(in: model.ledger)
        guard !term.isEmpty else { return ordered }
        return ordered.filter { project in
            LedgerPresentation.projectPath(project, in: model.ledger).localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 12) {
                Text("WorkLedger")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let active = model.ledger.active,
                   let project = model.ledger.projects.first(where: { $0.id == active.projectID }) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(LedgerPresentation.projectPath(project, in: model.ledger))
                                .fontWeight(.semibold).lineLimit(1)
                            Text(LedgerPresentation.clock(context.date.timeIntervalSince(active.start)))
                                .font(.system(.title2, design: .monospaced).weight(.medium))
                                .monospacedDigit()
                                .accessibilityLabel(language.text(.timerElapsed))
                        }
                        Spacer()
                        Button(action: model.stop) {
                            Label(language.text(.stop), systemImage: "stop.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if let parent = LedgerPresentation.parent(of: project, in: model.ledger) {
                        Text(language.text(.contractLimits(parent.name))).font(.caption).foregroundStyle(.secondary)
                    }
                    UsageBars(project: LedgerPresentation.parent(of: project, in: model.ledger) ?? project,
                              ledger: model.ledger, now: context.date, compact: true)
                } else {
                    Text(language.text(.timerStopped)).foregroundStyle(.secondary)
                }
                Divider()
                if model.ledger.projects.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(language.text(.firstProject)).fontWeight(.semibold)
                        Text(language.text(.firstProjectHelp))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    TextField(language.text(.findProject), text: $query)
                        .textFieldStyle(.roundedBorder)
                        .focused($searching)
                        .onSubmit {
                            if let first = filteredProjects.first { select(first.id) }
                        }
                    if filteredProjects.isEmpty {
                        Text(language.text(.noProjects)).foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 3) {
                                ForEach(filteredProjects) { project in
                                    let isActive = model.ledger.active?.projectID == project.id
                                    Button {
                                        select(project.id)
                                    } label: {
                                        HStack(spacing: 8) {
                                            if project.parentID != nil {
                                                Image(systemName: "arrow.turn.down.right")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .accessibilityHidden(true)
                                            }
                                            Image(systemName: isActive ? "stop.circle.fill" : "play.circle")
                                                .foregroundStyle(isActive ? Color.accentColor : .secondary)
                                            Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                                 ? project.name : LedgerPresentation.projectPath(project, in: model.ledger))
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(LedgerPresentation.hours(LedgerPresentation.logged(project, ledger: model.ledger, component: .day, now: context.date)))
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, 4)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(LedgerPresentation.projectPath(project, in: model.ledger))
                                    .help(isActive ? language.text(.stopTimer) : language.text(.startProject))
                                }
                            }
                        }
                        .frame(height: min(CGFloat(filteredProjects.count) * 28, 166))
                    }
                }
                if let error = model.errorMessage {
                    MessageStrip(message: error, dismiss: { model.errorMessage = nil })
                }
                VStack(alignment: .leading, spacing: 5) {
                    Divider()
                    StatusCommand(language.text(.dashboard), action: openDashboard)
                    Divider()
                    StatusCommand(language.text(.calendar), action: openCalendar)
                    StatusCommand(language.text(.settings), action: openSettings)
                    Divider()
                    StatusCommand(language.text(.quit)) { NSApplication.shared.terminate(nil) }
                        .help(model.ledger.active == nil ? language.text(.quitWorkLedger) : language.text(.timerKeepsRunning))
                }
            }
            .padding(16)
        }
        .frame(width: 336)
        .onAppear {
            if !model.ledger.projects.isEmpty { searching = true }
        }
    }

    private func select(_ id: UUID) {
        model.toggle(id)
        query = ""
    }
}

private struct StatusCommand: View {
    private var title: String
    private var action: () -> Void
    @State private var hovered = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .background(hovered ? Color.accentColor.opacity(0.13) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct DashboardView: View {
    @Environment(\.workLedgerLanguage) private var language
    @ObservedObject var model: AppModel
    @State private var selection: UUID?
    @State private var range: JournalRange = .week
    @State private var modal: DashboardModal?
    @State private var deleting: PendingDeletion?

    private var roots: [Project] { model.ledger.projects.filter { $0.parentID == nil } }

    private var project: Project? {
        model.ledger.projects.first(where: { $0.id == selection }) ?? roots.first
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section(language.text(.projects)) {
                    ForEach(roots) { project in
                        sidebarRow(project)
                        ForEach(model.ledger.children(of: project.id)) { child in
                            sidebarRow(child)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("WorkLedger")
            .safeAreaInset(edge: .bottom) {
                Button {
                    model.errorMessage = nil
                    modal = .project(nil, parentID: nil)
                } label: {
                    Label(language.text(.newProject), systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 155, ideal: 190)
        } detail: {
            if let project {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    detail(project, at: context.date)
                }
                .navigationTitle(project.name)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "clock.badge.plus")
                        .font(.system(size: 38)).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(language.text(.getStarted)).font(.title2.weight(.semibold))
                    Text(language.text(.setupHelp))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(language.text(.addProject)) { modal = .project(nil, parentID: nil) }
                        .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if selection == nil { selection = roots.first?.id } }
        .overlay(alignment: .bottom) {
            if let error = model.errorMessage, modal == nil {
                MessageStrip(message: error, dismiss: { model.errorMessage = nil })
                    .padding(12)
            }
        }
        .sheet(item: $modal, onDismiss: { model.errorMessage = nil }) { item in
            switch item {
            case let .project(existing, parentID):
                ProjectForm(existing: existing, parentID: parentID, model: model) { id in
                    selection = id
                    modal = nil
                } cancel: { modal = nil }
            case let .session(existing, projectID):
                SessionForm(existing: existing, projectID: projectID, model: model) {
                    range = .all
                    modal = nil
                } cancel: { modal = nil }
            }
        }
        .alert(language.text(deleting?.title ?? .deletion), isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { pending in
            switch pending {
            case let .session(session):
                Button(language.text(.deleteEntry), role: .destructive) { model.deleteSession(id: session.id) }
                Button(language.text(.cancel), role: .cancel) {}
            case .project(_, _, true):
                Button(language.text(.ok), role: .cancel) {}
            case let .project(project, _, false):
                Button(project.parentID == nil ? language.text(.deleteProject) : language.text(.deleteSubproject), role: .destructive) {
                    deleteProject(project)
                }
                Button(language.text(.cancel), role: .cancel) {}
            }
        } message: { pending in
            Text(deletionMessage(pending))
        }
    }

    private func sidebarRow(_ project: Project) -> some View {
        let isActive = model.ledger.active?.projectID == project.id
        return Label(project.name, systemImage: isActive ? "play.circle.fill" : (project.parentID == nil ? "folder" : "arrow.turn.down.right"))
            .padding(.leading, project.parentID == nil ? 0 : 14)
            .contextMenu { projectActions(project) }
            .tag(project.id)
    }

    @ViewBuilder private func projectActions(_ project: Project) -> some View {
        if project.parentID == nil {
            Button(language.text(.addSubproject), systemImage: "plus") { createChild(of: project) }
        }
        Button(project.parentID == nil ? language.text(.projectTerms) : language.text(.rename), systemImage: "pencil") {
            editProject(project)
        }
        Divider()
        Button(project.parentID == nil ? language.text(.deleteProjectAction) : language.text(.deleteSubprojectAction), systemImage: "trash", role: .destructive) {
            confirmProjectRemoval(project)
        }
    }

    private func editProject(_ project: Project) {
        model.errorMessage = nil
        modal = .project(project, parentID: project.parentID)
    }

    private func createChild(of project: Project) {
        model.errorMessage = nil
        modal = .project(nil, parentID: project.id)
    }

    private func confirmProjectRemoval(_ project: Project) {
        let ids = model.ledger.projectIDs(includingChildrenOf: project.id)
        let timerInTree = model.ledger.active.map { ids.contains($0.projectID) } ?? false
        deleting = .project(project, model.ledger.sessions.filter { ids.contains($0.projectID) }.count, timerInTree)
    }

    private func deleteProject(_ project: Project) {
        let ids = model.ledger.projectIDs(includingChildrenOf: project.id)
        let fallback = project.parentID ?? roots.first(where: { !ids.contains($0.id) })?.id
        if model.deleteProject(id: project.id), selection.map({ ids.contains($0) }) ?? true {
            selection = fallback
        }
    }

    private func deletionMessage(_ pending: PendingDeletion) -> String {
        switch pending {
        case .session:
            return language.text(.deleteEntryHelp)
        case let .project(project, count, timerInTree):
            if timerInTree {
                return language.text(.runningDeletionHint(project.name))
            }
            let children = model.ledger.children(of: project.id).count
            return language.text(.deletionDetails(project.name, count, children))
        }
    }

    private func detail(_ project: Project, at now: Date) -> some View {
        let running = model.ledger.active?.projectID == project.id
        let sessions = journal(for: project.id, now: now)
        let parent = LedgerPresentation.parent(of: project, in: model.ledger)
        let children = model.ledger.children(of: project.id)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.name).font(.title2.weight(.semibold)).lineLimit(2)
                        if let parent {
                            Button {
                                selection = parent.id
                            } label: {
                                Label(parent.name, systemImage: "arrow.turn.up.left").font(.caption)
                            }
                            .buttonStyle(.link)
                            .help(language.text(.openParent))
                        }
                    }
                    Spacer()
                    if parent == nil {
                        Button { createChild(of: project) } label: {
                            Label(language.text(.subproject), systemImage: "plus")
                        }
                        .help(language.text(.addSubproject))
                    }
                    Menu {
                        projectActions(project)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(language.text(.projectActions))
                    .accessibilityLabel(language.text(.projectActions))
                    Button {
                        model.toggle(project.id)
                    } label: {
                        Label(running ? language.text(.stopAction) : language.text(.startAction), systemImage: running ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                UsageBars(project: project, ledger: model.ledger, now: now)
                if parent == nil {
                    if !children.isEmpty {
                        Text(language.text(.includesChildren))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ContractSummary(project: project, ledger: model.ledger, now: now)
                } else if let parent {
                    Text(language.text(.childTimeHint(parent.name)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(18)
            Divider()
            HStack {
                Text(language.text(.journal)).font(.headline)
                Spacer()
                Picker(language.text(.journalPeriod), selection: $range) {
                    ForEach(JournalRange.allCases) { range in
                        Text(language.text(range.title)).tag(range)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Button {
                    model.errorMessage = nil
                    modal = .session(nil, project.id)
                } label: { Label(language.text(.addTime), systemImage: "plus") }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            Divider()
            if sessions.isEmpty {
                VStack(spacing: 6) {
                    Text(language.text(.noEntriesInPeriod)).fontWeight(.medium)
                    Text(language.text(.manualEntryHint)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else {
                List(sessions) { session in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.note.isEmpty ? language.text(.workSession) : session.note).lineLimit(2)
                            Text(LedgerPresentation.sessionRange(session, locale: language.locale))
                                .font(.caption).foregroundStyle(.secondary)
                            if !children.isEmpty,
                               let owner = model.ledger.projects.first(where: { $0.id == session.projectID }) {
                                Label(owner.name, systemImage: owner.id == project.id ? "folder" : "arrow.turn.down.right")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !session.billable {
                            Text(language.text(.notBillable)).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(LedgerPresentation.hours(session.end.timeIntervalSince(session.start)))
                            .monospacedDigit()
                        Button {
                            model.errorMessage = nil
                            modal = .session(session, session.projectID)
                        } label: { Image(systemName: "pencil") }
                        .buttonStyle(.borderless)
                        .help(language.text(.editEntry))
                        .accessibilityLabel(language.text(.editEntry))
                    }
                    .padding(.vertical, 4)
                    .contextMenu {
                        Button(language.text(.edit)) { modal = .session(session, session.projectID) }
                        Button(language.text(.delete), role: .destructive) { deleting = .session(session) }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func journal(for projectID: UUID, now: Date) -> [Session] {
        let interval = range.component.flatMap { Calendar.autoupdatingCurrent.dateInterval(of: $0, for: now) }
        let ids = model.ledger.projectIDs(includingChildrenOf: projectID)
        return model.ledger.sessions.filter { session in
            guard ids.contains(session.projectID) else { return false }
            guard let interval else { return true }
            return session.start < interval.end && session.end > interval.start
        }.sorted { $0.start > $1.start }
    }
}

private enum JournalRange: CaseIterable, Identifiable {
    case week, month, all
    var title: LocalizedText {
        switch self {
        case .week: .week
        case .month: .month
        case .all: .allTime
        }
    }
    var id: Self { self }
    var component: Calendar.Component? {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .all: nil
        }
    }
}

private enum PendingDeletion {
    case session(Session)
    case project(Project, Int, Bool)

    var title: LocalizedText {
        switch self {
        case .session: .confirmEntryDeletion
        case .project(_, _, true): .stopFirst
        case let .project(project, _, false): project.parentID == nil ? .confirmProjectDeletion : .confirmSubprojectDeletion
        }
    }
}

private enum DashboardModal: Identifiable {
    case project(Project?, parentID: UUID?)
    case session(Session?, UUID)

    var id: String {
        switch self {
        case let .project(project, parentID): "project-" + (project?.id.uuidString ?? parentID?.uuidString ?? "new")
        case let .session(session, projectID): "session-" + (session?.id.uuidString ?? projectID.uuidString)
        }
    }
}

private struct UsageBars: View {
    @Environment(\.workLedgerLanguage) private var language
    var project: Project
    var ledger: Ledger
    var now: Date
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 7 : 9) {
            usage(language.text(.today), component: .day, limit: project.parentID == nil ? project.dailyMinutes : nil)
            usage(language.text(.thisMonth), component: .month, limit: project.parentID == nil ? project.monthlyMinutes : nil)
        }
    }

    private func usage(_ title: String, component: Calendar.Component, limit: Int?) -> some View {
        let elapsed = LedgerPresentation.logged(project, ledger: ledger, component: component, now: now)
        let cap = limit.map { Double($0) * 60 }
        let over = cap.map { elapsed > $0 } ?? false
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(cap.map { "\(LedgerPresentation.hours(elapsed)) / \(LedgerPresentation.hours($0))" } ?? LedgerPresentation.hours(elapsed))
                    .monospacedDigit().fontWeight(.medium)
            }
            if let cap, cap > 0 {
                ProgressView(value: min(elapsed / cap, 1))
                    .tint(over ? .orange : .accentColor)
                    .accessibilityLabel(title)
                Text(language.text(over
                    ? .overLimit(LedgerPresentation.shortDuration(elapsed - cap, language: language))
                    : .timeRemaining(LedgerPresentation.shortDuration(cap - elapsed, language: language))))
                    .font(.caption)
                    .foregroundStyle(over ? Color.orange : .secondary)
            }
        }
        .font(compact ? .caption : .subheadline)
    }
}

private struct ContractSummary: View {
    @Environment(\.workLedgerLanguage) private var language
    var project: Project
    var ledger: Ledger
    var now: Date

    var body: some View {
        let billable = LedgerPresentation.logged(project, ledger: ledger, component: .month, now: now, billableOnly: true)
        let estimate = project.monthlyEstimate(billableSeconds: billable)
        let baseAmount = LedgerPresentation.money(estimate.baseAmount, currency: project.currency, locale: language.locale)
        VStack(alignment: .leading, spacing: 5) {
            if project.kind == .hourly {
                Label {
                    Text(language.text(.monthlyEstimate(baseAmount)))
                        .fontWeight(.medium)
                } icon: { Image(systemName: "creditcard") }
                Text(language.text(.hourlySummary(LedgerPresentation.hours(billable),
                                                  LedgerPresentation.money(project.rate, currency: project.currency, locale: language.locale))))
                    .foregroundStyle(.secondary)
            } else {
                Label {
                    Text(language.text(.fixedSummary(baseAmount)))
                        .fontWeight(.medium)
                } icon: { Image(systemName: "creditcard") }
                Text(language.text(.agreedNotPaid))
                    .foregroundStyle(.secondary)
                if estimate.unapprovedExtraSeconds > 0 {
                    let quote = estimate.potentialExtraAmount.map {
                        language.text(.extraQuote(LedgerPresentation.money($0, currency: project.currency, locale: language.locale)))
                    } ?? language.text(.extraRateUnknown)
                    let duration = LedgerPresentation.shortDuration(estimate.unapprovedExtraSeconds, language: language)
                    Text(language.text(.pendingExtra(duration, quote)))
                        .foregroundStyle(.orange)
                }
            }
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct MessageStrip: View {
    @Environment(\.workLedgerLanguage) private var language
    var message: LocalizedText
    var dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(language.text(message)).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel(language.text(.dismissMessage))
        }
        .font(.callout)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
    }
}

private enum LedgerPresentation {
    static func orderedProjects(in ledger: Ledger) -> [Project] {
        ledger.projects.filter { $0.parentID == nil }.flatMap { [$0] + ledger.children(of: $0.id) }
    }

    static func parent(of project: Project, in ledger: Ledger) -> Project? {
        guard let id = project.parentID else { return nil }
        return ledger.projects.first(where: { $0.id == id })
    }

    static func projectPath(_ project: Project, in ledger: Ledger) -> String {
        return parent(of: project, in: ledger).map { "\($0.name) / \(project.name)" } ?? project.name
    }

    static func logged(_ project: Project, ledger: Ledger, component: Calendar.Component, now: Date, billableOnly: Bool = false) -> TimeInterval {
        guard let interval = Calendar.autoupdatingCurrent.dateInterval(of: component, for: now) else { return 0 }
        return ledger.duration(projectID: project.id, in: interval, now: now, billableOnly: billableOnly)
    }

    static func hours(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func shortDuration(_ seconds: TimeInterval, language: AppLanguage) -> String {
        seconds > 0 && seconds < 60 ? language.text(.lessThanMinute) : hours(seconds)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let seconds = Int(max(0, seconds))
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }

    static func money(_ amount: Decimal, currency: String, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "\(amount) \(currency)"
    }

    static func sessionRange(_ session: Session, locale: Locale) -> String {
        let dateAndTime = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
        let start = session.start.formatted(dateAndTime)
        let end = Calendar.autoupdatingCurrent.isDate(session.start, inSameDayAs: session.end)
            ? session.end.formatted(Date.FormatStyle(time: .shortened, locale: locale))
            : session.end.formatted(dateAndTime)
        return "\(start) – \(end)"
    }
}

private struct ProjectForm: View {
    @Environment(\.workLedgerLanguage) private var language
    private var existing: Project?
    private var parentID: UUID?
    @ObservedObject var model: AppModel
    var onSave: (UUID) -> Void
    var cancel: () -> Void
    @State private var name: String
    @State private var kind: ContractKind
    @State private var currency: String
    @State private var rate: String
    @State private var daily: String
    @State private var monthly: String
    @State private var extra: String
    @State private var inputError: LocalizedText?
    @FocusState private var titleFocused: Bool

    init(existing: Project?, parentID: UUID?, model: AppModel, onSave: @escaping (UUID) -> Void, cancel: @escaping () -> Void) {
        self.existing = existing
        self.parentID = parentID
        self.model = model
        self.onSave = onSave
        self.cancel = cancel
        _name = State(initialValue: existing?.name ?? "")
        _kind = State(initialValue: existing?.kind ?? .hourly)
        _currency = State(initialValue: existing?.currency ?? "EUR")
        _rate = State(initialValue: Self.decimalString(existing?.rate))
        _daily = State(initialValue: Self.limitString(existing?.dailyMinutes))
        _monthly = State(initialValue: Self.limitString(existing?.monthlyMinutes))
        _extra = State(initialValue: Self.decimalString(existing?.extraHourlyRate))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(parentID == nil
                 ? (existing == nil ? language.text(.newProject) : language.text(.projectTerms))
                 : (existing == nil ? language.text(.newSubproject) : language.text(.renameSubproject)))
                .font(.title2.weight(.semibold))
            Form {
                Section(language.text(.project)) {
                    TextField(language.text(.name), text: $name, prompt: Text(parentID == nil ? language.text(.exampleProject) : language.text(.exampleSubproject)))
                        .focused($titleFocused)
                    if parentID == nil {
                        Picker(language.text(.billing), selection: $kind) {
                            Text(language.text(.hourly)).tag(ContractKind.hourly)
                            Text(language.text(.fixedMonthly)).tag(ContractKind.fixed)
                        }
                        TextField(language.text(.currency), text: $currency, prompt: Text("EUR"))
                        TextField(kind == .hourly ? language.text(.hourlyRate) : language.text(.monthlyFee), text: $rate, prompt: Text("0"))
                    }
                }
                if parentID == nil {
                    Section(language.text(.limits)) {
                        TextField(language.text(.hoursPerDay), text: $daily, prompt: Text(language.text(.exampleFour)))
                        TextField(language.text(.hoursPerMonth), text: $monthly, prompt: Text(language.text(.exampleEighty)))
                        if kind == .fixed {
                            TextField(language.text(.extraRate), text: $extra, prompt: Text(language.text(.optional)))
                        }
                        Text(language.text(.limitsHint))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if let parent = model.ledger.projects.first(where: { $0.id == parentID }) {
                    Section {
                        Text(language.text(.inheritedTerms(parent.name)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            if let error = inputError ?? model.errorMessage {
                MessageStrip(message: error, dismiss: resetError)
            }
            HStack {
                Spacer()
                Button(language.text(.cancel), action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(language.text(.save), action: submit)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 440)
        .onAppear { titleFocused = true }
    }

    private func resetError() {
        inputError = nil
        model.errorMessage = nil
    }

    private func submit() {
        resetError()
        let title = trim(name)
        let code = trim(currency).uppercased()
        guard !title.isEmpty else { inputError = .invalidName; return }
        if let parentID {
            var child = existing ?? Project(name: title, parentID: parentID)
            child.name = title
            if model.saveProject(child) { onSave(child.id) }
            return
        }
        guard code.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil else {
            inputError = .invalidFormCurrency; return
        }
        let price = trim(rate).isEmpty ? Decimal.zero : parseDecimal(rate)
        guard let price, price >= .zero else { inputError = .invalidFormRate; return }
        let dailyLimit = parseLimit(daily)
        let monthlyLimit = parseLimit(monthly)
        guard trim(daily).isEmpty || (dailyLimit.map { $0 <= 24 * 60 } ?? false) else {
            inputError = .invalidDailyLimit; return
        }
        guard trim(monthly).isEmpty || (monthlyLimit.map { $0 <= 31 * 24 * 60 } ?? false) else {
            inputError = .invalidMonthlyLimit; return
        }
        let extraRate = kind == .fixed && !trim(extra).isEmpty ? parseDecimal(extra) : nil
        guard kind != .fixed || trim(extra).isEmpty || (extraRate.map { $0 >= .zero } ?? false) else {
            inputError = .invalidExtraRate; return
        }
        let project = Project(id: existing?.id ?? UUID(), name: title, kind: kind, currency: code,
                              rate: price, dailyMinutes: dailyLimit, monthlyMinutes: monthlyLimit,
                              extraHourlyRate: extraRate)
        if model.saveProject(project) { onSave(project.id) }
    }

    private func trim(_ string: String) -> String { string.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func parseDecimal(_ string: String) -> Decimal? {
        let normalized = trim(string).replacingOccurrences(of: ",", with: ".")
        guard normalized.range(of: "^[0-9]{1,14}(\\.[0-9]{1,4})?$", options: .regularExpression) != nil else { return nil }
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    private func parseLimit(_ string: String) -> Int? {
        let trimmed = trim(string)
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
           (0...744).contains(h), (0..<60).contains(m), h + m > 0 {
            return h * 60 + m
        }
        guard let duration = parseDecimal(trimmed), duration > .zero, duration <= 744 else { return nil }
        let minutes = NSDecimalNumber(decimal: duration * 60).doubleValue.rounded()
        return minutes >= 1 ? Int(minutes) : nil
    }

    private static func limitString(_ limit: Int?) -> String {
        guard let limit else { return "" }
        return limit % 60 == 0 ? "\(limit / 60)" : LedgerPresentation.hours(TimeInterval(limit) * 60)
    }

    private static func decimalString(_ value: Decimal?) -> String {
        value.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
    }
}

private struct SessionForm: View {
    @Environment(\.workLedgerLanguage) private var language
    private var existing: Session?
    @ObservedObject var model: AppModel
    var onSave: () -> Void
    var cancel: () -> Void
    @State private var projectID: UUID
    @State private var start: Date
    @State private var end: Date
    @State private var note: String
    @State private var billable: Bool
    @State private var inputError: LocalizedText?

    init(existing: Session?, projectID: UUID, model: AppModel, onSave: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.existing = existing
        self.model = model
        self.onSave = onSave
        self.cancel = cancel
        _projectID = State(initialValue: projectID)
        let ceiling = model.ledger.active?.start ?? Date()
        let recent = model.ledger.sessions.filter { $0.start < ceiling && $0.end <= ceiling }.map(\.end).max()
        let defaultStart = max(ceiling.addingTimeInterval(-3600), recent ?? .distantPast)
        _start = State(initialValue: existing?.start ?? (defaultStart < ceiling ? defaultStart : ceiling.addingTimeInterval(-3600)))
        _end = State(initialValue: existing?.end ?? ceiling)
        _note = State(initialValue: existing?.note ?? "")
        _billable = State(initialValue: existing?.billable ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existing == nil ? language.text(.addTime) : language.text(.editEntry))
                .font(.title2.weight(.semibold))
            Form {
                Picker(language.text(.project), selection: $projectID) {
                    ForEach(LedgerPresentation.orderedProjects(in: model.ledger)) { project in
                        Text(LedgerPresentation.projectPath(project, in: model.ledger)).tag(project.id)
                    }
                }
                DatePicker(language.text(.startTime), selection: $start, displayedComponents: [.date, .hourAndMinute])
                DatePicker(language.text(.endTime), selection: $end, displayedComponents: [.date, .hourAndMinute])
                TextField(language.text(.note), text: $note, prompt: Text(language.text(.noteHint)))
                Toggle(language.text(.billableTime), isOn: $billable)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            if let error = inputError ?? model.errorMessage {
                MessageStrip(message: error, dismiss: {
                    inputError = nil
                    model.errorMessage = nil
                })
            }
            HStack {
                Spacer()
                Button(language.text(.cancel), action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(language.text(.save), action: submit)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private func submit() {
        model.errorMessage = nil
        inputError = nil
        guard start < end else { inputError = .invalidRange; return }
        guard end <= Date() else { inputError = .futureEntry; return }
        let session = Session(id: existing?.id ?? UUID(), projectID: projectID, start: start, end: end,
                              note: note.trimmingCharacters(in: .whitespacesAndNewlines), billable: billable)
        if model.saveSession(session) { onSave() }
    }
}

import AppKit
import Foundation
import SwiftUI
import WorkLedgerCore

struct MenuPanel: View {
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
                                .accessibilityLabel("Время текущей записи")
                        }
                        Spacer()
                        Button(action: model.stop) {
                            Label("Стоп", systemImage: "stop.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if let parent = LedgerPresentation.parent(of: project, in: model.ledger) {
                        Text("Лимиты договора: \(parent.name)").font(.caption).foregroundStyle(.secondary)
                    }
                    UsageBars(project: LedgerPresentation.parent(of: project, in: model.ledger) ?? project,
                              ledger: model.ledger, now: context.date, compact: true)
                } else {
                    Text("Таймер остановлен").foregroundStyle(.secondary)
                }
                Divider()
                if model.ledger.projects.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Добавь первый проект").fontWeight(.semibold)
                        Text("Укажи ставку и лимиты, затем запусти таймер прямо здесь.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    TextField("Найти проект", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .focused($searching)
                        .onSubmit {
                            if let first = filteredProjects.first { select(first.id) }
                        }
                    if filteredProjects.isEmpty {
                        Text("Проекты не найдены").foregroundStyle(.secondary)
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
                                    .help(isActive ? "Остановить таймер" : "Начать работу над проектом")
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
                    StatusCommand("Журнал и проекты", action: openDashboard)
                    Divider()
                    StatusCommand("Календарь", action: openCalendar)
                    StatusCommand("Настройки", action: openSettings)
                    Divider()
                    StatusCommand("Закрыть приложение") { NSApplication.shared.terminate(nil) }
                        .help(model.ledger.active == nil ? "Закрыть WorkLedger" : "Активный таймер продолжит отсчёт после выхода")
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
                Section("Проекты") {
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
                    Label("Новый проект", systemImage: "plus")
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
                    Text("Начни с первого проекта").font(.title2.weight(.semibold))
                    Text("Можно задать почасовую ставку или фиксированную сумму за месяц.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Добавить проект") { modal = .project(nil, parentID: nil) }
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
        .alert(deleting?.title ?? "Удаление", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { pending in
            switch pending {
            case let .session(session):
                Button("Удалить запись", role: .destructive) { model.deleteSession(id: session.id) }
                Button("Отмена", role: .cancel) {}
            case .project(_, _, true):
                Button("Понятно", role: .cancel) {}
            case let .project(project, _, false):
                Button(project.parentID == nil ? "Удалить проект" : "Удалить подпроект", role: .destructive) {
                    deleteProject(project)
                }
                Button("Отмена", role: .cancel) {}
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
            Button("Добавить подпроект", systemImage: "plus") { createChild(of: project) }
        }
        Button(project.parentID == nil ? "Условия проекта" : "Переименовать", systemImage: "pencil") {
            editProject(project)
        }
        Divider()
        Button(project.parentID == nil ? "Удалить проект…" : "Удалить подпроект…", systemImage: "trash", role: .destructive) {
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
            return "Эти часы исчезнут из журнала и расчётов по проекту."
        case let .project(project, count, timerInTree):
            if timerInTree {
                return "В проекте «\(project.name)» или его подпроекте работает таймер. Сначала останови его, затем снова выбери удаление."
            }
            let children = model.ledger.children(of: project.id).count
            return "«\(project.name)» исчезнет из списка. Это удалит все связанные записи времени (\(count)) и подпроекты (\(children)). Отменить удаление нельзя."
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
                            .help("Открыть родительский проект")
                        }
                    }
                    Spacer()
                    if parent == nil {
                        Button { createChild(of: project) } label: {
                            Label("Подпроект", systemImage: "plus")
                        }
                        .help("Добавить подпроект")
                    }
                    Menu {
                        projectActions(project)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Действия с проектом")
                    .accessibilityLabel("Действия с проектом")
                    Button {
                        model.toggle(project.id)
                    } label: {
                        Label(running ? "Остановить" : "Старт", systemImage: running ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                UsageBars(project: project, ledger: model.ledger, now: now)
                if parent == nil {
                    if !children.isEmpty {
                        Text("Время включает проект и его подпроекты.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ContractSummary(project: project, ledger: model.ledger, now: now)
                } else if let parent {
                    Text("Время подпроекта учитывается в общих лимитах и оплате проекта «\(parent.name)».")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(18)
            Divider()
            HStack {
                Text("Журнал").font(.headline)
                Spacer()
                Picker("Период журнала", selection: $range) {
                    ForEach(JournalRange.allCases) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Button {
                    model.errorMessage = nil
                    modal = .session(nil, project.id)
                } label: { Label("Добавить время", systemImage: "plus") }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            Divider()
            if sessions.isEmpty {
                VStack(spacing: 6) {
                    Text("За этот период записей нет").fontWeight(.medium)
                    Text("Запусти таймер или добавь время вручную.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else {
                List(sessions) { session in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.note.isEmpty ? "Рабочая сессия" : session.note).lineLimit(2)
                            Text(LedgerPresentation.sessionRange(session))
                                .font(.caption).foregroundStyle(.secondary)
                            if !children.isEmpty,
                               let owner = model.ledger.projects.first(where: { $0.id == session.projectID }) {
                                Label(owner.name, systemImage: owner.id == project.id ? "folder" : "arrow.turn.down.right")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !session.billable {
                            Text("Не оплачивается").font(.caption).foregroundStyle(.secondary)
                        }
                        Text(LedgerPresentation.hours(session.end.timeIntervalSince(session.start)))
                            .monospacedDigit()
                        Button {
                            model.errorMessage = nil
                            modal = .session(session, session.projectID)
                        } label: { Image(systemName: "pencil") }
                        .buttonStyle(.borderless)
                        .help("Редактировать запись")
                        .accessibilityLabel("Редактировать запись")
                    }
                    .padding(.vertical, 4)
                    .contextMenu {
                        Button("Редактировать") { modal = .session(session, session.projectID) }
                        Button("Удалить", role: .destructive) { deleting = .session(session) }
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

private enum JournalRange: String, CaseIterable, Identifiable {
    case week = "Неделя", month = "Месяц", all = "Весь журнал"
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

    var title: String {
        switch self {
        case .session: "Удалить запись?"
        case .project(_, _, true): "Сначала останови таймер"
        case let .project(project, _, false): project.parentID == nil ? "Удалить проект?" : "Удалить подпроект?"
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
    var project: Project
    var ledger: Ledger
    var now: Date
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 7 : 9) {
            usage("Сегодня", component: .day, limit: project.parentID == nil ? project.dailyMinutes : nil)
            usage("Этот месяц", component: .month, limit: project.parentID == nil ? project.monthlyMinutes : nil)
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
                Text(over ? "Сверх лимита: \(LedgerPresentation.shortDuration(elapsed - cap))" : "Осталось \(LedgerPresentation.shortDuration(cap - elapsed))")
                    .font(.caption)
                    .foregroundStyle(over ? Color.orange : .secondary)
            }
        }
        .font(compact ? .caption : .subheadline)
    }
}

private struct ContractSummary: View {
    var project: Project
    var ledger: Ledger
    var now: Date

    var body: some View {
        let billable = LedgerPresentation.logged(project, ledger: ledger, component: .month, now: now, billableOnly: true)
        let estimate = project.monthlyEstimate(billableSeconds: billable)
        VStack(alignment: .leading, spacing: 5) {
            if project.kind == .hourly {
                Label {
                    Text("По ставке за месяц: \(LedgerPresentation.money(estimate.baseAmount, currency: project.currency))")
                        .fontWeight(.medium)
                } icon: { Image(systemName: "creditcard") }
                Text("Оплачиваемое время: \(LedgerPresentation.hours(billable)) · \(LedgerPresentation.money(project.rate, currency: project.currency))/ч")
                    .foregroundStyle(.secondary)
            } else {
                Label {
                    Text("Фикс за месяц: \(LedgerPresentation.money(estimate.baseAmount, currency: project.currency))")
                        .fontWeight(.medium)
                } icon: { Image(systemName: "creditcard") }
                Text("Согласованная сумма, не отметка об оплате.")
                    .foregroundStyle(.secondary)
                if estimate.unapprovedExtraSeconds > 0 {
                    let quote = estimate.potentialExtraAmount.map { " · около \(LedgerPresentation.money($0, currency: project.currency))" } ?? " · ставка не указана"
                    Text("Сверх пакета к согласованию: \(LedgerPresentation.shortDuration(estimate.unapprovedExtraSeconds))\(quote)")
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
    var message: String
    var dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(message).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Закрыть сообщение")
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

    static func shortDuration(_ seconds: TimeInterval) -> String {
        seconds > 0 && seconds < 60 ? "< 1 мин" : hours(seconds)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let seconds = Int(max(0, seconds))
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }

    static func money(_ amount: Decimal, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "\(amount) \(currency)"
    }

    static func sessionRange(_ session: Session) -> String {
        let start = session.start.formatted(date: .abbreviated, time: .shortened)
        let end = Calendar.autoupdatingCurrent.isDate(session.start, inSameDayAs: session.end)
            ? session.end.formatted(date: .omitted, time: .shortened)
            : session.end.formatted(date: .abbreviated, time: .shortened)
        return "\(start) – \(end)"
    }
}

private struct ProjectForm: View {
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
    @State private var inputError: String?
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
                 ? (existing == nil ? "Новый проект" : "Условия проекта")
                 : (existing == nil ? "Новый подпроект" : "Переименовать подпроект"))
                .font(.title2.weight(.semibold))
            Form {
                Section("Проект") {
                    TextField("Название", text: $name, prompt: Text(parentID == nil ? "Например, Клиент А" : "Например, Сверка отчётов"))
                        .focused($titleFocused)
                    if parentID == nil {
                        Picker("Оплата", selection: $kind) {
                            Text("Почасовая").tag(ContractKind.hourly)
                            Text("Фикс за месяц").tag(ContractKind.fixed)
                        }
                        TextField("Валюта", text: $currency, prompt: Text("EUR"))
                        TextField(kind == .hourly ? "Ставка за час" : "Сумма за месяц", text: $rate, prompt: Text("0"))
                    }
                }
                if parentID == nil {
                    Section("Лимиты") {
                        TextField("Часов в день", text: $daily, prompt: Text("Например, 4"))
                        TextField("Часов в месяц", text: $monthly, prompt: Text("Например, 80"))
                        if kind == .fixed {
                            TextField("Ставка сверх пакета", text: $extra, prompt: Text("Необязательно"))
                        }
                        Text("Лимиты не останавливают таймер. Формат: 4 или 4:30.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if let parent = model.ledger.projects.first(where: { $0.id == parentID }) {
                    Section {
                        Text("Ставка и лимиты общие с проектом «\(parent.name)».")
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
                Button("Отмена", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Сохранить", action: submit)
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
        guard !title.isEmpty else { inputError = "Укажи название проекта."; return }
        if let parentID {
            var child = existing ?? Project(name: title, parentID: parentID)
            child.name = title
            if model.saveProject(child) { onSave(child.id) }
            return
        }
        guard code.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil else {
            inputError = "Укажи трёхбуквенный код валюты, например EUR, USD или RUB."; return
        }
        let price = trim(rate).isEmpty ? Decimal.zero : parseDecimal(rate)
        guard let price, price >= .zero else { inputError = "Ставка должна быть неотрицательным числом."; return }
        let dailyLimit = parseLimit(daily)
        let monthlyLimit = parseLimit(monthly)
        guard trim(daily).isEmpty || (dailyLimit.map { $0 <= 24 * 60 } ?? false) else {
            inputError = "Дневной лимит: введи от 0:01 до 24:00."; return
        }
        guard trim(monthly).isEmpty || (monthlyLimit.map { $0 <= 31 * 24 * 60 } ?? false) else {
            inputError = "Месячный лимит: введи число часов больше нуля (до 744)."; return
        }
        let extraRate = kind == .fixed && !trim(extra).isEmpty ? parseDecimal(extra) : nil
        guard kind != .fixed || trim(extra).isEmpty || (extraRate.map { $0 >= .zero } ?? false) else {
            inputError = "Ставка сверх пакета должна быть неотрицательным числом."; return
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
    private var existing: Session?
    @ObservedObject var model: AppModel
    var onSave: () -> Void
    var cancel: () -> Void
    @State private var projectID: UUID
    @State private var start: Date
    @State private var end: Date
    @State private var note: String
    @State private var billable: Bool
    @State private var inputError: String?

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
            Text(existing == nil ? "Добавить время" : "Редактировать запись")
                .font(.title2.weight(.semibold))
            Form {
                Picker("Проект", selection: $projectID) {
                    ForEach(LedgerPresentation.orderedProjects(in: model.ledger)) { project in
                        Text(LedgerPresentation.projectPath(project, in: model.ledger)).tag(project.id)
                    }
                }
                DatePicker("Начало", selection: $start, displayedComponents: [.date, .hourAndMinute])
                DatePicker("Окончание", selection: $end, displayedComponents: [.date, .hourAndMinute])
                TextField("Заметка", text: $note, prompt: Text("Что сделал?"))
                Toggle("Оплачиваемое время", isOn: $billable)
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
                Button("Отмена", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Сохранить", action: submit)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private func submit() {
        model.errorMessage = nil
        inputError = nil
        guard start < end else { inputError = "Окончание должно быть позже начала."; return }
        guard end <= Date() else { inputError = "Нельзя записать время из будущего."; return }
        let session = Session(id: existing?.id ?? UUID(), projectID: projectID, start: start, end: end,
                              note: note.trimmingCharacters(in: .whitespacesAndNewlines), billable: billable)
        if model.saveSession(session) { onSave() }
    }
}

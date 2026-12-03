import AppKit
import Carbon
import CoreGraphics
import SwiftUI
import WorkLedgerCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var ledger = Ledger()
    @Published var errorMessage: LocalizedText?
    private let store: LedgerStore
    private var isReadable = true
    var timerDidChange: ((Date) -> Void)?

    init(store: LedgerStore) {
        self.store = store
        do {
            ledger = try store.load()
        } catch {
            isReadable = false
            errorMessage = .loadFailure
        }
    }

    private func change(_ update: (inout Ledger) throws -> Void) -> Bool {
        guard isReadable else {
            errorMessage = .journalUnavailable
            return false
        }
        var copy = ledger
        do {
            try update(&copy)
        } catch {
            errorMessage = Self.explain(error)
            return false
        }
        do {
            try store.save(copy)
            ledger = copy
            errorMessage = nil
            return true
        } catch {
            errorMessage = .saveFailure
            return false
        }
    }

    func toggle(_ projectID: UUID, at date: Date = Date()) {
        if change({ ledger in
            if ledger.active?.projectID == projectID {
                try ledger.stop(at: date)
            } else {
                try ledger.start(projectID: projectID, at: date)
            }
        }) { timerDidChange?(date) }
    }

    func stop() {
        let now = Date()
        if change({ try $0.stop(at: now) }) { timerDidChange?(now) }
    }

    func pauseForIdle(at date: Date) -> Bool {
        guard ledger.active != nil else { return false }
        return change { try $0.stop(at: date) }
    }
    @discardableResult func saveProject(_ project: Project) -> Bool {
        change { try $0.saveProject(project) }
    }
    @discardableResult func saveSession(_ session: Session) -> Bool {
        change { try $0.saveSession(session) }
    }
    func deleteSession(id: UUID) { _ = change { $0.deleteSession(id: id) } }

    @discardableResult func deleteProject(id: UUID) -> Bool {
        change { try $0.deleteProject(id: id) }
    }

    private static func explain(_ error: Error) -> LocalizedText {
        guard let error = error as? LedgerError else { return .editFailure }
        switch error {
        case .invalidProjectName: return .invalidCoreName
        case .invalidCurrency: return .invalidCoreCurrency
        case .invalidRate: return .invalidCoreRate
        case .invalidLimit: return .invalidLimit
        case .missingProject: return .projectMissing
        case .invalidParent: return .invalidParent
        case .projectHasActiveTimer: return .activeTimerPreventsDeletion
        case .invalidTimeRange: return .invalidCoreRange
        case .overlappingSession: return .overlap
        }
    }
}

@main
struct WorkLedgerMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model: AppModel
    private let smokeTest: Bool
    private let notificationSmokeTest: Bool
    private var notifications: TimerNotifications?
    private var overtime = OvertimeMonitor()
    private var noticeSink: ((String, String) -> Void)?
    private let preferences: AppPreferences
    private var menuItem: NSStatusItem?
    private let popover = NSPopover()
    private var dashboard: NSWindow?
    private var workCalendar: NSWindow?
    private var settings: NSWindow?
    private var ticker: Timer?
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?

    override init() {
        let overridePath = ProcessInfo.processInfo.environment["WORKLEDGER_DATA_FILE"]
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = overridePath.map { URL(fileURLWithPath: $0) } ??
            base.appendingPathComponent("WorkLedger", isDirectory: true).appendingPathComponent("ledger.json")
        model = AppModel(store: LedgerStore(url: url))
        notificationSmokeTest = overridePath != nil &&
            ProcessInfo.processInfo.environment["WORKLEDGER_NOTIFICATION_SMOKE_TEST"] == "1"
        smokeTest = overridePath != nil &&
            ProcessInfo.processInfo.environment["WORKLEDGER_SMOKE_TEST"] == "1"
        preferences = AppPreferences(defaults: smokeTest || notificationSmokeTest ? nil : .standard)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if notificationSmokeTest {
            runNotificationSmokeTest()
            return
        }
        if !smokeTest, Bundle.main.bundleURL.pathExtension == "app",
           Bundle.main.bundleIdentifier != nil {
            let service = TimerNotifications()
            notifications = service
            if preferences.timerNotificationsEnabled { service.requestPermissionIfNeeded() }
        }
        model.timerDidChange = { [weak self] now in self?.checkTimerEvents(at: now) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menuItem = item
        item.button?.target = self
        item.button?.action = #selector(menuClicked)
        item.button?.imagePosition = .imageLeft
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = !smokeTest
        popover.contentViewController = NSHostingController(rootView:
            LocalizedRoot(preferences: preferences, content: MenuPanel(
                model: model,
                openDashboard: { [weak self] in self?.showDashboard() },
                openCalendar: { [weak self] in self?.showWorkCalendar() },
                openSettings: { [weak self] in self?.showSettings() }
            ))
        )
        updateStatus()
        ticker = Timer(timeInterval: 0.5, target: self, selector: #selector(updateStatus), userInfo: nil, repeats: true)
        if let ticker { RunLoop.main.add(ticker, forMode: .common) }
        preferences.changed = { [weak self] in
            self?.updateStatus()
            self?.applyKeyboardShortcut()
            if self?.preferences.timerNotificationsEnabled == true {
                self?.notifications?.requestPermissionIfNeeded()
            }
        }
        preferences.languageChanged = { [weak self] in self?.updateWindowTitles() }
        applyKeyboardShortcut()
        if smokeTest {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                togglePopover()
                try? await Task.sleep(nanoseconds: 350_000_000)
                let statusItemOK = item.button?.window != nil
                let menuOK = popover.isShown
                let shortcutOK = hotKey != nil
                showDashboard()
                try? await Task.sleep(nanoseconds: 250_000_000)
                let dashboardOK = dashboard?.isVisible == true
                showWorkCalendar()
                try? await Task.sleep(nanoseconds: 250_000_000)
                let calendarOK = workCalendar?.isVisible == true
                showSettings()
                try? await Task.sleep(nanoseconds: 250_000_000)
                let settingsOK = settings?.isVisible == true
                let defaultEnglishOK = preferences.language == .english &&
                    settings?.title == "WorkLedger Settings" && workCalendar?.title == "WorkLedger Calendar"
                preferences.language = .russian
                let liveRussianOK = settings?.title == "Настройки WorkLedger" &&
                    workCalendar?.title == "Календарь WorkLedger" &&
                    AppLanguage.russian.text(.durationHoursMinutes(2, 15)) == "2 ч 15 мин"
                preferences.language = .english
                let liveEnglishOK = settings?.title == "WorkLedger Settings" &&
                    workCalendar?.title == "WorkLedger Calendar"
                let languageOK = defaultEnglishOK && liveRussianOK && liveEnglishOK
                preferences.shortcutEnabled = false
                let disabledOK = hotKey == nil
                preferences.shortcutEnabled = true
                let enabledOK = hotKey != nil
                print("WorkLedger smoke: status=\(statusItemOK), menu=\(menuOK), dashboard=\(dashboardOK) , calendar=\(calendarOK), shortcut=\(shortcutOK), settings=\(settingsOK), shortcutToggle=\(disabledOK && enabledOK), language=\(languageOK)")
                fflush(stdout)
                Darwin.exit(statusItemOK && menuOK && dashboardOK && calendarOK && shortcutOK && settingsOK && disabledOK && enabledOK && languageOK ? 0 : 1)
            }
        }
    }

    @objc private func menuClicked() { togglePopover() }

    fileprivate func togglePopover() {
        guard let button = menuItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func updateStatus() {
        if !smokeTest { checkTimerEvents(at: Date()) }
        guard let button = menuItem?.button else { return }
        if let active = model.ledger.active,
           let project = model.ledger.projects.first(where: { $0.id == active.projectID }) {
            let seconds = Int(max(0, Date().timeIntervalSince(active.start)))
            let elapsed = String(format: "%02d:%02d", seconds / 3600, seconds / 60 % 60)
            button.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
            button.title = preferences.showTimerLabel ? " " + String(project.name.prefix(16)) + " · " + elapsed : ""
            let parentName = project.parentID.flatMap { id in
                model.ledger.projects.first(where: { $0.id == id })?.name
            }
            button.toolTip = "WorkLedger: " + [parentName, project.name, elapsed].compactMap { $0 }.joined(separator: " · ")
        } else {
            button.image = NSImage(systemSymbolName: "clock", accessibilityDescription: "WorkLedger")
            button.title = ""
            button.toolTip = "WorkLedger"
        }
    }

    private func checkTimerEvents(at now: Date, systemIdleSeconds: TimeInterval? = nil) {
        let threshold = preferences.idlePauseMinutes
        if let timer = model.ledger.active, threshold > 0 {
            let idle = systemIdleSeconds ?? CGEventSource.secondsSinceLastEventType(
                .combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!
            )
            if let cutoff = IdlePausePolicy.pauseTime(for: timer, detectedAt: now,
                                                     systemIdleSeconds: idle, thresholdSeconds: Double(threshold) * 60) {
                if model.pauseForIdle(at: cutoff) {
                    _ = overtime.update(ledger: model.ledger, at: now)
                    if let project = model.ledger.projects.first(where: { $0.id == timer.projectID }) {
                        postTimerNotice(.idlePauseNoticeTitle, .idlePauseNoticeBody(project.name))
                    }
                }
                // Do not announce overtime using time that is about to be removed as idle.
                return
            }
        }
        if let notice = overtime.update(ledger: model.ledger, at: now) {
            switch notice.limit {
            case .daily: postTimerNotice(.overtimeNoticeTitle, .dailyOvertimeNoticeBody(notice.projectName))
            case .monthly: postTimerNotice(.overtimeNoticeTitle, .monthlyOvertimeNoticeBody(notice.projectName))
            }
        }
    }

    private func postTimerNotice(_ title: LocalizedText, _ body: LocalizedFormat) {
        guard preferences.timerNotificationsEnabled else { return }
        let language = preferences.language
        let text = (language.text(title), language.text(body))
        if let noticeSink { noticeSink(text.0, text.1) }
        else { notifications?.post(title: text.0, body: text.1) }
    }

    private func runNotificationSmokeTest() {
        let project = Project(name: "Smoke Test Project", dailyMinutes: 1)
        let start = Date()
        var delivered: [(String, String)] = []
        noticeSink = { delivered.append(($0, $1)) }
        preferences.idlePauseMinutes = 5
        guard model.ledger.projects.isEmpty, model.ledger.sessions.isEmpty,
              model.ledger.active == nil, model.saveProject(project) else {
            print("WorkLedger notification smoke requires a fresh synthetic journal.")
            Darwin.exit(1)
        }
        model.toggle(project.id, at: start)
        checkTimerEvents(at: start, systemIdleSeconds: 0)
        checkTimerEvents(at: start.addingTimeInterval(60), systemIdleSeconds: 0)
        checkTimerEvents(at: start.addingTimeInterval(61), systemIdleSeconds: 0)
        // The last input was two minutes into the session.
        preferences.language = .russian
        checkTimerEvents(at: start.addingTimeInterval(420), systemIdleSeconds: 300)
        checkTimerEvents(at: start.addingTimeInterval(421), systemIdleSeconds: 301)
        let overtimeOK = delivered.first?.0 == "Overtime started" &&
            delivered.first?.1.contains(project.name) == true
        let pauseOK = delivered.last?.0 == "Таймер на паузе" &&
            delivered.last?.1.contains(project.name) == true &&
            model.ledger.active == nil && model.ledger.sessions.count == 1 &&
            model.ledger.sessions.first?.end == start.addingTimeInterval(120)
        let countOK = delivered.count == 2
        print("WorkLedger notification smoke: overtime=\(overtimeOK), idlePause=\(pauseOK), noDuplicates=\(countOK)")
        fflush(stdout)
        Darwin.exit(overtimeOK && pauseOK && countOK ? 0 : 1)
    }

    private func showDashboard() {
        popover.performClose(nil)
        if dashboard == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 610),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            window.title = "WorkLedger"
            window.minSize = NSSize(width: 720, height: 500)
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: LocalizedRoot(preferences: preferences, content: DashboardView(model: model)))
            window.setContentSize(NSSize(width: 900, height: 610))
            window.center()
            if !smokeTest { window.setFrameAutosaveName("WorkLedgerDashboard") }
            dashboard = window
        }
        NSApp.activate()
        dashboard?.makeKeyAndOrderFront(nil)
    }

    private func showWorkCalendar() {
        popover.performClose(nil)
        if workCalendar == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 750, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            window.title = preferences.language.text(.calendarTitle)
            window.minSize = NSSize(width: 650, height: 575)
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: LocalizedRoot(preferences: preferences, content: WorkCalendarView(model: model)))
            window.setContentSize(NSSize(width: 750, height: 660))
            window.center()
            if !smokeTest { window.setFrameAutosaveName("WorkLedgerCalendar") }
            workCalendar = window
        }
        NSApp.activate()
        workCalendar?.makeKeyAndOrderFront(nil)
    }

    private func showSettings() {
        popover.performClose(nil)
        if settings == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 510, height: 405),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            window.title = preferences.language.text(.settingsTitle)
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: LocalizedRoot(preferences: preferences, content: SettingsPanel(preferences: preferences)))
            window.setContentSize(NSSize(width: 510, height: 405))
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    private func updateWindowTitles() {
        workCalendar?.title = preferences.language.text(.calendarTitle)
        settings?.title = preferences.language.text(.settingsTitle)
    }

    private func applyKeyboardShortcut() {
        if preferences.shortcutEnabled {
            guard hotKey == nil else { return }
            registerKeyboardShortcut()
        } else {
            removeKeyboardShortcut()
            preferences.shortcutAvailable = true
        }
    }

    private func registerKeyboardShortcut() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { delegate.togglePopover() }
            return noErr
        }, 1, &event, context, &hotKeyHandler)
        guard status == noErr else {
            preferences.shortcutAvailable = false
            return
        }
        let hotKeyID = EventHotKeyID(signature: 0x574C4447, id: 1)
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_W), UInt32(controlKey | optionKey | cmdKey),
                                         hotKeyID, GetApplicationEventTarget(), 0, &hotKey)
        preferences.shortcutAvailable = result == noErr
        if result != noErr { removeKeyboardShortcut() }
    }

    private func removeKeyboardShortcut() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
        hotKeyHandler = nil
    }

    func applicationWillTerminate(_ notification: Notification) {
        ticker?.invalidate()
        removeKeyboardShortcut()
    }
}

import AppKit
import Carbon
import SwiftUI
import WorkLedgerCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var ledger = Ledger()
    @Published var errorMessage: LocalizedText?
    private let store: LedgerStore
    private var isReadable = true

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

    func toggle(_ projectID: UUID) {
        _ = change { ledger in
            if ledger.active?.projectID == projectID {
                try ledger.stop(at: Date())
            } else {
                try ledger.start(projectID: projectID, at: Date())
            }
        }
    }

    func stop() { _ = change { try $0.stop(at: Date()) } }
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
        smokeTest = ProcessInfo.processInfo.environment["WORKLEDGER_SMOKE_TEST"] == "1"
        preferences = AppPreferences(defaults: smokeTest ? nil : .standard)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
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
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 285),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            window.title = preferences.language.text(.settingsTitle)
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: LocalizedRoot(preferences: preferences, content: SettingsPanel(preferences: preferences)))
            window.setContentSize(NSSize(width: 480, height: 285))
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

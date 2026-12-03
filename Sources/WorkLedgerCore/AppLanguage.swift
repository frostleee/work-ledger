import Foundation

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case russian = "ru"

    private static let preferenceKey = "appLanguage"

    public var id: Self { self }

    public var displayName: String { text(.languageSelfName) }

    public var locale: Locale {
        Locale(identifier: self == .english ? "en_US" : "ru_RU")
    }

    public init(defaults: UserDefaults?) {
        self = defaults?.string(forKey: Self.preferenceKey).flatMap(Self.init(rawValue:)) ?? .english
    }

    public func save(in defaults: UserDefaults?) {
        defaults?.set(rawValue, forKey: Self.preferenceKey)
    }

    public func text(_ text: LocalizedText) -> String {
        LocalizedResources.string(text.rawValue, language: self)
    }

    public func text(_ format: LocalizedFormat) -> String {
        let (key, arguments) = format.payload
        return String(format: LocalizedResources.string(key, language: self),
                      locale: locale, arguments: arguments)
    }
}

enum LocalizedResources {
    static let isPackagedApp = Bundle.main.bundleURL.pathExtension == "app"

    // SwiftPM generates Bundle.module for developer builds. The custom .app ships
    // the same resource bundle under Contents/Resources, not at a build-machine path.
    static let bundle: Bundle? = {
        guard isPackagedApp else { return Bundle.module }
        return Bundle.main.url(forResource: "WorkLedger_WorkLedgerCore", withExtension: "bundle")
            .flatMap(Bundle.init(url:))
    }()

    static let byLanguage: [AppLanguage: Bundle] = Dictionary(
        uniqueKeysWithValues: AppLanguage.allCases.compactMap { language in
            guard let url = bundle?.url(forResource: language.rawValue, withExtension: "lproj"),
                  let localizedBundle = Bundle(url: url) else { return nil }
            return (language, localizedBundle)
        }
    )

    static func string(_ key: String, language: AppLanguage) -> String {
        let translated = byLanguage[language]?.localizedString(forKey: key, value: nil, table: nil)
        if let translated, translated != key { return translated }
        return byLanguage[.english]?.localizedString(forKey: key, value: nil, table: nil) ?? key
    }
}

/// Labels and messages; translations live in the per-language Localizable.strings files.
public enum LocalizedText: String, CaseIterable, Sendable {
    case timerElapsed
    case stop
    case timerStopped
    case firstProject
    case firstProjectHelp
    case findProject
    case noProjects
    case stopTimer
    case startProject
    case dashboard
    case calendar
    case settings
    case quit
    case quitWorkLedger
    case timerKeepsRunning
    case projects
    case newProject
    case getStarted
    case setupHelp
    case addProject
    case deletion
    case deleteEntry
    case cancel
    case ok
    case deleteProject
    case deleteSubproject
    case addSubproject
    case projectTerms
    case rename
    case deleteProjectAction
    case deleteSubprojectAction
    case deleteEntryHelp
    case openParent
    case subproject
    case projectActions
    case stopAction
    case startAction
    case includesChildren
    case journal
    case journalPeriod
    case week
    case month
    case allTime
    case addTime
    case noEntriesInPeriod
    case manualEntryHint
    case workSession
    case notBillable
    case editEntry
    case edit
    case delete
    case confirmEntryDeletion
    case stopFirst
    case confirmProjectDeletion
    case confirmSubprojectDeletion
    case today
    case thisMonth
    case agreedNotPaid
    case extraRateUnknown
    case dismissMessage
    case lessThanMinute
    case newSubproject
    case renameSubproject
    case project
    case name
    case exampleProject
    case exampleSubproject
    case billing
    case hourly
    case fixedMonthly
    case currency
    case hourlyRate
    case monthlyFee
    case limits
    case hoursPerDay
    case hoursPerMonth
    case exampleFour
    case exampleEighty
    case extraRate
    case optional
    case limitsHint
    case save
    case invalidName
    case invalidFormCurrency
    case invalidFormRate
    case invalidDailyLimit
    case invalidMonthlyLimit
    case invalidExtraRate
    case startTime
    case endTime
    case note
    case noteHint
    case billableTime
    case invalidRange
    case futureEntry
    case previousMonth
    case nextMonth
    case allProjects
    case noEntries
    case noEntriesToday
    case running
    case menuBar
    case showTimer
    case keyboardShortcut
    case openMenuShortcut
    case shortcutUnavailable
    case timerAndNotifications
    case timerNotificationsEnabled
    case idlePauseAfter
    case idlePauseOff
    case idlePauseHelp
    case idlePauseNoticeTitle
    case overtimeNoticeTitle
    case loadFailure
    case journalUnavailable
    case saveFailure
    case editFailure
    case invalidCoreName
    case invalidCoreCurrency
    case invalidCoreRate
    case invalidLimit
    case projectMissing
    case invalidParent
    case activeTimerPreventsDeletion
    case invalidCoreRange
    case overlap
    case calendarTitle
    case settingsTitle
    case language
    case general
    case languageSelfName
}

/// Type-safe arguments for translated format strings.
public enum LocalizedFormat: Sendable {
    case contractLimits(String)
    case childTimeHint(String)
    case runningDeletionHint(String)
    case deletionDetails(String, Int, Int)
    case overLimit(String)
    case timeRemaining(String)
    case monthlyEstimate(String)
    case hourlySummary(String, String)
    case fixedSummary(String)
    case extraQuote(String)
    case pendingExtra(String, String)
    case inheritedTerms(String)
    case monthSummary(Int, String)
    case durationMinutes(Int)
    case durationHours(Int)
    case durationHoursMinutes(Int, Int)
    case dailyOvertimeNoticeBody(String)
    case monthlyOvertimeNoticeBody(String)
    case idlePauseNoticeBody(String)

    var payload: (key: String, arguments: [any CVarArg]) {
        switch self {
        case let .contractLimits(name): ("contractLimits", [name])
        case let .childTimeHint(name): ("childTimeHint", [name])
        case let .runningDeletionHint(name): ("runningDeletionHint", [name])
        case let .deletionDetails(name, entries, children): ("deletionDetails", [name, entries, children])
        case let .overLimit(time): ("overLimit", [time])
        case let .timeRemaining(time): ("timeRemaining", [time])
        case let .monthlyEstimate(amount): ("monthlyEstimate", [amount])
        case let .hourlySummary(time, rate): ("hourlySummary", [time, rate])
        case let .fixedSummary(amount): ("fixedSummary", [amount])
        case let .extraQuote(amount): ("extraQuote", [amount])
        case let .pendingExtra(time, quote): ("pendingExtra", [time, quote])
        case let .inheritedTerms(name): ("inheritedTerms", [name])
        case let .monthSummary(days, time): ("monthSummary", [days, time])
        case let .durationMinutes(minutes): ("durationMinutes", [minutes])
        case let .durationHours(hours): ("durationHours", [hours])
        case let .durationHoursMinutes(hours, minutes): ("durationHoursMinutes", [hours, minutes])
        case let .dailyOvertimeNoticeBody(project): ("dailyOvertimeNoticeBody", [project])
        case let .monthlyOvertimeNoticeBody(project): ("monthlyOvertimeNoticeBody", [project])
        case let .idlePauseNoticeBody(project): ("idlePauseNoticeBody", [project])
        }
    }
}

import Foundation
import SwiftUI
import WorkLedgerCore

@MainActor
final class AppPreferences: ObservableObject {
    private let defaults: UserDefaults?
    var changed: (() -> Void)?
    var languageChanged: (() -> Void)?

    @Published var language: AppLanguage {
        didSet {
            language.save(in: defaults)
            languageChanged?()
        }
    }

    static let idlePauseOptions = [0, 5, 10, 15, 30, 60]
    @Published var timerNotificationsEnabled: Bool {
        didSet {
            defaults?.set(timerNotificationsEnabled, forKey: "timerNotificationsEnabled")
            changed?()
        }
    }
    @Published var idlePauseMinutes: Int {
        didSet {
            defaults?.set(idlePauseMinutes, forKey: "idlePauseMinutes")
        }
    }

    @Published var shortcutAvailable = true
    @Published var shortcutEnabled: Bool {
        didSet {
            defaults?.set(shortcutEnabled, forKey: "menuShortcutEnabled")
            changed?()
        }
    }
    @Published var showTimerLabel: Bool {
        didSet {
            defaults?.set(showTimerLabel, forKey: "showTimerLabel")
            changed?()
        }
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        timerNotificationsEnabled = defaults?.object(forKey: "timerNotificationsEnabled") as? Bool ?? true
        let savedIdle = defaults?.integer(forKey: "idlePauseMinutes") ?? 0
        idlePauseMinutes = Self.idlePauseOptions.contains(savedIdle) ? savedIdle : 0
        language = AppLanguage(defaults: defaults)
        shortcutEnabled = defaults?.object(forKey: "menuShortcutEnabled") as? Bool ?? true
        showTimerLabel = defaults?.object(forKey: "showTimerLabel") as? Bool ?? true
    }
}

private struct WorkLedgerLanguageKey: EnvironmentKey {
    static let defaultValue: AppLanguage = .english
}

extension EnvironmentValues {
    var workLedgerLanguage: AppLanguage {
        get { self[WorkLedgerLanguageKey.self] }
        set { self[WorkLedgerLanguageKey.self] = newValue }
    }
}

/// All AppKit-hosted views share the same preference without resetting their SwiftUI state.
struct LocalizedRoot<Content: View>: View {
    @ObservedObject var preferences: AppPreferences
    let content: Content

    var body: some View {
        content
            .environment(\.workLedgerLanguage, preferences.language)
            .environment(\.locale, preferences.language.locale)
    }
}

struct SettingsPanel: View {
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        let language = preferences.language
        Form {
            Section(language.text(.general)) {
                Picker(language.text(.language), selection: $preferences.language) {
                    ForEach(AppLanguage.allCases) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                }
                .accessibilityIdentifier("workledger-language")
            }
            Section(language.text(.menuBar)) {
                Toggle(language.text(.showTimer), isOn: $preferences.showTimerLabel)
            }
            Section(language.text(.timerAndNotifications)) {
                Toggle(language.text(.timerNotificationsEnabled), isOn: $preferences.timerNotificationsEnabled)
                Picker(language.text(.idlePauseAfter), selection: $preferences.idlePauseMinutes) {
                    ForEach(AppPreferences.idlePauseOptions, id: \.self) { minutes in
                        Text(minutes == 0 ? language.text(.idlePauseOff) : language.text(.durationMinutes(minutes)))
                            .tag(minutes)
                    }
                }
                .accessibilityIdentifier("workledger-idle-pause")
                Text(language.text(.idlePauseHelp))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section(language.text(.keyboardShortcut)) {
                Toggle(language.text(.openMenuShortcut), isOn: $preferences.shortcutEnabled)
                if preferences.shortcutEnabled && !preferences.shortcutAvailable {
                    Label(language.text(.shortcutUnavailable), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 430, minHeight: 260)
    }
}

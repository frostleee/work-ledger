import Foundation
import SwiftUI

@MainActor
final class AppPreferences: ObservableObject {
    private let defaults: UserDefaults?
    var changed: (() -> Void)?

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
        shortcutEnabled = defaults?.object(forKey: "menuShortcutEnabled") as? Bool ?? true
        showTimerLabel = defaults?.object(forKey: "showTimerLabel") as? Bool ?? true
    }
}

struct SettingsPanel: View {
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        Form {
            Section("Строка меню") {
                Toggle("Показывать название и время активного проекта", isOn: $preferences.showTimerLabel)
            }
            Section("Горячая клавиша") {
                Toggle("Открывать меню по ⌃⌥⌘W", isOn: $preferences.shortcutEnabled)
                if preferences.shortcutEnabled && !preferences.shortcutAvailable {
                    Label("Сочетание занято или недоступно.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 430, minHeight: 180)
    }
}

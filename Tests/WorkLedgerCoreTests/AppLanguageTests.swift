import Foundation
import XCTest
@testable import WorkLedgerCore

final class AppLanguageTests: XCTestCase {
    func testFreshPreferencesAndUnrecognizedLanguageDefaultToEnglish() throws {
        let suite = "WorkLedger.AppLanguageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(AppLanguage(defaults: defaults), .english)
        defaults.set("fr", forKey: "appLanguage")
        XCTAssertEqual(AppLanguage(defaults: defaults), .english)
    }

    func testLanguageSelectionPersistsAndCanBeSwitchedBack() throws {
        let suite = "WorkLedger.AppLanguageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        AppLanguage.russian.save(in: defaults)
        XCTAssertEqual(AppLanguage(defaults: UserDefaults(suiteName: suite)), .russian)
        AppLanguage.english.save(in: defaults)
        XCTAssertEqual(AppLanguage(defaults: UserDefaults(suiteName: suite)), .english)
    }

    func testBothLanguagesRenderLabelsAndLeaveProjectNamesIntact() {
        let name = "Клиент A · 100% 📁"
        XCTAssertEqual(AppLanguage.english.text(.settings), "Settings")
        XCTAssertEqual(AppLanguage.russian.text(.settings), "Настройки")
        XCTAssertEqual(AppLanguage.english.text(.contractLimits(name)), "Contract limits: \(name)")
        XCTAssertEqual(AppLanguage.russian.text(.contractLimits(name)), "Лимиты договора: \(name)")
        XCTAssertEqual(AppLanguage.english.text(.durationHoursMinutes(2, 15)), "2 hr 15 min")
        XCTAssertEqual(AppLanguage.russian.text(.durationHoursMinutes(2, 15)), "2 ч 15 мин")
    }

    func testBothCatalogsHaveExactlyTheSameKeysAndCorrectPlaceholders() throws {
        let formats: [LocalizedFormat] = [
            .contractLimits("Project"), .childTimeHint("Project"), .runningDeletionHint("Project"),
            .deletionDetails("Project", 2, 1), .overLimit("1:00"), .timeRemaining("1:00"),
            .monthlyEstimate("€25"), .hourlySummary("1:00", "€25"), .fixedSummary("€25"),
            .extraQuote("€25"), .pendingExtra("1:00", "€25"), .inheritedTerms("Project"),
            .dailyOvertimeNoticeBody("Project"), .monthlyOvertimeNoticeBody("Project"), .idlePauseNoticeBody("Project"),
            .monthSummary(1, "1:00"), .durationMinutes(1), .durationHours(1), .durationHoursMinutes(1, 15),
        ]
        let expectedKeys = Set(LocalizedText.allCases.map(\.rawValue) + formats.map { $0.payload.key })
        let placeholder = try NSRegularExpression(pattern: #"%[1-9][0-9]*\$(?:@|ld)|%%"#)

        for language in AppLanguage.allCases {
            let bundle = try XCTUnwrap(LocalizedResources.byLanguage[language])
            let url = try XCTUnwrap(bundle.url(forResource: "Localizable", withExtension: "strings"))
            let catalog = try XCTUnwrap(
                PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
                    as? [String: String]
            )
            XCTAssertEqual(Set(catalog.keys), expectedKeys, language.rawValue)
            XCTAssertTrue(catalog.values.allSatisfy { !$0.isEmpty }, language.rawValue)

            for format in formats {
                let (key, arguments) = format.payload
                let template = try XCTUnwrap(catalog[key])
                let string = template as NSString
                let range = NSRange(location: 0, length: string.length)
                let actual = placeholder.matches(in: template, range: range)
                    .map { string.substring(with: $0.range) }.filter { $0 != "%%" }
                let expected = arguments.enumerated().map { index, argument in
                    "%\(index + 1)$\(argument is Int ? "ld" : "@")"
                }
                XCTAssertEqual(actual.sorted(), expected.sorted(), "\(language.rawValue): \(key)")
                XCTAssertFalse(placeholder.stringByReplacingMatches(in: template, range: range, withTemplate: "").contains("%"),
                               "\(language.rawValue): invalid placeholder in \(key)")
            }
        }
    }

    func testEachLanguageFormatsCalendarDatesInItsOwnLocale() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let date = Date(timeIntervalSince1970: 1_767_484_800) // January 4, 2026 in UTC
        let english = Date.FormatStyle(locale: AppLanguage.english.locale, timeZone: utc).month(.wide)
        let russian = Date.FormatStyle(locale: AppLanguage.russian.locale, timeZone: utc).month(.wide)

        XCTAssertEqual(date.formatted(english), "January")
        XCTAssertEqual(date.formatted(russian), "январь")
    }
}

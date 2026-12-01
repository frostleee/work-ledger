import SwiftUI
import WorkLedgerCore

struct WorkCalendarView: View {
    @Environment(\.workLedgerLanguage) private var language
    @ObservedObject var model: AppModel
    @State private var displayedDate = Date()
    @State private var selectedDay: Date?
    @State private var projectID: UUID?

    private var calendar: Calendar { .autoupdatingCurrent }
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 5), count: 7) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            if let month = calendar.dateInterval(of: .month, for: displayedDate) {
                let report = model.ledger.workByDay(in: month, calendar: calendar, now: context.date, projectID: projectID)
                let day = selectedDay.flatMap { month.contains($0) && $0 < month.end ? $0 : nil } ??
                    (context.date >= month.start && context.date < month.end ? calendar.startOfDay(for: context.date) : month.start)
                VStack(alignment: .leading, spacing: 12) {
                    toolbar(month: month, today: context.date)
                    let total = report.values.flatMap { $0 }.reduce(0) { $0 + $1.duration }
                    Text(language.text(.monthSummary(report.count, hours(total))))
                        .foregroundStyle(.secondary)
                    days(month: month, report: report, selection: day, today: context.date)
                    Divider()
                    let dayEntries = report[day] ?? []
                    HStack {
                        Text(day.formatted(.dateTime.day().month(.wide).year().locale(language.locale)))
                            .font(.headline)
                        Spacer()
                        if !dayEntries.isEmpty {
                            Text(hours(dayEntries.reduce(0) { $0 + $1.duration })).font(.headline.monospacedDigit())
                        }
                    }
                    entries(dayEntries)
                }
                .padding(18)
            }
        }
        .onChange(of: model.ledger.projects.map(\.id)) { _, ids in
            if let projectID, !ids.contains(projectID) { self.projectID = nil }
        }
    }

    private func toolbar(month: DateInterval, today: Date) -> some View {
        HStack {
            Button { moveMonth(-1, from: month.start) } label: { Image(systemName: "chevron.left") }
                .help(language.text(.previousMonth)).accessibilityLabel(language.text(.previousMonth))
            Button { moveMonth(1, from: month.start) } label: { Image(systemName: "chevron.right") }
                .help(language.text(.nextMonth)).accessibilityLabel(language.text(.nextMonth))
                .disabled(calendar.isDate(month.start, equalTo: today, toGranularity: .month))
            Text(month.start.formatted(.dateTime.month(.wide).year().locale(language.locale)).capitalized(with: language.locale))
                .font(.title2.weight(.semibold))
            Spacer()
            Button(language.text(.today)) {
                displayedDate = today
                selectedDay = calendar.startOfDay(for: today)
            }
            Picker(language.text(.project), selection: $projectID) {
                Text(language.text(.allProjects)).tag(nil as UUID?)
                ForEach(model.ledger.projects.filter { $0.parentID == nil }) { parent in
                    Text(parent.name).tag(Optional(parent.id))
                    ForEach(model.ledger.children(of: parent.id)) { child in
                        Text(parent.name + " / " + child.name).tag(Optional(child.id))
                    }
                }
            }
            .labelsHidden()
            .accessibilityLabel(language.text(.project))
            .frame(width: 230)
        }
    }

    private func days(month: DateInterval, report: [Date: [CalendarWorkEntry]], selection: Date, today: Date) -> some View {
        let dates = monthDays(month)
        var labelsCalendar = calendar
        labelsCalendar.locale = language.locale
        let weekdayNames = labelsCalendar.shortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let leading = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(0..<7) { index in
                Text(weekdayNames[(first + index) % 7]).font(.caption.weight(.medium))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            ForEach(0..<leading, id: \.self) { _ in
                Color.clear.frame(height: 50).accessibilityHidden(true)
            }
            ForEach(dates, id: \.self) { date in
                dayCell(date, entries: report[date] ?? [], selected: date == selection,
                        isToday: calendar.isDate(date, inSameDayAs: today))
            }
        }
    }

    private func dayCell(_ date: Date, entries: [CalendarWorkEntry], selected: Bool, isToday: Bool) -> some View {
        let sum = entries.reduce(0) { $0 + $1.duration }
        let number = calendar.component(.day, from: date)
        return Button { selectedDay = date } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(number.formatted()).font(.subheadline.weight(isToday ? .bold : .medium))
                if !entries.isEmpty { Text(hours(sum)).font(.caption.monospacedDigit()).lineLimit(1) }
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
            .background(tint(selected: selected, worked: !entries.isEmpty), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(Date.FormatStyle(date: .abbreviated, locale: language.locale)))
        .accessibilityValue(entries.isEmpty ? language.text(.noEntries) : hours(sum))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func entries(_ values: [CalendarWorkEntry]) -> some View {
        if values.isEmpty {
            Text(language.text(.noEntriesToday)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(values) { entry in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(projectName(entry.projectID)).fontWeight(.medium)
                                if !entry.note.isEmpty { Text(entry.note).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if entry.running { Text(language.text(.running)).foregroundStyle(Color.accentColor) }
                            if !entry.billable { Text(language.text(.notBillable)).foregroundStyle(.secondary) }
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(hours(entry.duration)).monospacedDigit()
                                let timeStyle = Date.FormatStyle(time: .shortened, locale: language.locale)
                                Text(entry.start.formatted(timeStyle) + " – " + entry.end.formatted(timeStyle))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }

    private func projectName(_ id: UUID) -> String {
        guard let project = model.ledger.projects.first(where: { $0.id == id }) else { return language.text(.project) }
        let parent = project.parentID.flatMap { id in model.ledger.projects.first(where: { $0.id == id }) }
        return parent.map { $0.name + " / " + project.name } ?? project.name
    }

    private func moveMonth(_ offset: Int, from date: Date) {
        guard let next = calendar.date(byAdding: .month, value: offset, to: date) else { return }
        displayedDate = next
        selectedDay = nil
    }

    private func monthDays(_ month: DateInterval) -> [Date] {
        var result: [Date] = []
        var cursor = calendar.startOfDay(for: month.start)
        while cursor < month.end {
            result.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor), next > cursor else { break }
            cursor = calendar.startOfDay(for: next)
        }
        return result
    }

    private func tint(selected: Bool, worked: Bool) -> Color {
        if selected { return Color.accentColor.opacity(0.20) }
        return worked ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.045)
    }

    private func hours(_ seconds: TimeInterval) -> String {
        if seconds > 0 && seconds < 60 { return language.text(.lessThanMinute) }
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 60 { return language.text(.durationMinutes(minutes)) }
        if minutes % 60 == 0 { return language.text(.durationHours(minutes / 60)) }
        return language.text(.durationHoursMinutes(minutes / 60, minutes % 60))
    }
}

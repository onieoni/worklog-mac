import Foundation

struct WidgetSnapshot: Codable, Equatable {
    static let groupInfoKey = "WorkLogAppGroup"
    static let kind = "WorkLogDailyCount"
    static let calendarKind = "WorkLogMonthlyCalendar"
    let day: String
    let count: Int
    // Optional so snapshots from older Today widgets can still be decoded.
    let monthCounts: [String: Int]?
    let earliestMonth: String?
    let dayTitles: [String: [String]]?

    static func fileURL() -> URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: groupInfoKey) as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("daily-count.json")
    }

    static func selectionURL() -> URL? {
        fileURL()?.deletingLastPathComponent().appendingPathComponent("calendar-selection.json")
    }

    static func monthStart(_ date: Date, offset: Int = 0) -> Date? {
        let calendar = WorkLog.calendar
        guard let start = calendar.dateInterval(of: .month, for: date)?.start else { return nil }
        return calendar.date(byAdding: .month, value: offset, to: start)
    }

    static func selectable(_ key: String, relativeTo today: Date) -> Bool {
        guard let date = WorkLog.date(key),
              let first = monthStart(today, offset: -12),
              let last = monthStart(today, offset: 1) else { return false }
        return date >= first && date < last
    }

    static func link(for day: String) -> URL {
        URL(string: "worklog://calendar/\(day)")!
    }

    static func linkedDay(_ url: URL) -> String? {
        guard let link = URLComponents(url: url, resolvingAgainstBaseURL: false),
              link.scheme == "worklog", link.host == "calendar", link.user == nil,
              link.password == nil, link.port == nil, link.query == nil, link.fragment == nil,
              link.path.hasPrefix("/") else { return nil }
        let day = String(link.path.dropFirst())
        return WorkLog.date(day) == nil ? nil : day
    }

    static func make(from items: [WorkItem], for date: Date) -> Self {
        let day = WorkLog.day(date)
        let lower = monthStart(date, offset: -12).map(WorkLog.day) ?? day
        let upper = monthStart(date, offset: 2).map(WorkLog.day) ?? day
        var daily: [String: Int] = [:]
        var titles: [String: [String]] = [:]
        for item in items {
            let title = item.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let excerpt = title.count > 64 ? String(title.prefix(63)) + "…" : title
            for key in Set(item.days) where key >= lower && key < upper {
                daily[key, default: 0] += 1
                if !excerpt.isEmpty, titles[key, default: []].count < 2, !titles[key, default: []].contains(excerpt) {
                    titles[key, default: []].append(excerpt)
                }
            }
        }
        return .init(day: day, count: daily[day, default: 0], monthCounts: daily, earliestMonth: lower, dayTitles: titles)
    }

    func monthlyCount(for key: String) -> Int? {
        guard let source = WorkLog.date(day), let date = WorkLog.date(key) else { return nil }
        guard let monthCounts else { return key == day ? count : nil }
        let lower = earliestMonth.flatMap(WorkLog.date) ?? Self.monthStart(source)
        guard let lower, let upper = Self.monthStart(source, offset: 2), date >= lower, date < upper else { return nil }
        return monthCounts[key, default: 0]
    }

    func titles(for key: String) -> [String] {
        guard monthlyCount(for: key) != nil else { return [] }
        return dayTitles?[key] ?? []
    }

    static func monthCells(for date: Date) -> [String?] {
        let calendar = WorkLog.calendar
        guard let start = calendar.dateInterval(of: .month, for: date)?.start,
              let days = calendar.range(of: .day, in: .month, for: start) else {
            return Array(repeating: nil, count: 42)
        }
        let leading = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        return (0..<42).map { index in
            let day = index - leading + 1
            guard days.contains(day),
                  let date = calendar.date(byAdding: .day, value: day - 1, to: start) else { return nil }
            return WorkLog.day(date)
        }
    }

    func count(for date: Date) -> Int? {
        day == WorkLog.day(date) ? count : nil
    }
}

struct WidgetCalendarSelection: Codable {
    let day: String

    static func resolve(_ saved: Self?, relativeTo today: Date) -> String {
        guard let saved, WidgetSnapshot.selectable(saved.day, relativeTo: today) else { return WorkLog.day(today) }
        return saved.day
    }
}

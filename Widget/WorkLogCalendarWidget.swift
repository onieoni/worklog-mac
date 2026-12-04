import AppIntents
import SwiftUI
import WidgetKit

struct SelectWorkLogDayIntent: AppIntent {
    static let title: LocalizedStringResource = "Select a WorkLog Day"
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "Day") var day: String

    init() {}
    init(day: String) { self.day = day }

    func perform() async throws -> some IntentResult {
        guard WidgetSnapshot.selectable(day, relativeTo: Date()),
              let url = WidgetSnapshot.selectionURL() else { return .result() }
        let bytes = try JSONEncoder().encode(WidgetCalendarSelection(day: day))
        try bytes.write(to: url, options: .atomic)
        return .result()
    }
}

struct MonthEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let selection: WidgetCalendarSelection?
    let preview: Bool

    var today: String { WorkLog.day(date) }
    var selected: String { WidgetCalendarSelection.resolve(selection, relativeTo: date) }
    var displayedMonth: Date { WorkLog.date(selected) ?? date }
    var refreshNeeded: Bool { !preview && (snapshot?.day != today || snapshot?.dayTitles == nil) }

    func monthTarget(_ offset: Int) -> String? {
        guard let day = WidgetSnapshot.monthStart(displayedMonth, offset: offset).map(WorkLog.day),
              WidgetSnapshot.selectable(day, relativeTo: date) else { return nil }
        return day
    }

    func count(for key: String) -> Int? {
        if preview {
            let number = Int(key.suffix(2)) ?? 0
            return key == selected ? 2 : (number % 4 == 0 ? number % 10 + 1 : 0)
        }
        return snapshot?.monthlyCount(for: key)
    }

    var titles: [String] {
        preview ? ["Review the build output", "Update the project checklist"] : (snapshot?.titles(for: selected) ?? [])
    }
}

struct MonthProvider: TimelineProvider {
    func placeholder(in context: Context) -> MonthEntry {
        MonthEntry(date: Date(), snapshot: nil, selection: nil, preview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (MonthEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<MonthEntry>) -> Void) {
        let now = Date()
        let current = entry(at: now)
        let refresh = WorkLog.calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(900)
        let next = MonthEntry(date: refresh, snapshot: current.snapshot, selection: current.selection, preview: false)
        completion(Timeline(entries: [current, next], policy: .after(refresh)))
    }

    private func entry(at date: Date) -> MonthEntry {
        let snapshot = WidgetSnapshot.fileURL().flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
        let selection = WidgetSnapshot.selectionURL().flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(WidgetCalendarSelection.self, from: $0) }
        return MonthEntry(date: date, snapshot: snapshot, selection: selection, preview: false)
    }
}

@main struct WorkLogCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.calendarKind, provider: MonthProvider()) { entry in
            MonthWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("WorkLog Calendar")
        .description("Browse months and preview work titles without opening WorkLog.")
        .supportedFamilies([.systemLarge, .systemExtraLarge])
    }
}

struct MonthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MonthEntry
    let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    var title: String { format(entry.displayedMonth, "MMMM yyyy") }

    var body: some View {
        Group {
            if family == .systemExtraLarge {
                HStack(spacing: 14) {
                    calendar.frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    details.frame(width: 180, alignment: .leading)
                }
            } else {
                VStack(spacing: 6) {
                    calendar
                    Divider()
                    details
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var calendar: some View {
        let cells = WidgetSnapshot.monthCells(for: entry.displayedMonth)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Label(title, systemImage: "calendar").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                monthButton("chevron.left", target: entry.monthTarget(-1), label: "Previous Month")
                Button(intent: SelectWorkLogDayIntent(day: entry.today)) {
                    Text("Today").font(.caption2.weight(.semibold)).padding(.horizontal, 4)
                }.buttonStyle(.plain).accessibilityLabel("Go to Today")
                monthButton("chevron.right", target: entry.monthTarget(1), label: "Next Month")
            }
            HStack(spacing: 3) {
                ForEach(weekdays, id: \.self) { weekday in
                    Text(weekday).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }.accessibilityHidden(true)
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(0..<7, id: \.self) { column in
                        cell(cells[row * 7 + column])
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(WorkLog.date(entry.selected).map { format($0, "EEE, MMM d") } ?? entry.selected)
                .font(.caption.weight(.semibold))
            if entry.titles.isEmpty {
                Text(entry.refreshNeeded ? "Open WorkLog to refresh" : (entry.count(for: entry.selected) == 0 ? "No records" : "No titles available"))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            } else {
                ForEach(entry.titles, id: \.self) { title in
                    Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).privacySensitive()
                }
            }
            Link(destination: WidgetSnapshot.link(for: entry.selected)) {
                Label("Open in WorkLog", systemImage: "arrow.up.right").font(.caption2.weight(.medium))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.calendar = WorkLog.calendar
        formatter.timeZone = WorkLog.seoul
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    @ViewBuilder
    private func monthButton(_ icon: String, target: String?, label: String) -> some View {
        if let target {
            Button(intent: SelectWorkLogDayIntent(day: target)) {
                Image(systemName: icon).font(.caption.weight(.semibold)).padding(3)
            }.buttonStyle(.plain).accessibilityLabel(label)
        } else {
            Image(systemName: icon).font(.caption.weight(.semibold)).padding(3).opacity(0.24)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func cell(_ key: String?) -> some View {
        if let key {
            let count = entry.count(for: key)
            let active = key == entry.selected
            let isToday = key == entry.today
            Button(intent: SelectWorkLogDayIntent(day: key)) {
                VStack(spacing: 0) {
                    Text(String(Int(key.suffix(2)) ?? 0))
                        .font(.system(size: 12, weight: isToday || active ? .bold : .medium, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(count.flatMap { $0 > 0 ? String($0) : nil } ?? " ")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.accentColor)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(isToday ? 0.11 : 0.04),
                            in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(count.map { "\(key), \($0) records" } ?? "\(key), record count unavailable")
            .accessibilityAddTraits(active ? [.isSelected] : [])
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityHidden(true)
        }
    }
}

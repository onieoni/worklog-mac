import SwiftUI
import WidgetKit

struct DailyEntry: TimelineEntry {
    let date: Date
    let count: Int?
}

struct DailyProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyEntry { DailyEntry(date: Date(), count: 4) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (DailyEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<DailyEntry>) -> Void) {
        let now = Date()
        guard let midnight = WorkLog.calendar.dateInterval(of: .day, for: now)?.end else {
            completion(Timeline(entries: [entry(at: now)], policy: .after(now.addingTimeInterval(900))))
            return
        }
        completion(Timeline(entries: [entry(at: now), DailyEntry(date: midnight, count: nil)], policy: .after(midnight)))
    }

    private func entry(at date: Date) -> DailyEntry {
        let snapshot = WidgetSnapshot.fileURL()
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
        return DailyEntry(date: date, count: snapshot?.count(for: date))
    }
}

@main struct WorkLogDailyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: DailyProvider()) { entry in
            VStack(alignment: .leading, spacing: 7) {
                Label("WorkLog", systemImage: "calendar").font(.headline)
                Text(WorkLog.day(entry.date)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength: 3)
                if let count = entry.count {
                    Text("\(count)").font(.system(size: 32, weight: .semibold, design: .rounded))
                        .accessibilityLabel("\(count) records")
                } else {
                    Text("Open to refresh").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(WidgetSnapshot.link(for: WorkLog.day(entry.date)))
        }
        .configurationDisplayName("WorkLog Today")
        .description("See your record count and open that date in the calendar.")
        .supportedFamilies([.systemSmall])
    }
}

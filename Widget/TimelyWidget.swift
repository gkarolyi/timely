import SwiftUI
import TimelyCore
import WidgetKit

struct TrackingEntry: TimelineEntry {
    let date: Date
    var project: String?
    var start: Date?
    var unavailable = false
}

struct TrackingProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrackingEntry {
        TrackingEntry(date: .now, project: "Studio", start: .now.addingTimeInterval(-1458))
    }

    func getSnapshot(in context: Context, completion: @escaping (TrackingEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TrackingEntry>) -> Void) {
        let entry = currentEntry()
        // Explicit reloads handle tracking changes. Retry if the shared file was inaccessible.
        completion(Timeline(entries: [entry], policy: entry.unavailable ? .after(entry.date.addingTimeInterval(300)) : .never))
    }

    private func currentEntry() -> TrackingEntry {
        let now = Date()
        do {
            let ledger = try LedgerFile.read(at: SharedLedger.url())
            guard let session = ledger.active else { return TrackingEntry(date: now) }
            return TrackingEntry(date: now, project: ledger.project(session.projectID)?.name, start: session.start)
        } catch {
            return TrackingEntry(date: now, unavailable: true)
        }
    }
}

@main
struct TimelyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedLedger.widgetKind, provider: TrackingProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                if let project = entry.project, let start = entry.start {
                    Text(project).font(.headline).lineLimit(2)
                    Text(timerInterval: start...Date.distantFuture, countsDown: false, showsHours: true)
                        .font(.title2).monospacedDigit()
                } else {
                    Image(systemName: "stopwatch").font(.title2).accessibilityHidden(true)
                    Text(entry.unavailable ? "Timely unavailable" : "Not tracking")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(URL(string: "interval://start"))
        }
        .configurationDisplayName("Timely")
        .description("See the active project and elapsed time.")
        .supportedFamilies([.systemSmall])
    }
}

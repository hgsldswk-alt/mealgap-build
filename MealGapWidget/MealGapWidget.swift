import ActivityKit
import SwiftUI
import WidgetKit

@main
struct MealGapWidgets: WidgetBundle {
    var body: some Widget {
        DefaultMealWidget()
        ExpandedMealWidget()
        LockMealWidget()
        MealGapActivity()
    }
}

struct MealGapActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MealActivity.self) { context in
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("home.elapsed")).font(.headline)
                    Text(L.f("home.since", L.date(context.state.start, zone: context.state.zone, timeOnly: true))).font(.caption)
                }
                Spacer()
                timer(context.state.start, stale: context.isStale).font(.title2.bold())
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 0.97, green: 0.96, blue: 0.94))
            .foregroundStyle(Color(red: 0.15, green: 0.12, blue: 0.10))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "fork.knife") }
                DynamicIslandExpandedRegion(.trailing) { timer(context.state.start, stale: context.isStale) }
                DynamicIslandExpandedRegion(.bottom) { Text(L.f("home.since", L.date(context.state.start, zone: context.state.zone, timeOnly: true))) }
            } compactLeading: {
                Image(systemName: "fork.knife")
            } compactTrailing: {
                timer(context.state.start, stale: context.isStale).frame(width: 57)
            } minimal: {
                Image(systemName: "clock")
            }
        }
    }

    @ViewBuilder private func timer(_ start: Date, stale: Bool) -> some View {
        if stale { Text(L.t("activity.open")) }
        else { Text(timerInterval: start...start.addingTimeInterval(8 * 3600), countsDown: false).monospacedDigit() }
    }
}

private struct MealWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: MealWidgetSnapshot
}

private struct MealWidgetProvider: TimelineProvider {
    let premium: ExtraWidget?

    func placeholder(in context: Context) -> MealWidgetEntry {
        MealWidgetEntry(date: .now, snapshot: MealWidgetSnapshot(start: Date().addingTimeInterval(-7200),
                                                                targetMinutes: 240, fullAccess: true))
    }

    func getSnapshot(in context: Context, completion: @escaping (MealWidgetEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : MealWidgetEntry(date: .now, snapshot: snapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MealWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = snapshot()
        var dates = [now]
        if let start = snapshot.start {
            let end = start.addingTimeInterval(8 * 3600)
            if start > now { dates.append(start) }
            if end > now { dates.append(end) }
        }
        if let expiry = snapshot.expires, expiry > now, premium != nil { dates.append(expiry) }
        let entries = Array(Set(dates)).sorted().map { MealWidgetEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(900))))
    }

    private func snapshot() -> MealWidgetSnapshot {
        guard let data = UserDefaults(suiteName: ExtraWidget.group)?.data(forKey: ExtraWidget.snapshotKey),
              let snapshot = try? JSONDecoder().decode(MealWidgetSnapshot.self, from: data) else { return MealWidgetSnapshot() }
        return snapshot
    }
}

private struct MealTimerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MealWidgetEntry
    let premium: ExtraWidget?

    private var locked: Bool { premium.map { !entry.snapshot.allows($0, at: entry.date) } ?? false }
    private var compact: Bool { family == .accessoryInline || family == .accessoryCircular }

    var body: some View {
        Group {
            if compact {
                if locked { Label(L.t("widget.locked"), systemImage: "lock.fill") }
                else { reading }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label(L.t("home.elapsed"), systemImage: locked ? "lock.fill" : "fork.knife")
                        .font(.caption.weight(.semibold))
                    if locked { Text(L.t("widget.locked")).font(.headline) }
                    else { reading.font(.title3.bold()) }
                    if !locked, premium == .home, let minutes = entry.snapshot.targetMinutes {
                        Text(L.f("home.target", L.duration(Double(minutes) * 60))).font(.caption)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.97, green: 0.92, blue: 0.85), Color(red: 0.90, green: 0.81, blue: 0.73)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .widgetURL(locked ? premium?.url : URL(string: "meal-gap://timer"))
    }

    @ViewBuilder private var reading: some View {
        if let start = entry.snapshot.start, start <= entry.date {
            let end = start.addingTimeInterval(8 * 3600)
            if entry.date < end {
                Text(timerInterval: start...end, countsDown: false).monospacedDigit().minimumScaleFactor(0.55).lineLimit(1)
            } else { Text(L.t("activity.open")) }
        } else if compact { Image(systemName: "fork.knife") }
        else { Text(L.t("home.empty")) }
    }
}

private struct DefaultMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "meal-gap.default", provider: MealWidgetProvider(premium: nil)) {
            MealTimerWidgetView(entry: $0, premium: nil)
        }
        .configurationDisplayName(Text(L.t("widget.default")))
        .description(Text(L.t("widget.defaultDetail")))
        .supportedFamilies([.systemSmall])
    }
}

private struct ExpandedMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "meal-gap.expanded", provider: MealWidgetProvider(premium: .home)) {
            MealTimerWidgetView(entry: $0, premium: .home)
        }
        .configurationDisplayName(Text(L.t("widget.home")))
        .description(Text(L.t("widget.homeDetail")))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct LockMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "meal-gap.lock", provider: MealWidgetProvider(premium: .lock)) {
            MealTimerWidgetView(entry: $0, premium: .lock)
        }
        .configurationDisplayName(Text(L.t("widget.lock")))
        .description(Text(L.t("widget.lockDetail")))
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

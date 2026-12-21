import WidgetKit
import SwiftUI
import SenkuCore
import SenkuUI

/// What is due next, on the Home or Lock Screen. Read only: tapping it opens
/// Dues in the app, where a due is ticked off.
struct DuesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SenkuDues", provider: DuesProvider()) { entry in
            DuesWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "senku://dues"))
        }
        .configurationDisplayName("Dues")
        .description("What's due next, and how long until it.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct DuesEntry: TimelineEntry {
    let date: Date
    let summary: DuesSummary
    var isInstalled = true
}

struct DuesProvider: TimelineProvider {
    private func summary() -> (DuesSummary, Bool) {
        let installed = ExtraStore.isInstalled(.dues)
        return (installed ? DuesSummary(store: DueDateStore()) : DuesSummary(), installed)
    }

    func placeholder(in context: Context) -> DuesEntry {
        let day: TimeInterval = 86_400
        return DuesEntry(date: .now, summary: DuesSummary(items: [
            .init(id: UUID(), title: "Credit card", due: .now.addingTimeInterval(2 * day), amount: 420),
            .init(id: UUID(), title: "Rent", due: .now.addingTimeInterval(6 * day), amount: 900),
            .init(id: UUID(), title: "Phone", due: .now.addingTimeInterval(11 * day), amount: 35),
        ]))
    }

    func getSnapshot(in context: Context, completion: @escaping (DuesEntry) -> Void) {
        let (summary, installed) = summary()
        completion(context.isPreview && summary.items.isEmpty
            ? placeholder(in: context)
            : DuesEntry(date: .now, summary: summary, isInstalled: installed))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DuesEntry>) -> Void) {
        // One entry for now and one at each of the next seven midnights, so
        // "3 days" becomes "2 days" without the app being opened. The app
        // reloads this whenever a due changes.
        let (summary, installed) = summary()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let dates = [Date.now] + (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let entries = dates.map { DuesEntry(date: $0, summary: summary, isInstalled: installed) }
        completion(Timeline(entries: entries, policy: .after(dates.last!)))
    }
}

struct DuesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DuesEntry

    private var items: [DuesSummary.Item] { entry.summary.items }

    var body: some View {
        if !entry.isInstalled {
            Text("No Dues")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        } else if items.isEmpty {
            VStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                Text("Nothing due")
                    .font(.caption.weight(.semibold))
            }
        } else {
            switch family {
            case .accessoryRectangular: lockScreen
            case .systemMedium: medium
            default: small
            }
        }
    }

    private func days(_ item: DuesSummary.Item) -> Int { item.daysLeft(from: entry.date) }

    private func when(_ days: Int) -> String {
        days < 0 ? "\(-days)d late" : days == 0 ? "Today" : days == 1 ? "Tomorrow" : "In \(days) days"
    }

    private func tint(_ days: Int) -> Color {
        days <= 0 ? .red : days <= 3 ? .orange : .secondary
    }

    private func money(_ amount: Double) -> String {
        amount.formatted(.currency(code: entry.summary.currencyCode).precision(.fractionLength(0...2)))
    }

    /// The next one, large: how many days, and what.
    private var small: some View {
        let next = items[0]
        let d = days(next)
        return VStack(alignment: .leading, spacing: 2) {
            Label("Next due", systemImage: "calendar.badge.clock")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(d <= 0 ? (d == 0 ? "Today" : "\(-d)") : "\(d)")
                    .font(.system(size: d == 0 ? 30 : 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if d != 0 {
                    Text(d < 0 ? "late" : d == 1 ? "day" : "days")
                        .font(.caption.weight(.semibold))
                }
            }
            .foregroundStyle(d <= 3 ? tint(d) : .primary)
            Text(next.title)
                .font(.headline)
                .lineLimit(1)
            if let amount = next.amount {
                Text(money(amount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// The next four, one line each.
    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Dues", systemImage: "calendar.badge.clock")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(items.prefix(4)) { item in
                let d = days(item)
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let amount = item.amount {
                        Text(money(amount))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(when(d))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint(d))
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var lockScreen: some View {
        let next = items[0]
        return VStack(alignment: .leading, spacing: 1) {
            Label(when(days(next)), systemImage: "calendar.badge.clock")
                .font(.caption.weight(.semibold))
            Text(next.title)
                .font(.headline)
                .lineLimit(1)
            if items.count > 1 {
                Text("then \(items[1].title)")
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

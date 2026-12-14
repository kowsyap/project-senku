import WidgetKit
import SwiftUI
import SenkuCore
import SenkuUI

/// Expenses on the Home Screen. Opens the Expenses screen when tapped.
struct ExpensesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SenkuExpenses", provider: MoneyProvider(kind: .expenses)) { entry in
            MoneyWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "senku://expenses"))
        }
        .configurationDisplayName("Expenses")
        .description("Where your money went, and the last six months.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Income on the Home Screen. Opens the Income screen when tapped.
struct IncomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SenkuIncome", provider: MoneyProvider(kind: .income)) { entry in
            MoneyWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "senku://income"))
        }
        .configurationDisplayName("Income")
        .description("Where your money came from, and the last six months.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MoneyWidgetEntry: TimelineEntry {
    let date: Date
    let kind: MoneyStore.Kind
    let entries: [MoneyEntry]
    var isInstalled = true
}

struct MoneyProvider: TimelineProvider {
    let kind: MoneyStore.Kind

    private func current() -> MoneyWidgetEntry {
        let installed = ExtraStore.isInstalled(kind == .expenses ? .expenses : .income)
        return MoneyWidgetEntry(
            date: .now,
            kind: kind,
            entries: installed ? MoneyStore(kind).entries : [],
            isInstalled: installed
        )
    }

    func placeholder(in context: Context) -> MoneyWidgetEntry {
        let month = YearMonth.current()
        return MoneyWidgetEntry(date: .now, kind: kind, entries: [
            MoneyEntry(month: month, name: "Groceries", category: "Groceries", amounts: [240]),
            MoneyEntry(month: month, name: "Rent", category: "Rent", amounts: [900]),
            MoneyEntry(month: month.adding(-1), name: "Dinner", category: "Restaurants", amounts: [120]),
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (MoneyWidgetEntry) -> Void) {
        completion(context.isPreview && MoneyStore(kind).entries.isEmpty ? placeholder(in: context) : current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MoneyWidgetEntry>) -> Void) {
        // The app reloads this on every save; the only other change is a new
        // month starting, which moves the six-month window along.
        let nextMonth = YearMonth.current().adding(1).firstDay()
        completion(Timeline(entries: [current()], policy: .after(nextMonth)))
    }
}

struct MoneyWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MoneyWidgetEntry

    var body: some View {
        MoneyWidgetView(
            kind: entry.kind,
            entries: entry.entries,
            isMedium: family == .systemMedium,
            isInstalled: entry.isInstalled
        )
    }
}

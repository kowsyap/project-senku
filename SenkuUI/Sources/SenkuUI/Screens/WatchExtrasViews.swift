#if os(watchOS)
import SwiftUI
import Charts
import SenkuCore

/// Dues on the wrist: what is next, and how long until it. Read only — ticking
/// one off means a payment and maybe a spend, which is the phone's to record.
public struct WatchDuesView: View {
    private let summary: DuesSummary

    public init(summary: DuesSummary) {
        self.summary = summary
    }

    public var body: some View {
        if summary.items.isEmpty {
            ContentUnavailableView("All clear", systemImage: "checkmark.circle", description: Text("Nothing due."))
        } else {
            List(summary.items) { item in
                let days = item.daysLeft()
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.headline)
                            .lineLimit(1)
                        if let amount = item.amount {
                            Text(amount.formatted(.currency(code: summary.currencyCode).precision(.fractionLength(0...2))))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    VStack(spacing: 0) {
                        Text(days < 0 ? "\(-days)" : "\(days)")
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                        Text(days < 0 ? "late" : days == 0 ? "today" : days == 1 ? "day" : "days")
                            .font(.system(size: 9, weight: .heavy))
                            .textCase(.uppercase)
                    }
                    .foregroundStyle(Self.tint(days))
                }
            }
        }
    }

    /// Red when late or today, orange within three days, otherwise quiet.
    static func tint(_ days: Int) -> Color {
        days <= 0 ? .red : days <= 3 ? .orange : .secondary
    }
}

/// This month's spending on the wrist: the donut, the total in it, and the
/// biggest categories. Read only; spends are added on the phone or by Siri.
public struct WatchSpendView: View {
    private let summary: SpendSummary

    public init(summary: SpendSummary) {
        self.summary = summary
    }

    private func money(_ amount: Double) -> String {
        amount.formatted(.currency(code: summary.currencyCode).precision(.fractionLength(0)))
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                ZStack {
                    if summary.total > 0 {
                        Chart(summary.slices) { slice in
                            SectorMark(angle: .value("Total", slice.total), innerRadius: .ratio(0.64), angularInset: 1.5)
                                .cornerRadius(3)
                                .foregroundStyle(Color(hex: slice.colour))
                        }
                        .chartLegend(.hidden)
                    } else {
                        Circle().stroke(.quaternary, lineWidth: 14).padding(7)
                    }
                    VStack(spacing: 0) {
                        Text(money(summary.total))
                            .font(.headline)
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(summary.month.firstDay().formatted(.dateTime.month(.wide)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 30)
                }
                .frame(height: 130)

                ForEach(summary.slices) { slice in
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: slice.colour)).frame(width: 8, height: 8)
                        Text(slice.name).font(.caption).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(money(slice.total)).font(.caption.weight(.semibold)).monospacedDigit()
                    }
                }
            }
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
#endif

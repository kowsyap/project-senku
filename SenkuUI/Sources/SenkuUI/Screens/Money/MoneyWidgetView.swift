#if !os(watchOS)
import SwiftUI
import Charts
import SenkuCore

/// Spending or income on the Home Screen.
///
/// Small: a donut with the total in its middle — this month for expenses, all
/// time for income. Medium: that donut beside the last six months as bars.
public struct MoneyWidgetView: View {
    private let kind: MoneyStore.Kind
    private let entries: [MoneyEntry]
    private let isMedium: Bool
    private let now: YearMonth
    private let isInstalled: Bool

    public init(
        kind: MoneyStore.Kind,
        entries: [MoneyEntry],
        isMedium: Bool,
        isInstalled: Bool = true,
        now: YearMonth = .current()
    ) {
        self.kind = kind
        self.isInstalled = isInstalled
        self.entries = entries
        self.isMedium = isMedium
        self.now = now
    }

    private var grouping: MoneyReport.Grouping { kind == .expenses ? .category : .name }
    private var earliest: YearMonth? { entries.map(\.month).min() }

    private var allTime: MoneyReport {
        MoneyReport(entries, range: MoneyPeriod.all.range(now: now, earliest: earliest), grouping: grouping)
    }

    private var thisMonth: MoneyReport {
        MoneyReport(entries, range: now...now, grouping: grouping)
    }

    /// Expenses show this month, where a budget is spent; income all time.
    private var donutReport: MoneyReport { kind == .expenses ? thisMonth : allTime }
    private var donutLabel: String {
        kind == .expenses ? now.firstDay().formatted(.dateTime.month(.wide)) : "All time"
    }

    private var lastSix: MoneyReport {
        MoneyReport(entries, range: MoneyPeriod.months(6).range(now: now, earliest: earliest), grouping: grouping)
    }

    private var title: String { kind == .expenses ? "Expenses" : "Income" }
    private var symbol: String { kind == .expenses ? "creditcard.fill" : "banknote.fill" }
    private var accent: Color { kind == .expenses ? MoneyStyle.series[1] : MoneyStyle.series[2] }

    public var body: some View {
        if !isInstalled {
            notAdded
        } else if entries.isEmpty {
            empty
        } else if isMedium {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    donut(donutReport)
                }
                months(lastSix)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                header
                donut(allTime)
            }
        }
    }

    private var header: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(accent)
            .lineLimit(1)
    }

    private func donut(_ report: MoneyReport) -> some View {
        let groups = report.topGroups(6)
        let colors = MoneyStyle.colors(for: groups.map(\.key))
        return ZStack {
            // Nothing spent yet this month: an empty ring, not a blank.
            if groups.isEmpty {
                Circle()
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 12)
                    .padding(6)
            }
            Chart(groups) { group in
                SectorMark(
                    angle: .value("Total", group.total),
                    innerRadius: .ratio(0.64),
                    angularInset: 1.5
                )
                .cornerRadius(2)
                .foregroundStyle(colors[group.key] ?? MoneyStyle.other)
            }
            .chartLegend(.hidden)
        }
        .overlay {
            VStack(spacing: 0) {
                Text(Self.short(report.total))
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(donutLabel)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(MoneyStyle.money(report.total)) \(donutLabel)")
    }

    private func months(_ report: MoneyReport) -> some View {
        let points = report.monthly
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Last 6 months")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Self.short(report.total))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
            }
            Chart(points, id: \.month) { point in
                BarMark(
                    x: .value("Month", point.month.firstDay(), unit: .month),
                    y: .value("Total", point.total),
                    width: .ratio(0.62)
                )
                .cornerRadius(3)
                .foregroundStyle(point.month == now ? accent : accent.opacity(0.55))
            }
            // Every month shown, so a month with nothing reads as a gap.
            .chartXScale(domain: report.range.lowerBound.firstDay()...report.range.upperBound.adding(1).firstDay())
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                        .font(.system(size: 9))
                }
            }
            .chartYAxis(.hidden)
        }
    }

    /// The extra is out.
    private var notAdded: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer()
            Text("No \(title)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer()
            Text(kind == .expenses ? "No expenses yet" : "No income yet")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "$1.2K", so a total fits in a small donut's middle.
    static func short(_ amount: Double) -> String {
        let code = Locale.current.currency?.identifier ?? "USD"
        if #available(iOS 18.0, macOS 15.0, *) {
            return amount.formatted(.currency(code: code).notation(.compactName).precision(.significantDigits(1...3)))
        }
        return MoneyStyle.money(amount)
    }
}
#endif

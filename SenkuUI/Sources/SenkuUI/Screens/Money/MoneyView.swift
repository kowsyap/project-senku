#if !os(watchOS)
import SwiftUI
import Charts
import SenkuCore

/// Expenses, or income: a dashboard for a chosen stretch of months, then the
/// entries month by month.
struct MoneyView: View {
    let store: MoneyStore
    /// The other one — income on the expenses screen and the other way round
    /// — when it is added, for money in against money out.
    let counterpart: MoneyStore?

    @State private var period: MoneyPeriod
    @State private var isChoosingCustom = false
    @State private var isSettingLimits = false
    @State private var customFrom = YearMonth.current().adding(-5)
    @State private var customTo = YearMonth.current()
    @State private var focus: String?
    /// 0 to 1: the charts sweep and grow in from nothing each time the
    /// screen opens or the period changes.
    @State private var grown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var listMonth = YearMonth.current()
    @State private var page: Page = .dashboard
    /// Which page of rows each table is on; see `pageSize`.
    @State private var inOutPage = 0

    enum Page: Hashable { case dashboard, list }
    @State private var editing: Editing?
    #if os(iOS)
    @State private var exported: ExportedReport?
    #endif

    private struct Editing: Identifiable {
        let entry: MoneyEntry?
        var id: UUID { entry?.id ?? Self.newID }
        static let newID = UUID()
    }

    /// Six months, except in a debug build asked for another, which is how
    /// screenshots of a longer stretch are taken:
    ///
    ///     SIMCTL_CHILD_SENKU_MONEY_PERIOD=12 xcrun simctl launch <device> pk.Senku
    private static var openingPeriod: MoneyPeriod {
        #if DEBUG
        if let asked = ProcessInfo.processInfo.environment["SENKU_MONEY_PERIOD"] {
            if asked == "all" { return .all }
            if let months = Int(asked) { return .months(months) }
        }
        #endif
        return .months(6)
    }

    private var kind: MoneyStore.Kind { store.kind }
    private var now: YearMonth { .current() }

    private var range: ClosedRange<YearMonth> {
        period.range(now: now, earliest: store.earliest)
    }

    private var report: MoneyReport {
        MoneyReport(store.entries, range: range, grouping: store.grouping, only: focus)
    }

    /// Unfiltered, for the donut and the tables, which are where a focus is chosen.
    private var whole: MoneyReport {
        MoneyReport(store.entries, range: range, grouping: store.grouping)
    }

    init(store: MoneyStore, counterpart: MoneyStore?, period: MoneyPeriod? = nil) {
        self.store = store
        self.counterpart = counterpart
        _period = State(initialValue: period ?? Self.openingPeriod)
    }

    var body: some View {
        ScrollView {
            content
        }
        .pageBackground()
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .primaryAction) {
                Button(action: export) {
                    StackedActionLabel("Export", symbol: "square.and.arrow.up")
                }
                .disabled(store.entries.isEmpty)
            }
            #endif
            if kind == .expenses {
                ToolbarItem(placement: .primaryAction) {
                    Button { isSettingLimits = true } label: {
                        StackedActionLabel("Limits") { LimitsIcon() }
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { editing = Editing(entry: nil) } label: {
                    StackedActionLabel("Log", symbol: "plus")
                }
            }
        }
        .sheet(item: $editing) { editing in
            MoneyEditor(store: store, entry: editing.entry, month: editing.entry?.month ?? listMonth) {
                self.editing = nil
            }
        }
        .sheet(isPresented: $isChoosingCustom) { customSheet }
        .sheet(isPresented: $isSettingLimits) {
            LimitsEditor(store: store) { isSettingLimits = false }
        }
        #if os(iOS)
        .sheet(item: $exported) { ShareSheet(urls: $0.urls) }
        #endif
        .senkuBottomBarInset()
    }

    var content: some View {
            VStack(spacing: Senku.Metrics.stackSpacing) {
                if store.entries.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing yet", systemImage: kind == .expenses ? "creditcard" : "dollarsign.bank.building")
                    } actions: {
                        Button("Add \(kind == .expenses ? "a spend" : "income")") { editing = Editing(entry: nil) }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 40)
                } else {
                    Picker("View", selection: $page) {
                        Text("Dashboard").tag(Page.dashboard)
                        Text(kind == .expenses ? "Spends" : "Earnings").tag(Page.list)
                    }
                    .pickerStyle(.segmented)

                    switch page {
                    case .dashboard: dashboard
                    case .list: monthList
                    }
                }
            }
            .padding()
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Dashboard

    @ViewBuilder
    private var dashboard: some View {
        // This month, whatever stretch the charts below show.
        if kind == .expenses, !store.limits.isEmpty {
            LimitsCard(statuses: store.limitStatuses(), grown: grown)
        }

        periodPicker

        if let focus {
            HStack {
                Text("Only \(focus)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Show all") { self.focus = nil }
                    .font(.subheadline)
            }
            .padding(.horizontal, 4)
        }

        figures
            .onAppear(perform: grow)
            .onChange(of: range) { grow() }
            .onChange(of: focus) { grow() }

        if whole.total > 0 {
            if focus == nil { donutCard }
            if report.monthCount > 1 { monthlyCard }
            if kind == .expenses { namesCard }
            if focus == nil { groupTable }
        }

        if let counterpart, !counterpart.entries.isEmpty,
           MoneyReport(counterpart.entries, range: range, grouping: counterpart.grouping).total + whole.total > 0 {
            inOutCard(counterpart)
        }
    }

    private var periodChoices: [(String, MoneyPeriod)] {
        [("6 months", .months(6)),
         ("This year", .thisYear), ("12 months", .months(12)), ("All", .all)]
    }

    private var periodPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(periodChoices, id: \.0) { title, choice in
                    chip(title, isOn: period == choice) { period = choice }
                }
                chip(customTitle ?? "Custom…", isOn: customTitle != nil) { isChoosingCustom = true }
            }
            .padding(.horizontal, 2)
        }
    }

    private var customTitle: String? {
        guard case .custom(let a, let b) = period else { return nil }
        let r = min(a, b)...max(a, b)
        return r.lowerBound == r.upperBound
            ? MoneyStyle.title(r.lowerBound)
            : "\(MoneyStyle.title(r.lowerBound)) – \(MoneyStyle.title(r.upperBound))"
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isOn ? .semibold : .regular))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(isOn ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12)))
                .foregroundStyle(isOn ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var customSheet: some View {
        NavigationStack {
            Form {
                MonthYearPicker(month: $customFrom, label: "From")
                MonthYearPicker(month: $customTo, label: "To")
            }
            .navigationTitle("Custom")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isChoosingCustom = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Show") {
                        period = .custom(customFrom, customTo)
                        isChoosingCustom = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var figures: some View {
        HStack(spacing: 10) {
            tile("Monthly average", counting: report.monthlyAverage)
            if let highest = report.highestMonth, report.monthCount > 1 {
                tile("Highest month", counting: highest.total, MoneyStyle.title(highest.month, long: true))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ label: String, _ value: String, _ detail: String? = nil) -> some View {
        tile(label, Text(value), detail)
    }

    /// A tile whose amount counts up from nothing as the charts grow in.
    private func tile(_ label: String, counting amount: Double, _ detail: String? = nil) -> some View {
        tile(label, CountingMoney(value: amount * grown).font((detail == nil ? Font.largeTitle : .title).weight(.bold)), detail)
    }

    private func tile(_ label: String, _ value: some View, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            // With no line beneath, the amount takes the room that line
            // leaves, centred in it, so the tile isn't half empty.
            if detail == nil { Spacer(minLength: 0) }
            value
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if detail == nil { Spacer(minLength: 0) }
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        // As tall as the tile beside it, whichever has a detail line.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: Senku.Metrics.cardCorner, style: .continuous)
                .fill(Senku.Surface.card)
        )
    }

    // MARK: Charts

    private var palette: [String: Color] {
        MoneyStyle.colors(for: whole.topGroups(7).map(\.key))
    }

    private var donutCard: some View {
        let groups = whole.topGroups(7)
        let colors = palette
        return Card(kind.groupTitle) {
            // The donut on the left, what its colours are on the right.
            HStack(alignment: .center, spacing: 14) {
                // Tilted back like a dish on a table, standing on darker copies
                // of itself for its side, and sweeping round from the top.
                ZStack {
                    ForEach((1...6).reversed(), id: \.self) { layer in
                        donut(groups, colors: colors)
                            .brightness(-0.28 - 0.02 * Double(layer))
                            .offset(y: CGFloat(layer) * 1.6)
                    }
                    // The face's top is see-through like the bars'; over the
                    // card's colour rather than the dark side, so it is as
                    // bright as they are.
                    donut(groups, colors: colors, fill: AnyShapeStyle(.background))
                    donut(groups, colors: colors, fill: AnyShapeStyle(Senku.Surface.card))
                    donut(groups, colors: colors, isFace: true)
                }
                // Swept round from the top by a mask, not by animating the
                // chart's numbers: Charts can stop the app when its values
                // pass through nothing mid-animation.
                .mask {
                    Circle()
                        .trim(from: 0, to: min(1, max(0, grown)))
                        .stroke(lineWidth: 220)
                        .rotationEffect(.degrees(-90))
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.18), radius: 10, y: 10)
                .rotation3DEffect(.degrees(28), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .frame(width: 150, height: 150)
                .overlay {
                    VStack(spacing: 0) {
                        CountingMoney(value: whole.total * grown)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: 88)
                        Text(kind.totalLabel.lowercased())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(groups.map { "\($0.key) \(Int(($0.share * 100).rounded())) percent" }.joined(separator: ", "))

                VStack(spacing: 4) {
                    ForEach(groups) { group in
                        Button {
                            if group.key != MoneyReport.other { focus = group.key }
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(colors[group.key] ?? MoneyStyle.other)
                                    .frame(width: 7, height: 7)
                                Text(group.key)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 4)
                                Text("\(MoneyStyle.share(group.share))%")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                Text(MoneyStyle.compact(group.total))
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .frame(minWidth: 42, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(group.key == MoneyReport.other)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// One copy of the donut; the face gets a sheen down each slice.
    /// `fill`, when given, paints every slice the same: the backing that
    /// keeps the see-through top of the face off the dark side beneath.
    private func donut(_ groups: [MoneyReport.Group], colors: [String: Color], isFace: Bool = false, fill: AnyShapeStyle? = nil) -> some View {
        Chart {
            ForEach(groups) { group in
                let colour = colors[group.key] ?? MoneyStyle.other
                SectorMark(
                    angle: .value("Total", group.total),
                    innerRadius: .ratio(0.62),
                    angularInset: 1.5
                )
                .cornerRadius(4)
                .foregroundStyle(
                    fill ?? (isFace
                        ? AnyShapeStyle(LinearGradient(colors: [colour.opacity(0.75), colour], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(colour))
                )
            }
        }
        .chartLegend(.hidden)
        // Swept by the card's mask, never animated inside (see the bars).
        .transaction { $0.animation = nil }
    }

    /// Sweeps and grows the charts in from nothing.
    private func grow() {
        guard !reduceMotion else { grown = 1; return }
        grown = 0
        withAnimation(.spring(duration: 1.1, bounce: 0.15).delay(0.1)) { grown = 1 }
    }

    /// A chart's key beside it, small: a dot and a name, tapping one to see
    /// only it.
    private func legendList(_ groups: [MoneyReport.Group], colors: [String: Color]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(groups) { group in
                Button {
                    if group.key != MoneyReport.other { focus = group.key }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(colors[group.key] ?? MoneyStyle.other)
                            .frame(width: 7, height: 7)
                        Text(group.key)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(.primary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(group.key == MoneyReport.other)
            }
        }
    }

    /// Bars grow up from the axis by uncovering the plot from the bottom,
    /// leaving the chart's own numbers alone (see the donut's mask).
    private static func rising(_ grown: Double) -> some View {
        Rectangle().scaleEffect(x: 1, y: min(1, max(0, grown)), anchor: .bottom)
    }

    /// A bar's fill: lit from above, deepening toward the axis.
    private static func barFill(_ colour: Color) -> LinearGradient {
        LinearGradient(colors: [colour.opacity(0.7), colour], startPoint: .top, endPoint: .bottom)
    }

    @State private var selectedDate: Date?

    /// Each month's total, split by category (or source) unless one is
    /// chosen — one chart, since the split bars add up to the same totals.
    private var monthlyCard: some View {
        let points = report.monthly
        let average = report.monthlyAverage
        let split = focus == nil && whole.groups.count > 1
        // At most six in the key: five and Other when there are more.
        let named = whole.groups.count > 6 ? 5 : 6
        let stacked = whole.stacked(named)
        let legend = whole.topGroups(named)
        let keys = legend.map(\.key)
        let colors = palette
        let barColor = focus.flatMap { colors[$0] } ?? MoneyStyle.series[0]
        let selected = selectedDate.map { YearMonth($0) }
        let selectedPoint = selected.flatMap { month in points.first { $0.month == month } }
        return Card("Months") {
            HStack(alignment: .center, spacing: 14) {
                Chart {
                    if split {
                        ForEach(stacked, id: \.self) { point in
                            BarMark(
                                x: .value("Month", point.month.firstDay(), unit: .month),
                                y: .value("Total", point.total),
                                width: .ratio(0.7)
                            )
                            .foregroundStyle(by: .value(kind.groupLabel, point.key))
                            .opacity(selected == nil || selected == point.month ? 1 : 0.4)
                        }
                    } else {
                        ForEach(points, id: \.month) { point in
                            BarMark(
                                x: .value("Month", point.month.firstDay(), unit: .month),
                                y: .value("Total", point.total),
                                width: .ratio(0.7)
                            )
                            .cornerRadius(5)
                            .foregroundStyle(Self.barFill(barColor))
                            .opacity(selected == nil || selected == point.month ? 1 : 0.4)
                        }
                    }
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .chartForegroundStyleScale(domain: keys, range: keys.map { colors[$0] ?? MoneyStyle.other })
                .chartLegend(.hidden)
                // Every month in the period, so a gap reads as a gap.
                .chartXScale(domain: report.range.lowerBound.firstDay()...report.range.upperBound.adding(1).firstDay())
                .chartXSelection(value: $selectedDate)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month, count: max(1, points.count / 6))) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                    }
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                        AxisValueLabel {
                            if let amount = value.as(Double.self) { Text(Self.short(amount)) }
                        }
                    }
                }
                .chartYScale(domain: 0...max(points.map(\.total).max() ?? 0, 1))
                // Never animated inside: Charts stops the app when a change
                // lands mid-animation, as tapping periods quickly did. The
                // bars rise by the mask instead, outside it.
                .transaction { $0.animation = nil }
                .mask(Self.rising(grown))
                .shadow(color: .black.opacity(0.12), radius: 4, x: 2, y: 4)
                // The donut's height, so the two cards stand alike.
                .frame(height: 150)

                if split {
                    legendList(legend, colors: colors)
                        .frame(maxWidth: 130)
                }
            }

            if let selectedPoint {
                Text("\(MoneyStyle.title(selectedPoint.month, long: true)): \(MoneyStyle.whole(selectedPoint.total)) · \(selectedPoint.count) \(selectedPoint.count == 1 ? "entry" : "entries")")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
            }
        }
    }

    private var namesCard: some View {
        Card("Top Spends") {
            VStack(spacing: 4) {
                ForEach(report.names.prefix(5)) { name in
                    HStack(spacing: 6) {
                        Text(name.key)
                            .font(.caption)
                            .lineLimit(1)
                        Text("× \(name.count)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(MoneyStyle.whole(name.total))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    // MARK: Tables

    private var groupTable: some View {
        FoldingCard(kind == .expenses ? "Categories" : "Sources") {
            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(kind.groupLabel).frame(maxWidth: .infinity, alignment: .leading).gridColumnAlignment(.leading)
                    Text("Total")
                    Text("%")
                    Text("Per month")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                Divider().gridCellUnsizedAxes(.horizontal)

                ForEach(whole.groups) { group in
                    GridRow {
                        Button { focus = group.key } label: {
                            Text(group.key).lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .gridColumnAlignment(.leading)
                        Text(MoneyStyle.compact(group.total))
                        Text(MoneyStyle.share(group.share))
                        Text(MoneyStyle.whole(whole.monthlyTotal(of: group.key)))
                    }
                    .font(.footnote)
                    .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Paging

    /// Rows a table shows at once. Past that, it pages, newest first.
    static let pageSize = 6

    /// The rows on `page`, held to the last page when there are fewer rows
    /// than there were.
    static func slice<Row>(_ rows: [Row], page: Int) -> [Row] {
        let last = max(0, (rows.count - 1) / pageSize)
        let start = min(max(page, 0), last) * pageSize
        return Array(rows[start..<min(start + pageSize, rows.count)])
    }

    /// "‹  7–12 of 27  ›" under a table, only when it has more than a page.
    @ViewBuilder
    private func pager(count: Int, page: Binding<Int>) -> some View {
        if count > Self.pageSize {
            let last = (count - 1) / Self.pageSize
            let current = min(page.wrappedValue, last)
            let first = current * Self.pageSize + 1
            HStack {
                Button {
                    page.wrappedValue = current - 1
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 36, height: 28)
                        .contentShape(Rectangle())
                }
                .disabled(current == 0)
                .accessibilityLabel("Newer")

                Spacer()
                Text("\(first)–\(min(first + Self.pageSize - 1, count)) of \(count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()

                Button {
                    page.wrappedValue = current + 1
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 36, height: 28)
                        .contentShape(Rectangle())
                }
                .disabled(current == last)
                .accessibilityLabel("Older")
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.semibold))
            .animation(.snappy, value: current)
        }
    }

    // MARK: In and out

    private func inOutCard(_ other: MoneyStore) -> some View {
        let incomeStore = kind == .income ? store : other
        let spendStore = kind == .expenses ? store : other
        let months = YearMonth.span(range.lowerBound, range.upperBound)
        let income = MoneyReport(incomeStore.entries, range: range, grouping: .name).monthly
        let spent = MoneyReport(spendStore.entries, range: range, grouping: .category).monthly
        let rows = months.indices.map { (month: months[$0], income: income[$0].total, spent: spent[$0].total) }
        let inColor = MoneyStyle.series[0], outColor = MoneyStyle.series[1]
        let totalIn = rows.reduce(0) { $0 + $1.income }, totalOut = rows.reduce(0) { $0 + $1.spent }
        let listed = Array(rows.reversed().filter { $0.income > 0 || $0.spent > 0 })

        return FoldingCard("Money in and out") {
            HStack(spacing: 16) {
                legend("Income", inColor, totalIn)
                legend("Spent", outColor, totalOut)
                legend("Saved", nil, totalIn - totalOut)
            }

            if rows.count > 1 {
                Chart {
                    ForEach(rows, id: \.month) { row in
                        BarMark(x: .value("Month", row.month.firstDay(), unit: .month), y: .value("Amount", row.income))
                            .foregroundStyle(Self.barFill(inColor))
                            .position(by: .value("Kind", "Income"))
                            .cornerRadius(4)
                        BarMark(x: .value("Month", row.month.firstDay(), unit: .month), y: .value("Amount", row.spent))
                            .foregroundStyle(Self.barFill(outColor))
                            .position(by: .value("Kind", "Spent"))
                            .cornerRadius(4)
                    }
                }
                .chartLegend(.hidden)
                .chartYScale(domain: 0...max(rows.map { max($0.income, $0.spent) }.max() ?? 0, 1))
                // Never animated inside: Charts stops the app when a change
                // lands mid-animation, as tapping periods quickly did. The
                // bars rise by the mask instead, outside it.
                .transaction { $0.animation = nil }
                .mask(Self.rising(grown))
                .shadow(color: .black.opacity(0.12), radius: 4, x: 2, y: 4)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month, count: max(1, rows.count / 6))) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                    }
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                        AxisValueLabel {
                            if let amount = value.as(Double.self) { Text(Self.short(amount)) }
                        }
                    }
                }
                .frame(height: 200)
            }

            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Month").frame(maxWidth: .infinity, alignment: .leading).gridColumnAlignment(.leading)
                    Text("In")
                    Text("Out")
                    Text("Saved")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                Divider().gridCellUnsizedAxes(.horizontal)

                ForEach(Self.slice(listed, page: inOutPage), id: \.month) { row in
                    let saved = row.income - row.spent
                    GridRow {
                        Text(MoneyStyle.title(row.month)).gridColumnAlignment(.leading)
                        Text(MoneyStyle.compact(row.income))
                        Text(MoneyStyle.compact(row.spent))
                        Text(MoneyStyle.compact(saved))
                            .fontWeight(.semibold)
                            .foregroundStyle(saved < 0 ? Senku.Palette.warning : Color.primary)
                    }
                    .font(.footnote)
                    .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            pager(count: listed.count, page: $inOutPage)
        }
        .onChange(of: period) { inOutPage = 0 }
    }

    private func legend(_ title: String, _ color: Color?, _ amount: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if let color {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(MoneyStyle.whole(amount))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(amount < 0 ? Senku.Palette.warning : Color.primary)
        }
    }

    // MARK: - Month by month

    private var latestMonth: YearMonth { max(now, store.entries.first?.month ?? now) }

    private var listedMonths: [YearMonth] {
        Array(Set(store.entries.map(\.month) + [now])).sorted(by: >)
    }

    /// The month's total, against the month before.
    private func monthFigures(total: Double, count: Int) -> some View {
        let before = store.entries(in: listMonth.adding(-1)).reduce(0) { $0 + $1.total }
        let change = before > 0 ? (total - before) / before : nil
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile(kind.totalLabel, MoneyStyle.money(total), "\(count) \(count == 1 ? "entry" : "entries")")
            tile(
                MoneyStyle.title(listMonth.adding(-1)),
                MoneyStyle.money(before),
                change.map { "\(MoneyStyle.percent($0)) this month" } ?? "Nothing to compare"
            )
        }
    }

    private var monthList: some View {
        let entries = store.entries(in: listMonth)
        let total = entries.reduce(0) { $0 + $1.total }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { listMonth = listMonth.adding(-1) } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Previous month")

                Spacer()

                Menu {
                    ForEach(listedMonths) { month in
                        Button(MoneyStyle.title(month, long: true)) { listMonth = month }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(MoneyStyle.title(listMonth, long: true))
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button { listMonth = listMonth.adding(1) } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 36, height: 36)
                }
                .disabled(listMonth >= latestMonth)
                .accessibilityLabel("Next month")
            }

            monthFigures(total: total, count: entries.count)

            if entries.isEmpty {
                Text("Nothing in \(MoneyStyle.title(listMonth, long: true)).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        row(entry)
                        if entry.id != entries.last?.id {
                            Divider().padding(.leading, 46)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: Senku.Metrics.cardCorner, style: .continuous)
                        .fill(Senku.Surface.card)
                )
            }
        }
    }

    private func row(_ entry: MoneyEntry) -> some View {
        Button { editing = Editing(entry: entry) } label: {
            HStack(spacing: 12) {
                Image(systemName: kind == .expenses ? MoneyStyle.symbol(for: entry.category) : "dollarsign.bank.building")
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Text(detail(entry))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(MoneyStyle.money(entry.total))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editing = Editing(entry: entry) }
            Button("Delete", systemImage: "trash", role: .destructive) { store.delete(entry) }
        }
    }

    private func detail(_ entry: MoneyEntry) -> String {
        var parts: [String] = []
        if kind == .expenses { parts.append(entry.category) }
        if entry.amounts.count > 1 { parts.append("\(entry.amounts.count) amounts") }
        if !entry.note.isEmpty { parts.append(entry.note) }
        return parts.isEmpty ? MoneyStyle.title(entry.month) : parts.joined(separator: " · ")
    }

    // MARK: - Export

    #if os(iOS)
    /// What is on screen, as a CSV: the dashboard's period and the category
    /// or source picked on it, or the one month open in the list.
    private func export() {
        var filter = MoneyExport(
            from: page == .dashboard ? range.lowerBound : listMonth,
            to: page == .dashboard ? range.upperBound : listMonth
        )
        if page == .dashboard, let focus {
            filter.excluded = Set(MoneyExport.groups(store.entries, kind: kind)).subtracting([focus])
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(filter.fileName(store.entries, kind: kind))
        do {
            try filter.csv(store.entries, kind: kind).write(to: url, atomically: true, encoding: .utf8)
            exported = ExportedReport(urls: [url])
        } catch {}
    }
    #endif

    /// "$1.2k" on an axis, where a full amount would crowd it.
    private static func short(_ amount: Double) -> String {
        amount >= 1000 ? "\((amount / 1000).formatted(.number.precision(.fractionLength(0...1))))k" : "\(Int(amount))"
    }
}
/// An amount that counts to its value rather than jumping, whenever it
/// changes inside an animation. Eased, not sprung, so it never runs past
/// the real figure and back.
private struct CountingMoney: View {
    let value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Its own pace only when the amount changes: anything else moving
        // it, like a card folding above, keeps that animation's pace.
        Counter(value: value)
            .animation(reduceMotion ? nil : .easeOut(duration: 1.0).delay(0.1), value: value)
    }

    private struct Counter: View, @preconcurrency Animatable {
        var value: Double

        var animatableData: Double {
            get { value }
            set { value = newValue }
        }

        var body: some View {
            Text(MoneyStyle.whole(value))
                .monospacedDigit()
        }
    }
}

/// A card whose content folds away under its title. Open to begin with.
struct FoldingCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @State private var isOpen = true

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Card {
            Button {
                withAnimation(.snappy) { isOpen.toggle() }
            } label: {
                HStack {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isOpen ? "Open" : "Closed")

            if isOpen {
                content
            }
        }
    }
}
#endif

#if !os(watchOS)
import SwiftUI
import SenkuCore

/// What Siri adds after logging a spend that crossed a line.
enum LimitWarning {
    /// Said when this spend took its category, or else the whole month, to
    /// 80% of its limit or past it.
    static func spoken(before: [LimitStatus], after: [LimitStatus], category: String) -> String? {
        for key in [category as String?, nil] {
            guard let now = after.first(where: { $0.category == key }) else { continue }
            let was = before.first(where: { $0.category == key })?.level ?? .fine
            guard now.level > was else { continue }
            let subject = key ?? "This month"
            let code = Locale.current.currency?.identifier ?? "USD"
            if now.level == .over {
                let over = (-now.left).formatted(.currency(code: code).precision(.fractionLength(0...2)))
                return now.left == 0 ? "\(subject) has reached its limit." : "\(subject) is \(over) over its limit."
            }
            return "\(subject) is at \(Int((now.fraction * 100).rounded(.down)))% of its limit."
        }
        return nil
    }
}

/// A money sack held back by a raised hand: spending, stopped at a limit.
/// The sack carries your own currency's sign.
struct LimitsIcon: View {
    var body: some View {
        MoneySack()
            .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            .frame(width: 17, height: 20)
            .overlay {
                Image(systemName: Self.currencySymbol)
                    .font(.system(size: 7, weight: .heavy))
                    .offset(y: 4.5)
            }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 9, weight: .bold))
                    .offset(x: 10, y: 2)
            }
            .padding(.trailing, 9)
    }

    private static var currencySymbol: String {
        switch Locale.current.currency?.identifier {
        case "INR": "indianrupeesign"
        case "EUR": "eurosign"
        case "GBP": "sterlingsign"
        case "JPY", "CNY": "yensign"
        default: "dollarsign"
        }
    }
}

/// A drawstring money sack: round below, gathered and tied at the neck,
/// flaring open above the tie. SF Symbols has none.
private struct MoneySack: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        func pt(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
            CGPoint(x: r.minX + a * r.width, y: r.minY + b * r.height)
        }
        // The body, swelling out from the neck and round at the bottom.
        p.move(to: pt(0.40, 0.38))
        p.addCurve(to: pt(0.5, 1.0), control1: pt(-0.02, 0.55), control2: pt(0.0, 1.0))
        p.addCurve(to: pt(0.60, 0.38), control1: pt(1.0, 1.0), control2: pt(1.02, 0.55))
        // The gathered top above the tie.
        p.move(to: pt(0.42, 0.30))
        p.addCurve(to: pt(0.22, 0.04), control1: pt(0.36, 0.22), control2: pt(0.22, 0.14))
        p.addQuadCurve(to: pt(0.5, 0.10), control: pt(0.36, 0.0))
        p.addQuadCurve(to: pt(0.78, 0.04), control: pt(0.64, 0.0))
        p.addCurve(to: pt(0.58, 0.30), control1: pt(0.78, 0.14), control2: pt(0.64, 0.22))
        // The drawstring round the neck.
        p.move(to: pt(0.30, 0.34))
        p.addLine(to: pt(0.70, 0.34))
        return p
    }
}

/// This month against its limits: the whole month first, then the categories
/// closest to theirs.
struct LimitsCard: View {
    let statuses: [LimitStatus]
    /// 0 to 1, as the dashboard's charts grow in.
    let grown: Double
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        FoldingCard("Limits") {
            VStack(spacing: 14) {
                ForEach(statuses) { status in
                    row(status)
                }
            }
        }
        // The card itself warns: red once any limit is passed, yellow once
        // any is near, plain otherwise.
        .background(
            RoundedRectangle(cornerRadius: Senku.Metrics.cardCorner, style: .continuous)
                .fill(cardTint.opacity(colorScheme == .dark ? 0.07 : 0.12))
        )
    }

    private var cardTint: Color {
        switch statuses.map(\.level).max() ?? .fine {
        case .over: Senku.Palette.warning
        case .near: .yellow
        case .fine: .clear
        }
    }

    private func row(_ status: LimitStatus) -> some View {
        let tint = Self.tint(status.level)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if let category = status.category {
                    Label(category, systemImage: MoneyStyle.symbol(for: category))
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline)
                } else {
                    Label("Total", systemImage: "sum")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 8)
                Text(status.level == .over
                     ? "\(MoneyStyle.whole(-status.left)) over"
                     : "\(MoneyStyle.whole(status.left)) left")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(status.level == .fine ? Color.primary : tint)
            }

            bar(status, tint: tint)

            Text("\(MoneyStyle.whole(status.spent)) of \(MoneyStyle.whole(status.limit))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func bar(_ status: LimitStatus, tint: Color) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule()
                    .fill(tint.gradient)
                    .frame(width: proxy.size.width * min(1, status.fraction) * grown)
            }
        }
        .frame(height: 6)
    }

    static func tint(_ level: LimitStatus.Level) -> Color {
        switch level {
        case .fine: MoneyStyle.series[0]
        case .near: Senku.Palette.caution
        case .over: Senku.Palette.warning
        }
    }
}

/// Setting the limits: the whole month, then any category. Blank is none.
struct LimitsEditor: View {
    let store: MoneyStore
    let onDone: () -> Void

    @State private var overall: String
    @State private var byCategory: [String: String]
    /// The categories given a limit, in the order they were added.
    @State private var chosen: [String]

    /// Categories with a limit of their own, beside the total.
    static let categoryLimit = 3

    init(store: MoneyStore, onDone: @escaping () -> Void) {
        self.store = store
        self.onDone = onDone
        _overall = State(initialValue: store.limits.overall.map(Self.text) ?? "")
        _byCategory = State(initialValue: store.limits.byCategory.mapValues(Self.text))
        _chosen = State(initialValue: store.limits.byCategory.keys.sorted())
    }

    private var unchosen: [String] {
        store.categories.filter { !chosen.contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("Total", symbol: "sum", text: $overall)
                }
                Section("Categories") {
                    ForEach(chosen, id: \.self) { category in
                        HStack(spacing: 8) {
                            Button {
                                withAnimation { chosen.removeAll { $0 == category } }
                                byCategory[category] = nil
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(Senku.Palette.warning)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(category)")
                            field(category, symbol: MoneyStyle.symbol(for: category), text: binding(category))
                        }
                    }
                    if chosen.count < Self.categoryLimit {
                        Menu {
                            ForEach(unchosen, id: \.self) { category in
                                Button {
                                    withAnimation { chosen.append(category) }
                                } label: {
                                    Label(category, systemImage: MoneyStyle.symbol(for: category))
                                }
                            }
                        } label: {
                            Label("Add a category", systemImage: "plus.circle.fill")
                        }
                    }
                }
            }
            .navigationTitle("Limits")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDone)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
    }

    private func field(_ title: String, symbol: String, text: Binding<String>) -> some View {
        TapToEdit { focus in
            HStack(spacing: 12) {
                Label(title, systemImage: symbol)
                Spacer(minLength: 0)
                TextField("None", text: text)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .focused(focus)
                    .frame(minWidth: 60, maxWidth: 120)
                    .fieldBox(editing: focus.wrappedValue)
            }
        }
    }

    private func binding(_ category: String) -> Binding<String> {
        Binding(
            get: { byCategory[category] ?? "" },
            set: { byCategory[category] = $0 }
        )
    }

    private func save() {
        var limits = SpendLimits(overall: Self.number(overall))
        for category in chosen {
            if let amount = byCategory[category].flatMap(Self.number) { limits.byCategory[category] = amount }
        }
        store.setLimits(limits)
        onDone()
    }

    private static func text(_ amount: Double) -> String {
        amount.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    private static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return (try? Double(trimmed, format: .number)) ?? Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }
}
#endif

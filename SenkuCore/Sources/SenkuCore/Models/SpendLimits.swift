import Foundation

/// How much a month may spend: on the whole, by category, or both. The same
/// every month until changed.
public struct SpendLimits: Codable, Equatable, Sendable {
    /// The whole month's spending.
    public var overall: Double?
    /// By category name. A category left out has no limit.
    public var byCategory: [String: Double]

    public init(overall: Double? = nil, byCategory: [String: Double] = [:]) {
        self.overall = overall
        self.byCategory = byCategory
    }

    public var isEmpty: Bool { overall == nil && byCategory.isEmpty }

    /// Only positive amounts count as a limit.
    public func cleaned() -> SpendLimits {
        SpendLimits(
            overall: overall.flatMap { $0 > 0 ? $0 : nil },
            byCategory: byCategory.filter { $0.value > 0 }
        )
    }

    /// These limits, plus any from `other` that these lack: how a backup joins.
    public func joined(with other: SpendLimits) -> SpendLimits {
        SpendLimits(
            overall: overall ?? other.overall,
            byCategory: byCategory.merging(other.byCategory) { mine, _ in mine }
        )
    }
}

/// Where a month stands against one limit.
public struct LimitStatus: Identifiable, Equatable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case fine, near, over

        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    /// The category, or nil for the whole month.
    public let category: String?
    public let limit: Double
    public let spent: Double
    /// What the month is likely to end on; see `SpendForecast`.
    public let estimate: Double

    public var id: String { category ?? "" }
    public var fraction: Double { limit > 0 ? spent / limit : 0 }
    public var left: Double { limit - spent }

    /// Near from 80%, over from 100%.
    public var level: Level {
        if spent >= limit { return .over }
        if spent >= limit * LimitStatus.nearShare { return .near }
        return .fine
    }

    /// Not over yet, but heading there.
    public var isHeadingOver: Bool { level != .over && estimate > limit }

    public static let nearShare = 0.8

    public init(category: String?, limit: Double, spent: Double, estimate: Double) {
        self.category = category
        self.limit = limit
        self.spent = spent
        self.estimate = estimate
    }
}

/// What a month's spending is likely to end on.
///
/// Spends are filed by month, not by day, so a month's pace cannot be
/// measured. Instead each category is expected to reach at least its usual
/// month (the average of the three before), or what it has already spent if
/// that is more. Rent paid on the first then doesn't make the month look
/// huge, and a category already past its usual shows it.
public enum SpendForecast {
    /// The months averaged.
    public static let history = 3

    public static func estimate(_ entries: [MoneyEntry], category: String?, in month: YearMonth) -> Double {
        if let category {
            return estimate(of: entries.filter { $0.category == category }, in: month)
        }
        let categories = Set(entries.map(\.category))
        return categories.reduce(0) { sum, name in
            sum + estimate(of: entries.filter { $0.category == name }, in: month)
        }
    }

    private static func estimate(of entries: [MoneyEntry], in month: YearMonth) -> Double {
        let spent = total(entries, in: month)
        // Only months since the first spend at all count, so a category new
        // last month isn't averaged down by months before anything was kept.
        guard let first = entries.map(\.month).min(), first < month else { return spent }
        let counted = min(history, first.months(to: month))
        let past = (1...counted).reduce(0.0) { $0 + total(entries, in: month.adding(-$1)) }
        return max(spent, past / Double(counted))
    }

    static func total(_ entries: [MoneyEntry], in month: YearMonth) -> Double {
        entries.lazy.filter { $0.month == month }.reduce(0) { $0 + $1.total }
    }
}

extension SpendLimits {
    /// The month against every limit set: the whole month first, then the
    /// categories, closest to their limit first.
    public func statuses(_ entries: [MoneyEntry], in month: YearMonth) -> [LimitStatus] {
        var result: [LimitStatus] = []
        if let overall, overall > 0 {
            result.append(status(nil, limit: overall, entries, month))
        }
        let categories = byCategory.filter { $0.value > 0 }
            .map { status($0.key, limit: $0.value, entries, month) }
            .sorted { $0.fraction == $1.fraction ? ($0.category ?? "") < ($1.category ?? "") : $0.fraction > $1.fraction }
        return result + categories
    }

    /// One limit: the category's, or with nil the whole month's.
    public func status(of category: String?, _ entries: [MoneyEntry], in month: YearMonth) -> LimitStatus? {
        let limit = category.map { byCategory[$0] } ?? overall
        guard let limit, limit > 0 else { return nil }
        return status(category, limit: limit, entries, month)
    }

    private func status(_ category: String?, limit: Double, _ entries: [MoneyEntry], _ month: YearMonth) -> LimitStatus {
        let mine = category.map { name in entries.filter { $0.category == name } } ?? entries
        return LimitStatus(
            category: category,
            limit: limit,
            spent: SpendForecast.total(mine, in: month),
            estimate: SpendForecast.estimate(entries, category: category, in: month)
        )
    }
}

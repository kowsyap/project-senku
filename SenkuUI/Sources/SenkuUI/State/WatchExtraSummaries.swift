import Foundation
import SenkuCore

/// Dues, as the watch shows them: what is open, soonest first. Read-only on the
/// wrist — a due is ticked off on the phone, where its amount and its spend are.
public struct DuesSummary: Codable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable, Identifiable {
        public var id: UUID
        public var title: String
        public var due: Date
        public var amount: Double?

        public init(id: UUID, title: String, due: Date, amount: Double?) {
            self.id = id
            self.title = title
            self.due = due
            self.amount = amount
        }

        /// Whole days from `now` to the due day; negative when late.
        public func daysLeft(from now: Date = .now, calendar: Calendar = .current) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        }
    }

    public var items: [Item]
    public var currencyCode: String

    public init(items: [Item] = [], currencyCode: String = Locale.current.currency?.identifier ?? "USD") {
        self.items = items
        self.currencyCode = currencyCode
    }

    /// Every open due by its next date, soonest — or most overdue — first.
    public init(store: DueDateStore, limit: Int = 12) {
        let open = store.items.compactMap { item -> Item? in
            guard let due = item.nextOpen() else { return nil }
            return Item(id: item.id, title: item.title, due: due, amount: item.amount)
        }
        self.init(items: Array(open.sorted { $0.due < $1.due }.prefix(limit)))
    }
}

/// This month's spending, as the watch's donut: a total and its slices, each
/// with its colour already chosen, so the watch draws what the phone draws.
public struct SpendSummary: Codable, Hashable, Sendable {
    public struct Slice: Codable, Hashable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String
        public var total: Double
        /// 0xRRGGBB, the dark-mode step of the phone's colour for it.
        public var colour: UInt32

        public init(name: String, total: Double, colour: UInt32) {
            self.name = name
            self.total = total
            self.colour = colour
        }
    }

    public var month: YearMonth
    public var total: Double
    public var slices: [Slice]
    public var currencyCode: String

    public init(
        month: YearMonth = .current(),
        total: Double = 0,
        slices: [Slice] = [],
        currencyCode: String = Locale.current.currency?.identifier ?? "USD"
    ) {
        self.month = month
        self.total = total
        self.slices = slices
        self.currencyCode = currencyCode
    }

    /// Whether this is still the month it describes.
    public func isCurrent(_ now: Date = .now) -> Bool { month == YearMonth(now) }
}

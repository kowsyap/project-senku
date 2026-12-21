import Foundation
import Testing
@testable import SenkuCore

@Suite struct SpendLimitTests {
    private let now = YearMonth(year: 2026, month: 12)

    private func spend(_ month: YearMonth, _ category: String, _ amount: Double) -> MoneyEntry {
        MoneyEntry(month: month, name: category, category: category, amounts: [amount])
    }

    @Test func levels() {
        #expect(LimitStatus(category: nil, limit: 100, spent: 79, estimate: 79).level == .fine)
        #expect(LimitStatus(category: nil, limit: 100, spent: 80, estimate: 80).level == .near)
        #expect(LimitStatus(category: nil, limit: 100, spent: 100, estimate: 100).level == .over)
        #expect(LimitStatus(category: nil, limit: 100, spent: 50, estimate: 120).isHeadingOver)
        #expect(!LimitStatus(category: nil, limit: 100, spent: 130, estimate: 130).isHeadingOver)
    }

    @Test func estimateIsTheLargerOfSpentAndUsual() {
        let entries = [
            spend(now.adding(-3), "Food", 300),
            spend(now.adding(-2), "Food", 600),
            spend(now.adding(-1), "Food", 300),
            spend(now, "Food", 100),
        ]
        #expect(SpendForecast.estimate(entries, category: "Food", in: now) == 400)
        let over = entries + [spend(now, "Food", 500)]
        #expect(SpendForecast.estimate(over, category: "Food", in: now) == 600)
    }

    @Test func newCategoryIsNotAveragedDown() {
        // Kept only since last month: its one month is the usual.
        let entries = [spend(now.adding(-1), "Gym", 50)]
        #expect(SpendForecast.estimate(entries, category: "Gym", in: now) == 50)
        // Nothing before this month: what's spent is all there is.
        #expect(SpendForecast.estimate([spend(now, "Gym", 20)], category: "Gym", in: now) == 20)
    }

    @Test func wholeMonthAddsTheCategories() {
        let entries = [
            spend(now.adding(-1), "Rent", 1000),
            spend(now, "Rent", 1000),
            spend(now.adding(-1), "Food", 400),
            spend(now, "Food", 100),
        ]
        #expect(SpendForecast.estimate(entries, category: nil, in: now) == 1400)
    }

    @Test func statusesPutTheWholeMonthFirstThenClosest() {
        let limits = SpendLimits(overall: 2000, byCategory: ["Food": 200, "Fun": 100, "Off": 0])
        let entries = [spend(now, "Food", 100), spend(now, "Fun", 90), spend(now.adding(-1), "Fun", 500)]
        let statuses = limits.statuses(entries, in: now)
        #expect(statuses.map(\.category) == [nil, "Fun", "Food"])
        #expect(statuses[0].spent == 190)
        #expect(statuses[1].level == .near)
        #expect(limits.status(of: "Off", entries, in: now) == nil)
    }

    @Test func cleanedAndJoined() {
        let cleaned = SpendLimits(overall: 0, byCategory: ["A": 10, "B": -1]).cleaned()
        #expect(cleaned == SpendLimits(overall: nil, byCategory: ["A": 10]))
        let joined = SpendLimits(byCategory: ["A": 10]).joined(with: SpendLimits(overall: 50, byCategory: ["A": 99, "C": 5]))
        #expect(joined == SpendLimits(overall: 50, byCategory: ["A": 10, "C": 5]))
    }
}

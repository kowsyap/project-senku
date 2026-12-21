import Foundation
import Testing
@testable import SenkuUI
import SenkuCore

@MainActor
@Suite struct SpendLimitStoreTests {
    private func fresh() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }

    @Test func limitsAreKeptAndCleaned() {
        let defaults = fresh()
        MoneyStore(.expenses, defaults: defaults)
            .setLimits(SpendLimits(overall: 5000, byCategory: ["Transport": 800, "Rent": 0]))
        let reopened = MoneyStore(.expenses, defaults: defaults)
        #expect(reopened.limits == SpendLimits(overall: 5000, byCategory: ["Transport": 800]))
        #expect(MoneyStore(.income, defaults: defaults).limits.isEmpty)
    }

    @Test func removingACategoryOrEverythingDropsItsLimit() {
        let defaults = fresh()
        let store = MoneyStore(.expenses, defaults: defaults)
        store.addCategory("Pets")
        store.setLimits(SpendLimits(overall: 100, byCategory: ["Pets": 50, "Transport": 20]))
        store.removeCategory("Pets")
        #expect(MoneyStore(.expenses, defaults: defaults).limits.byCategory == ["Transport": 20])
        store.eraseAll()
        #expect(MoneyStore(.expenses, defaults: defaults).limits.isEmpty)
    }

    @Test func siriWarnsOnlyWhenALineIsCrossed() {
        func status(_ category: String?, _ spent: Double) -> LimitStatus {
            LimitStatus(category: category, limit: 100, spent: spent, estimate: spent)
        }
        let near = LimitWarning.spoken(
            before: [status("Transport", 70)], after: [status("Transport", 85)], category: "Transport")
        #expect(near == "Transport is at 85% of its limit.")
        let still = LimitWarning.spoken(
            before: [status("Transport", 82)], after: [status("Transport", 90)], category: "Transport")
        #expect(still == nil)
        let month = LimitWarning.spoken(
            before: [status(nil, 90)], after: [status(nil, 100)], category: "Food")
        #expect(month == "This month has reached its limit.")
    }
}

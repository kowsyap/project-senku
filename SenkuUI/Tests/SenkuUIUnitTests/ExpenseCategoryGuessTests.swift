import Foundation
import Testing
import SenkuCore
@testable import SenkuUI

/// The model's reply is only ever taken as one of the listed categories.
@Suite struct ExpenseCategoryGuessTests {
    let list = ExpenseCategory.defaults

    @Test func aPlainReplyMatchesWhateverItsCapitals() {
        #expect(ExpenseCategoryGuesser.match("groceries", in: list) == "Groceries")
        #expect(ExpenseCategoryGuesser.match(" \"Transport\". ", in: list) == "Transport")
    }

    @Test func aSentenceGivesTheLongestCategoryInIt() {
        #expect(ExpenseCategoryGuesser.match("That is Coffee & Snacks", in: list) == "Coffee & Snacks")
    }

    @Test func anythingOffTheListIsNoGuess() {
        #expect(ExpenseCategoryGuesser.match("Pets", in: list) == nil)
    }
}

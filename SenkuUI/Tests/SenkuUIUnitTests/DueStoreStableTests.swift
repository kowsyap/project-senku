import Testing
import Foundation
@testable import SenkuUI
import SenkuCore

/// Loading dues must not write them back: each write tells the watch, and
/// telling the watch loads them again.
@Suite struct DueStoreStableTests {
    @Test func loadingDoesNotRewrite() throws {
        let d = UserDefaults(suiteName: "zz.\(UUID())")!
        let store = DueDateStore(defaults: d)
        store.save(DueItem(title: "Rent", firstDue: .now, repeats: .months))
        let before = d.data(forKey: "senku.due.v1")
        for _ in 0..<5 { _ = DueDateStore(defaults: d) }
        #expect(d.data(forKey: "senku.due.v1") == before)
    }
}

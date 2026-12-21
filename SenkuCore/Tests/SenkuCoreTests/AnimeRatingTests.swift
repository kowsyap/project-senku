import Foundation
import Testing
@testable import SenkuCore

/// A personal score out of ten, and the word for it.
@Suite struct AnimeRatingTests {
    @Test func eachNumberHasItsWord() {
        #expect(AnimeRating.word(for: 1) == "Trash")
        #expect(AnimeRating.word(for: 6) == "Solid")
        #expect(AnimeRating.word(for: 10) == "Legendary")
    }

    @Test func aRatingStaysInsideOneToTen() {
        var entry = AnimeEntry(title: "Up", rating: 14)
        #expect(entry.rating == 10)
        entry.rating = 0
        #expect(entry.rating == 1)
        entry.rating = nil
        #expect(entry.rating == nil)
    }

    /// Lists saved before ratings existed have no "rating" key at all.
    @Test func anOldEntryReadsAsUnrated() throws {
        let entry = AnimeEntry(title: "Coco")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as! [String: Any]
        json.removeValue(forKey: "rating")
        let decoded = try JSONDecoder().decode(AnimeEntry.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.rating == nil)
    }

    @Test func sortingByRatingPutsTheBestFirstAndUnratedLast() {
        let list = [
            AnimeEntry(title: "B"), AnimeEntry(title: "A", rating: 7),
            AnimeEntry(title: "C", rating: 10), AnimeEntry(title: "D", rating: 7),
        ]
        #expect(AnimeSort.rating.sort(list).map(\.title) == ["C", "A", "D", "B"])
    }
}

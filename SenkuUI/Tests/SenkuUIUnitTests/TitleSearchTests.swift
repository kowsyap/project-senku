import Foundation
import Testing
import SenkuCore
@testable import SenkuUI

/// TMDB's answers, pinned to its documented shape so a change fails here.
@Suite struct TitleSearchTests {
    @Test func filmResultsComeBackInTheAppsTerms() throws {
        let data = Data(#"""
        {"page":1,"results":[
          {"id":438631,"title":"Dune","release_date":"2021-09-15","genre_ids":[878,12],
           "poster_path":"/d5.jpg","overview":" A noble family. "},
          {"id":2,"title":"","release_date":""}
        ]}
        """#.utf8)
        let matches = try TMDB.parse(data, isMovie: true)

        #expect(matches.count == 1)
        #expect(matches[0].title == "Dune")
        #expect(matches[0].isMovie)
        #expect(matches[0].year == 2021)
        #expect(matches[0].genres == ["Sci-Fi", "Adventure"])
        #expect(matches[0].posterURL?.absoluteString == "https://image.tmdb.org/t/p/w342/d5.jpg")
        #expect(matches[0].overview == "A noble family.")
    }

    @Test func showResultsUseNameAndFirstAirDate() throws {
        let data = Data(#"""
        {"results":[{"id":1399,"name":"Game of Thrones","first_air_date":"2011-04-17",
                     "genre_ids":[10765,18,10759],"poster_path":null}]}
        """#.utf8)
        let matches = try TMDB.parse(data, isMovie: false)

        #expect(matches[0].title == "Game of Thrones")
        #expect(!matches[0].isMovie)
        #expect(matches[0].year == 2011)
        #expect(matches[0].genres == ["Sci-Fi", "Fantasy", "Drama", "Action", "Adventure"])
        #expect(matches[0].posterURL == nil)
    }

    @Test func garbageIsUnreadable() {
        #expect(throws: TitleSearchError.unreadable) { try TMDB.parse(Data("nope".utf8), isMovie: true) }
    }

    /// Only title, genres, poster and description: never status or counts.
    @Test func fillingKeepsYourOwnFields() {
        var entry = AnimeEntry(title: "fri", status: .watched, totalEpisodes: 28, seasonCountOverride: 2, rating: 9)
        let match = TitleMatch(
            sourceID: 1, title: "Frieren", isMovie: false,
            genres: ["Adventure", "Drama", "Fantasy", "Animation", "Extra"],
            posterURL: URL(string: "https://x/y.jpg"), overview: "An elf mage."
        )
        match.fill(&entry)

        #expect(entry.title == "Frieren")
        #expect(entry.genres.count == 4)
        #expect(entry.imageURL == "https://x/y.jpg")
        #expect(entry.note == "An elf mage.")
        #expect(entry.status == .watched)
        #expect(entry.totalEpisodes == 28)
        #expect(entry.seasonCountOverride == 2)
        #expect(entry.rating == 9)
    }

    @Test func aWrittenNoteIsNotReplaced() {
        var entry = AnimeEntry(title: "", note: "rewatch with Sam")
        TitleMatch(sourceID: 1, title: "Dune", isMovie: true, genres: [], overview: "Spice.").fill(&entry)
        #expect(entry.note == "rewatch with Sam")
    }
}

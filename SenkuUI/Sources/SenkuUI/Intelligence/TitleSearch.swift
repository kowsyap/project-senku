#if !os(watchOS)
import Foundation
import Security
import SenkuCore

/// Title suggestions from TMDB while you type a watchlist title.
///
/// Only what you type in the title field leaves the phone, and only while the
/// switch is on and a key is saved. A pick fills the editor once; the list
/// itself never syncs anywhere.

/// One suggestion, already in the app's terms.
struct TitleMatch: Identifiable, Hashable, Sendable {
    let sourceID: Int
    var title: String
    var year: Int?
    var isMovie: Bool
    var genres: [String]
    var posterURL: URL?
    var overview: String?

    var id: Int { sourceID }

    /// Fills what TMDB knows and leaves the rest yours: status, rating,
    /// episode counts, collections, and notes you already wrote.
    func fill(_ entry: inout AnimeEntry) {
        entry.title = title
        entry.genres = Array(genres.prefix(4))
        if let posterURL { entry.imageURL = posterURL.absoluteString }
        if let overview, !overview.isEmpty,
           entry.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entry.note = overview
        }
    }
}

enum TitleSearchError: Error, Equatable {
    case badKey
    case rateLimited
    case offline
    case unreadable

    var message: String {
        switch self {
        case .badKey: "TMDB didn't accept your key."
        case .rateLimited: "Too many searches. Try again in a minute."
        case .offline: "Couldn't reach TMDB."
        case .unreadable: "TMDB search didn't work."
        }
    }
}

/// TMDB's genre names, tidied into the single words the gallery shelves use.
enum TitleGenres {
    static func normalized(_ names: [String]) -> [String] {
        var out: [String] = []
        for name in names {
            for part in name.components(separatedBy: " & ") {
                let tidy = part.trimmingCharacters(in: .whitespaces)
                let renamed = renames[tidy] ?? tidy
                if !renamed.isEmpty, !out.contains(renamed) { out.append(renamed) }
            }
        }
        return out
    }

    private static let renames = [
        "Science Fiction": "Sci-Fi",
        "TV Movie": "",
        "Soap": "Drama",
    ]

    /// TMDB sends results with genre numbers; this is its fixed list for
    /// films and TV together.
    static let tmdb: [Int: String] = [
        28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime",
        99: "Documentary", 18: "Drama", 10751: "Family", 14: "Fantasy", 36: "History",
        27: "Horror", 10402: "Music", 9648: "Mystery", 10749: "Romance",
        878: "Science Fiction", 10770: "TV Movie", 53: "Thriller", 10752: "War",
        37: "Western", 10759: "Action & Adventure", 10762: "Kids", 10763: "News",
        10764: "Reality", 10765: "Sci-Fi & Fantasy", 10766: "Soap", 10767: "Talk",
        10768: "War & Politics",
    ]
}

enum TMDB {
    private static let base = URL(string: "https://api.themoviedb.org/3/")!
    private static let images = "https://image.tmdb.org/t/p/w342"

    static let keyPage = URL(string: "https://www.themoviedb.org/settings/api")!

    /// Films or shows matching what is typed, best first.
    static func search(_ query: String, isMovie: Bool, key: String) async throws -> [TitleMatch] {
        var components = URLComponents(
            url: base.appending(path: isMovie ? "search/movie" : "search/tv"),
            resolvingAgainstBaseURL: false
        )!
        var items = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "include_adult", value: "false"),
        ]
        // Both kinds of TMDB key work: the long read token goes in a header,
        // the short API key in the address.
        let isToken = key.hasPrefix("eyJ")
        if !isToken { items.append(URLQueryItem(name: "api_key", value: key)) }
        components.queryItems = items

        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if isToken { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return try parse(try await send(request), isMovie: isMovie)
    }

    static func parse(_ data: Data, isMovie: Bool) throws -> [TitleMatch] {
        struct Page: Decodable { let results: [Item] }
        struct Item: Decodable {
            let id: Int
            let title: String?
            let name: String?
            let release_date: String?
            let first_air_date: String?
            let genre_ids: [Int]?
            let poster_path: String?
            let overview: String?
        }
        guard let page = try? JSONDecoder().decode(Page.self, from: data) else {
            throw TitleSearchError.unreadable
        }
        return page.results.compactMap { item in
            guard let title = item.title ?? item.name, !title.isEmpty else { return nil }
            let date = item.release_date ?? item.first_air_date
            return TitleMatch(
                sourceID: item.id,
                title: title,
                year: date.flatMap { $0.count >= 4 ? Int($0.prefix(4)) : nil },
                isMovie: isMovie,
                genres: TitleGenres.normalized((item.genre_ids ?? []).compactMap { TitleGenres.tmdb[$0] }),
                posterURL: item.poster_path.flatMap { URL(string: images + $0) },
                overview: item.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw TitleSearchError.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401: throw TitleSearchError.badKey
        case 429: throw TitleSearchError.rateLimited
        default: throw TitleSearchError.unreadable
        }
    }
}

/// The TMDB key, in the Keychain for the same reasons as the Gemini one: it is
/// a credential, not a log, and Senku's code is public so it cannot ship with one.
enum TMDBAccount {
    private static let service = "pk.Senku.tmdb"
    private static let account = "api-key"
    private static let enabledKey = "senku.tmdb.enabled"

    /// Whether suggestions are on. Separate from the key, so switching off
    /// keeps the key for later.
    static var isEnabled: Bool {
        get { SenkuStorage.shared.bool(forKey: enabledKey) }
        set { SenkuStorage.shared.set(newValue, forKey: enabledKey) }
    }

    /// The only question the editor asks: suggest titles, or not.
    static var isActive: Bool { isEnabled && key != nil }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static var key: String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard
            SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
            let data = item as? Data,
            let key = String(data: data, encoding: .utf8),
            !key.isEmpty
        else { return nil }
        return key
    }

    @discardableResult
    static func save(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return clear() }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(trimmed.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let update = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        var insert = base
        insert.merge(attributes) { current, _ in current }
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func clear() -> Bool {
        let status = SecItemDelete(base as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
#endif

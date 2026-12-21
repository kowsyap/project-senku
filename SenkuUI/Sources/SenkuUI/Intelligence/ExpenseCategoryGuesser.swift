#if !os(watchOS)
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Picks an expense's category from its name, on the device, with Apple
/// Intelligence — for a name that was typed rather than picked from the names
/// used before, which bring their own category.
///
/// Only ever one of the categories already on the list, so a guess never adds
/// a category of its own. No model, or an answer that is not on the list,
/// means no guess: the row stays at "Choose".
enum ExpenseCategoryGuesser {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    static func guess(_ name: String, from categories: [String]) async -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !categories.isEmpty else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            guard SystemLanguageModel.default.isAvailable else { return nil }
            let session = LanguageModelSession(instructions: """
                You file a personal expense under one category from a fixed list. \
                Reply with the category exactly as written in the list and nothing else. \
                If none fits, reply Miscellaneous if it is in the list.
                """)
            let prompt = """
                Categories: \(categories.joined(separator: "; "))
                Expense: \(name)
                """
            guard let reply = try? await session.respond(
                to: prompt,
                options: GenerationOptions(sampling: .greedy)
            ).content else { return nil }
            return match(reply, in: categories)
        }
        #endif
        return nil
    }

    /// The listed category the reply names, allowing for capitals, quotes and
    /// a trailing full stop.
    static func match(_ reply: String, in categories: [String]) -> String? {
        let cleaned = reply
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’.*"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = categories.first(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            return exact
        }
        // A reply wrapped in a sentence: the longest listed name inside it, so
        // "Coffee & Snacks" wins over "Snacks".
        return categories
            .filter { cleaned.localizedCaseInsensitiveContains($0) }
            .max { $0.count < $1.count }
    }
}
#endif

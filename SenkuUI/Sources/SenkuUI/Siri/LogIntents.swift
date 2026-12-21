import Foundation
import SenkuCore

#if os(iOS)
import AppIntents
import WidgetKit

/// Logging by voice, for the times both hands are busy.
///
/// The counterpart to `LogWaterIntent`, which the water widget already uses.
/// These exist because protein is the figure most often known without the rest
/// of the label — a shake, a tin of tuna — and saying "log forty grams of
/// protein" mid-set is faster than anything involving the screen.
///
/// ## Three things every write from an intent has to do
///
/// Add it, tell the widgets, tell the watch. The last is the one that is easy
/// to forget: nothing on the wrist knows about a figure typed here unless the
/// phone publishes it, and a watch quietly a meal behind is worse than a watch
/// that never showed food at all.

@available(iOS 17.0, *)
public struct LogProteinIntent: AppIntent {
    public static let title: LocalizedStringResource = "Log protein"
    public static let description = IntentDescription("Adds protein to today's total.")
    public static let openAppWhenRun = false

    /// Deliberately left unset by the empty initialiser.
    ///
    /// Assigning a default here is what made "log protein in Senku" silently
    /// record thirty grams: a parameter that already has a value is a question
    /// already answered, so nothing was asked and nothing was listened for.
    /// Unset, it is resolved — either from the number you said in the sentence,
    /// or by `requestValueDialog` asking for it.
    @Parameter(
        title: "Grams",
        controlStyle: .field,
        inclusiveRange: (1, 500),
        requestValueDialog: "How many grams of protein?"
    )
    public var grams: Double

    public init() {}
    public init(grams: Double) { self.grams = grams }

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        Trace.intent("logProtein: asked for \(grams) g")

        let store = IntakeStore()
        let before = store.entries.count
        guard store.addProtein(grams) else {
            Trace.intent("logProtein: refused \(grams)")
            return .result(dialog: "That is not an amount I can log.")
        }
        Trace.intent("logProtein: entries \(before) -> \(store.entries.count),"
            + " suite=\(SenkuStorage.isShared ? "group" : "standard")")

        Self.publish()

        guard let day = store.day(profile: ProfileStore().profile) else {
            return .result(dialog: "Logged.")
        }
        return .result(dialog: IntentDialog(stringLiteral: "Logged. " + SpokenSummary.protein(day)))
    }
}

@available(iOS 17.0, *)
public struct LogCaloriesIntent: AppIntent {
    public static let title: LocalizedStringResource = "Log calories"
    public static let description = IntentDescription("Adds calories to today's total.")
    public static let openAppWhenRun = false

    @Parameter(
        title: "Calories",
        controlStyle: .field,
        inclusiveRange: (1, 5000),
        requestValueDialog: "How many calories?"
    )
    public var calories: Double

    public init() {}
    public init(calories: Double) { self.calories = calories }

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        Trace.intent("logCalories: asked for \(calories)")

        let store = IntakeStore()
        let before = store.entries.count
        guard store.addCalories(calories) else {
            Trace.intent("logCalories: refused \(calories)")
            return .result(dialog: "That is not an amount I can log.")
        }
        Trace.intent("logCalories: entries \(before) -> \(store.entries.count),"
            + " suite=\(SenkuStorage.isShared ? "group" : "standard")")

        Self.publish()

        guard let day = store.day(profile: ProfileStore().profile) else {
            return .result(dialog: "Logged.")
        }
        return .result(dialog: IntentDialog(stringLiteral: "Logged. " + SpokenSummary.intake(day)))
    }
}

/// A spend, by voice: what it was and how much. The category comes from an
/// earlier spend of the same name, else Apple Intelligence's guess, else
/// Miscellaneous — the same order the editor uses.
@available(iOS 17.0, *)
public struct LogSpendIntent: AppIntent {
    public static let title: LocalizedStringResource = "Log a spend"
    public static let description = IntentDescription("Adds a spend to this month's expenses.")
    public static let openAppWhenRun = false

    @Parameter(title: "Amount", controlStyle: .field, inclusiveRange: (0.01, 1_000_000),
               requestValueDialog: "How much did you spend?")
    public var amount: Double

    @Parameter(title: "Name", requestValueDialog: "What was it for?")
    public var name: String

    @Parameter(title: "Category")
    public var category: String?

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        guard ExtraStore.isInstalled(.expenses) else {
            return .result(dialog: "Add Expenses in Senku's More tab first.")
        }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard amount > 0, !label.isEmpty else {
            return .result(dialog: "That is not a spend I can log.")
        }

        let store = MoneyStore(.expenses)
        let chosen = await Self.category(for: label, asked: category, in: store)
        let before = store.limitStatuses()
        store.save(MoneyEntry(month: .current(), name: label, category: chosen, amounts: [amount]))
        let warning = LimitWarning.spoken(before: before, after: store.limitStatuses(), category: chosen)
        Self.publish()
        NotificationCenter.default.post(name: MoneyStore.changedOutside, object: nil)

        let code = Locale.current.currency?.identifier ?? "USD"
        let spoken = amount.formatted(.currency(code: code).precision(.fractionLength(0...2)))
        let logged = "Logged \(spoken) for \(label)\(chosen.isEmpty ? "" : " in \(chosen)")."
        return .result(dialog: IntentDialog(stringLiteral: warning.map { logged + " " + $0 } ?? logged))
    }

    @MainActor
    private static func category(for name: String, asked: String?, in store: MoneyStore) async -> String {
        let categories = store.categories
        if let asked = asked?.trimmingCharacters(in: .whitespacesAndNewlines), !asked.isEmpty {
            return categories.first { $0.caseInsensitiveCompare(asked) == .orderedSame } ?? asked
        }
        if let used = store.suggestions(for: name).first(where: {
            $0.name.caseInsensitiveCompare(name) == .orderedSame && !$0.category.isEmpty
        }) {
            return used.category
        }
        if ExpenseCategoryGuesser.isAvailable, let guess = await ExpenseCategoryGuesser.guess(name, from: categories) {
            return guess
        }
        return categories.contains("Miscellaneous") ? "Miscellaneous" : ""
    }
}

@available(iOS 17.0, *)
extension AppIntent {
    /// Everything that has to hear about a write made from outside the app.
    @MainActor
    static func publish() {
        WidgetCenter.shared.reloadAllTimelines()
        PhoneSync.publish()
    }
}
#endif

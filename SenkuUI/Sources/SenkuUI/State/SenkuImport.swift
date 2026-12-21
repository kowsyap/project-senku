import Foundation
import SenkuCore

/// A file that fills Senku in.
///
/// ## What this is for
///
/// Typing a year of weigh-ins on a phone is not a thing anyone will do, and
/// neither is retyping a set of lifts you already have in a spreadsheet. This
/// is the way in: one JSON file, handed to the app through the hidden long
/// press on the wordmark, carrying as much or as little as you have.
///
/// ## Every section is optional
///
/// A file with nothing but `profile` is valid. So is one with nothing but a
/// list of weigh-ins. That matters more than it looks: the sections here are
/// the ones that exist today, and the workout log, water and macros will each
/// add their own. A file written for today's app must keep working when they
/// do, and a file written for a later app must not be rejected wholesale by an
/// older one — which is why decoding ignores keys it does not recognise rather
/// than failing, and why the version is carried but not enforced.
///
/// ## Merge, not replace
///
/// Importing adds. It does not wipe what is there, because a file you meant as
/// "here is my old history" would otherwise silently delete the month you have
/// logged since. The one exception is `profile`, which is a single value and so
/// can only be replaced — and which the summary names before anything is
/// written.
///
/// ## Dates
///
/// ISO 8601: `"2026-03-14"` or `"2026-03-14T08:30:00Z"`. A bare day is read as
/// midnight local, which is the right reading for a weigh-in someone recorded
/// as "the 14th".
public struct SenkuImportDocument: Codable, Sendable {
    public var schemaVersion: Int?
    /// "metric" or "imperial" — what to display weights in, for a file that
    /// carries no profile. Without it an imperial user imports a hundred
    /// pounds-and-ounces records and sees every one of them in kilograms.
    public var unitSystem: UnitSystem?
    public var profile: ProfileStore.Profile?
    public var weighIns: [WeighInEntry]?
    public var records: [RecordEntry]?
    public var customExercises: [CustomExerciseEntry]?

    // The rest of the app's state, written by the exporter and read back on
    // import. These carry the app's own types verbatim rather than a
    // hand-written entry shape, because they exist to restore a device exactly
    // — a backup is not a place to be lossy — while the four above stay
    // hand-shaped so that a file written by a person stays easy to write.
    public var plan: TrainingPlan?
    public var workouts: [WorkoutSession]?
    public var cardioRecords: [CardioRecord]?
    public var cardioPlans: [CardioProtocol]?
    public var anime: [AnimeEntry]?
    public var dueDates: [DueItem]?
    /// The screens the watchlist is split into; each entry says which it is on.
    public var watchlistScreens: [WatchScreen]?
    /// Settings, copied as stored — see `SettingsBackup` for what and why.
    public var settings: SettingsBackup?
    public var water: [DrinkEntry]?
    public var intake: [MealEntry]?
    public var favourites: [FoodFavourite]?
    /// Spends, and the categories added beside the built-in ones.
    public var expenses: [MoneyEntry]?
    public var expenseCategories: [String]?
    public var expenseLimits: SpendLimits?
    public var income: [MoneyEntry]?

    /// A drink, as somebody would actually type it.
    ///
    /// `WaterEntry` itself is not the import shape: it carries a UUID and an
    /// exact timestamp, and demanding either of a file written by hand would
    /// mean nobody writes one. An id is generated where it is missing, the
    /// amount can be called `ml` or `millilitres`, and a drink with no date is
    /// one you are logging now.
    ///
    /// An export still writes all three fields, so a backup round-trips
    /// exactly — including the ids, which is what lets a re-import skip what is
    /// already there instead of doubling it.
    public struct DrinkEntry: Codable, Sendable {
        public var id: UUID?
        public var date: Date?
        public var ml: Double?
        public var millilitres: Double?
        public var containerID: UUID?

        public var amount: Double? { ml ?? millilitres }

        public init(
            id: UUID? = nil,
            date: Date? = nil,
            ml: Double? = nil,
            millilitres: Double? = nil,
            containerID: UUID? = nil
        ) {
            self.id = id
            self.date = date
            self.ml = ml
            self.millilitres = millilitres
            self.containerID = containerID
        }

        /// Nil where the amount is missing or out of range — a drink the app
        /// would refuse to log is a drink it refuses to import.
        public var entry: WaterEntry? {
            guard let amount else { return nil }
            return try? WaterEntry(
                id: id ?? UUID(),
                date: date ?? .now,
                millilitres: amount,
                containerID: containerID
            )
        }
    }

    /// A meal, as somebody would actually type it.
    ///
    /// Hand-shaped for the same reason as `DrinkEntry`: an id and a timestamp
    /// are generated where they are missing, so a day's eating can be written
    /// as four lines of grams. An export writes them, so a backup round-trips
    /// and re-importing it skips what is already there.
    public struct MealEntry: Codable, Sendable {
        public var id: UUID?
        public var date: Date?
        public var name: String?
        public var proteinG: Double?
        public var carbsG: Double?
        public var fatG: Double?
        public var fiberG: Double?
        public var calories: Double?

        public init(
            id: UUID? = nil,
            date: Date? = nil,
            name: String? = nil,
            proteinG: Double? = nil,
            carbsG: Double? = nil,
            fatG: Double? = nil,
            fiberG: Double? = nil,
            calories: Double? = nil
        ) {
            self.id = id
            self.date = date
            self.name = name
            self.proteinG = proteinG
            self.carbsG = carbsG
            self.fatG = fatG
            self.fiberG = fiberG
            self.calories = calories
        }

        public var entry: IntakeEntry? {
            try? IntakeEntry(
                id: id ?? UUID(),
                date: date ?? .now,
                name: name,
                proteinG: proteinG ?? 0,
                carbsG: carbsG ?? 0,
                fatG: fatG ?? 0,
                fiberG: fiberG,
                enteredCalories: calories
            )
        }
    }

    /// Weights may be given in either unit.
    ///
    /// The app stores kilograms, and a file written by hand is written in
    /// whatever the person weighs things in — so both are accepted and `lb`
    /// wins if somebody supplies both. Asking an imperial user to convert a
    /// hundred numbers before importing them is asking them not to import them.
    public struct WeighInEntry: Codable, Sendable {
        public var date: Date
        public var weightKG: Double?
        public var weightLB: Double?
        public var note: String?

        public var kilograms: Double? {
            if let weightLB { return Convert.kilograms(fromPounds: weightLB) }
            return weightKG
        }
    }

    public struct RecordEntry: Codable, Sendable {
        public var exerciseID: String
        public var weightKG: Double?
        public var weightLB: Double?
        public var reps: Int?
        /// A held exercise — a plank, a wall sit — measured in seconds.
        public var seconds: TimeInterval?
        public var date: Date

        public var kilograms: Double {
            if let weightLB { return Convert.kilograms(fromPounds: weightLB) }
            return weightKG ?? 0
        }
    }

    public struct CustomExerciseEntry: Codable, Sendable {
        public var name: String
        /// `barbell`, `dumbbell`, `kettlebell`, `machine`, `cable`, `bodyweight`.
        public var equipment: String
        /// Region ids from the catalogue, e.g. `chest.upper`.
        public var regionIDs: [String]
        /// Held rather than repeated. Optional so a backup written before the
        /// field existed still reads, as reps — which is what it was then.
        public var isTimed: Bool?
    }

    /// Everything on this device, for a backup that restores exactly.
    @MainActor
    public static func snapshot(
        profile: ProfileStore.Profile?,
        weights: WeightLogStore,
        records: RecordStore,
        library: ExerciseLibrary,
        plans: TrainingPlanStore,
        workouts: WorkoutStore,
        cardioRecords: CardioRecordStore,
        cardioPlans: CardioProtocolStore,
        anime: AnimeStore,
        water: WaterStore,
        intake: IntakeStore,
        dueDates: DueDateStore? = nil,
        expenses: MoneyStore? = nil,
        income: MoneyStore? = nil,
        settingsFrom: UserDefaults? = nil
    ) -> SenkuImportDocument {
        var document = SenkuImportDocument()
        document.schemaVersion = 1
        document.unitSystem = profile?.unitSystem ?? UnitPreference.current
        document.profile = profile

        document.weighIns = weights.weighIns.map {
            WeighInEntry(date: $0.date, weightKG: $0.weightKG, note: $0.note)
        }
        document.records = records.records.map {
            RecordEntry(
                exerciseID: $0.exerciseID,
                weightKG: $0.weightKG,
                reps: $0.reps,
                seconds: $0.seconds,
                date: $0.date
            )
        }
        document.customExercises = library.custom.map { exercise in
            CustomExerciseEntry(
                name: exercise.name,
                equipment: exercise.equipment.rawValue,
                regionIDs: Array(exercise.contributions.keys),
                isTimed: exercise.isTimed ? true : nil
            )
        }

        document.plan = plans.plan
        // The live session too: a backup taken mid-workout should restore
        // mid-workout, which is exactly when someone reaches for one.
        document.workouts = workouts.history + [workouts.live].compactMap { $0 }
        document.cardioRecords = cardioRecords.records
        document.cardioPlans = cardioPlans.protocols
        document.anime = anime.entries
        document.dueDates = dueDates?.items
        document.expenses = expenses?.entries
        document.expenseCategories = expenses.flatMap { $0.customCategories.isEmpty ? nil : $0.customCategories }
        document.expenseLimits = expenses.flatMap { $0.limits.isEmpty ? nil : $0.limits }
        document.income = income?.entries
        document.watchlistScreens = anime.screens.isEmpty ? nil : anime.screens
        document.settings = settingsFrom.map { SettingsBackup.capture(from: $0) }
        document.water = water.entries.map {
            DrinkEntry(id: $0.id, date: $0.date, millilitres: $0.millilitres, containerID: $0.containerID)
        }
        document.intake = intake.entries.map {
            MealEntry(
                id: $0.id,
                date: $0.date,
                name: $0.name,
                proteinG: $0.proteinG,
                carbsG: $0.carbsG,
                fatG: $0.fatG,
                fiberG: $0.fiberG,
                calories: $0.enteredCalories
            )
        }
        document.favourites = intake.favourites

        return document
    }

    /// Writes the file, in the shape ``decode(_:)`` reads.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try container.encode(formatter.string(from: date))
        }
        return try encoder.encode(self)
    }

    /// Reads a file.
    ///
    /// The date strategy accepts a plain day as well as a full timestamp,
    /// because a file written by hand will have days in it and a file written
    /// by an export will have timestamps, and refusing either would make the
    /// format a chore to produce.
    public static func decode(_ data: Data) throws -> SenkuImportDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = ImportDates.timestamp(text) { return date }
            if let date = ImportDates.day(text) { return date }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Not a date: \(text)")
            )
        }
        return try decoder.decode(SenkuImportDocument.self, from: data)
    }
}

/// Built per call rather than cached in a global.
///
/// `ISO8601DateFormatter` is not `Sendable`, and a shared instance would be a
/// data race the compiler is right to refuse. Importing a file is a once-in-a
/// while action measured in milliseconds; the formatter is not worth a lock.
private enum ImportDates {
    static func timestamp(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }

        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    static func day(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .iso8601)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)
    }
}

/// What an import did, in the words the confirmation shows.
///
/// Counted per section and per outcome rather than as one total, because
/// "added 40" and "skipped 40 you already had" are the same file and very
/// different news.
public struct ImportSummary: Sendable {
    public var profileReplaced = false
    public var weighInsAdded = 0
    public var weighInsSkipped = 0
    public var recordsAdded = 0
    public var recordsSkipped = 0
    public var exercisesAdded = 0
    public var exercisesSkipped = 0
    public var planReplaced = false
    public var workoutsAdded = 0
    public var workoutsSkipped = 0
    public var cardioAdded = 0
    public var cardioSkipped = 0
    public var animeAdded = 0
    public var animeSkipped = 0
    public var dueDatesAdded = 0
    public var settingsRestored = false
    public var dueDatesSkipped = 0
    public var waterAdded = 0
    public var waterSkipped = 0
    public var mealsAdded = 0
    public var mealsSkipped = 0
    public var expensesAdded = 0
    public var expensesSkipped = 0
    public var incomeAdded = 0
    public var incomeSkipped = 0
    /// Entries the app could not make sense of, named so they can be fixed.
    public var problems: [String] = []

    public var isEmpty: Bool {
        !profileReplaced && !planReplaced
            && weighInsAdded == 0 && recordsAdded == 0 && exercisesAdded == 0
            && workoutsAdded == 0 && cardioAdded == 0 && animeAdded == 0
            && dueDatesAdded == 0 && !settingsRestored
            && waterAdded == 0
            && mealsAdded == 0
            && expensesAdded == 0 && incomeAdded == 0
    }

    public var headline: String {
        if isEmpty && problems.isEmpty { return "Nothing new to add" }
        if isEmpty { return "Nothing was imported" }

        var parts: [String] = []
        if profileReplaced { parts.append("profile") }
        if weighInsAdded > 0 { parts.append("\(weighInsAdded) weigh-in\(weighInsAdded == 1 ? "" : "s")") }
        if recordsAdded > 0 { parts.append("\(recordsAdded) record\(recordsAdded == 1 ? "" : "s")") }
        if exercisesAdded > 0 { parts.append("\(exercisesAdded) exercise\(exercisesAdded == 1 ? "" : "s")") }
        if planReplaced { parts.append("your plan") }
        if workoutsAdded > 0 { parts.append("\(workoutsAdded) workout\(workoutsAdded == 1 ? "" : "s")") }
        if cardioAdded > 0 { parts.append("\(cardioAdded) cardio entr\(cardioAdded == 1 ? "y" : "ies")") }
        // The watchlist holds films and shows of every kind, not only anime.
        if animeAdded > 0 { parts.append("\(animeAdded) watchlist title\(animeAdded == 1 ? "" : "s")") }
        if settingsRestored { parts.append("your settings") }
        if dueDatesAdded > 0 { parts.append("\(dueDatesAdded) due\(dueDatesAdded == 1 ? "" : "s")") }
        if waterAdded > 0 { parts.append("\(waterAdded) drink\(waterAdded == 1 ? "" : "s")") }
        if mealsAdded > 0 { parts.append("\(mealsAdded) meal\(mealsAdded == 1 ? "" : "s")") }
        if expensesAdded > 0 { parts.append("\(expensesAdded) spend\(expensesAdded == 1 ? "" : "s")") }
        if incomeAdded > 0 { parts.append("\(incomeAdded) income entr\(incomeAdded == 1 ? "y" : "ies")") }
        return "Imported " + parts.formatted(.list(type: .and))
    }

    public var detail: String? {
        // What was already here is not mentioned: the headline says what
        // came in, and "Nothing new to add" says the rest.
        var lines: [String] = []
        if !problems.isEmpty {
            lines.append(problems.prefix(5).joined(separator: "\n"))
            if problems.count > 5 {
                lines.append("…and \(problems.count - 5) more.")
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

/// Applies a document to the stores.
///
/// One bad entry does not stop the file. A weigh-in of 4000 kg is a typo in one
/// line, not a reason to reject the other three hundred — it is skipped, named
/// in `problems`, and the rest goes in. That is the opposite of how the
/// catalogue is loaded, and deliberately so: the catalogue ships with the app
/// and a fault in it is a bug, while this file comes from outside and a fault
/// in it is Tuesday.
@MainActor
public enum SenkuImporter {
    public static func apply(
        _ document: SenkuImportDocument,
        profiles: ProfileStore,
        weights: WeightLogStore,
        records: RecordStore,
        library: ExerciseLibrary,
        plans: TrainingPlanStore,
        workouts: WorkoutStore,
        cardioRecords: CardioRecordStore,
        cardioPlans: CardioProtocolStore,
        anime: AnimeStore,
        water: WaterStore,
        intake: IntakeStore,
        dueDates: DueDateStore? = nil,
        expenses: MoneyStore? = nil,
        income: MoneyStore? = nil,
        settingsTo: UserDefaults? = nil
    ) -> ImportSummary {
        var summary = ImportSummary()

        if let unitSystem = document.unitSystem {
            UnitPreference.current = unitSystem
        }

        if let profile = document.profile {
            profiles.save(profile)
            summary.profileReplaced = true
        }

        for entry in document.weighIns ?? [] {
            guard let weightKG = entry.kilograms else {
                summary.problems.append("A weigh-in on \(entry.date.formatted(date: .abbreviated, time: .omitted)) has no weight.")
                continue
            }
            // Same day, same weight, already logged: the overlap you get when
            // you import a file twice, or import one that starts where the app
            // already has readings.
            let duplicate = weights.weighIns.contains {
                Calendar.logging.isDate($0.date, inSameDayAs: entry.date)
                    && abs($0.weightKG - weightKG) < 0.01
            }
            guard !duplicate else {
                summary.weighInsSkipped += 1
                continue
            }

            do {
                weights.add(
                    try WeighIn(
                        date: entry.date,
                        weightKG: weightKG,
                        source: .imported,
                        note: entry.note
                    )
                )
                summary.weighInsAdded += 1
            } catch {
                summary.problems.append("Weigh-in \(weightKG) kg: out of range.")
            }
        }

        importCustomExercises(document, into: library, summary: &summary)

        for entry in document.records ?? [] {
            // Against the library rather than the catalogue, so a record can
            // name a custom exercise defined earlier in the same file.
            guard library.exercise(entry.exerciseID) != nil else {
                summary.problems.append("No exercise called “\(entry.exerciseID)”.")
                continue
            }
            guard records.book.existingRecord(
                exerciseID: entry.exerciseID,
                weightKG: entry.kilograms,
                reps: entry.reps ?? 0,
                seconds: entry.seconds
            ) == nil else {
                summary.recordsSkipped += 1
                continue
            }

            do {
                records.add(
                    try PersonalRecord(
                        exerciseID: entry.exerciseID,
                        weightKG: entry.kilograms,
                        reps: entry.seconds == nil ? (entry.reps ?? 0) : 0,
                        seconds: entry.seconds,
                        date: entry.date,
                        source: .manual
                    )
                )
                summary.recordsAdded += 1
            } catch {
                summary.problems.append("\(entry.exerciseID): weight or reps out of range.")
            }
        }

        importPlan(document, library: library, plans: plans, summary: &summary)

        for session in document.workouts ?? [] {
            guard !workouts.contains(session.id) else {
                summary.workoutsSkipped += 1
                continue
            }
            workouts.restore(session)
            summary.workoutsAdded += 1
        }

        for record in document.cardioRecords ?? [] {
            guard !cardioRecords.records.contains(where: { $0.id == record.id }) else {
                summary.cardioSkipped += 1
                continue
            }
            cardioRecords.add(record)
            summary.cardioAdded += 1
        }

        for plan in document.cardioPlans ?? [] {
            guard cardioPlans.plan(for: plan.exerciseID) == nil else {
                summary.cardioSkipped += 1
                continue
            }
            cardioPlans.save(plan)
            summary.cardioAdded += 1
        }

        for series in document.anime ?? [] {
            guard anime.entry(series.id) == nil else {
                summary.animeSkipped += 1
                continue
            }
            anime.restore(series)
            summary.animeAdded += 1
        }

        for screen in document.watchlistScreens ?? [] {
            anime.restore(screen)
        }

        // Replaced, like the plan: a backup's settings are the settings of the
        // device it came from. The caller re-reads the stores that cache them.
        if let settingsTo, let settings = document.settings, settings.apply(to: settingsTo) {
            summary.settingsRestored = true
        }

        if let dueDates {
            for item in document.dueDates ?? [] {
                guard dueDates.item(item.id) == nil else {
                    summary.dueDatesSkipped += 1
                    continue
                }
                dueDates.restore(item)
                summary.dueDatesAdded += 1
            }
        }

        if let expenses {
            expenses.restoreCategories(document.expenseCategories ?? [])
            expenses.restoreLimits(document.expenseLimits)
            for entry in document.expenses ?? [] {
                if expenses.restore(entry) { summary.expensesAdded += 1 } else { summary.expensesSkipped += 1 }
            }
        }
        if let income {
            for entry in document.income ?? [] {
                if income.restore(entry) { summary.incomeAdded += 1 } else { summary.incomeSkipped += 1 }
            }
        }

        for drink in document.water ?? [] {
            guard let entry = drink.entry,
                  !water.entries.contains(where: { $0.id == entry.id })
            else {
                summary.waterSkipped += 1
                continue
            }
            water.restore(entry)
            summary.waterAdded += 1
        }

        for meal in document.intake ?? [] {
            guard let entry = meal.entry,
                  !entry.isEmpty,
                  !intake.entries.contains(where: { $0.id == entry.id })
            else {
                summary.mealsSkipped += 1
                continue
            }
            intake.restore(entry)
            summary.mealsAdded += 1
        }

        // Quick-adds are buttons rather than history, so they are merged by
        // name: importing a file twice must not leave two "Shake" buttons, and
        // a file from another device should not overwrite the count of how
        // often you have pressed yours.
        for favourite in document.favourites ?? [] {
            let existing = intake.favourites.contains {
                $0.id == favourite.id
                    || $0.name.localizedCaseInsensitiveCompare(favourite.name) == .orderedSame
            }
            if !existing { intake.save(favourite) }
        }

        return summary
    }

    /// Only the plan, and the custom exercises it may name — what "Import a
    /// plan" on the Week page brings in, whatever else the file carries.
    public static func applyPlan(
        _ document: SenkuImportDocument,
        library: ExerciseLibrary,
        plans: TrainingPlanStore
    ) -> ImportSummary {
        var summary = ImportSummary()
        importCustomExercises(document, into: library, summary: &summary)
        importPlan(document, library: library, plans: plans, summary: &summary)
        return summary
    }

    /// Before the plan, so the plan can name them.
    private static func importCustomExercises(
        _ document: SenkuImportDocument,
        into library: ExerciseLibrary,
        summary: inout ImportSummary
    ) {
        for entry in document.customExercises ?? [] {
            let regions = entry.regionIDs.compactMap { library.catalogue.region($0) }
            guard !regions.isEmpty else {
                summary.problems.append("“\(entry.name)”: no muscle in \(entry.regionIDs.joined(separator: ", ")).")
                continue
            }
            guard !library.all.contains(where: { $0.name.lowercased() == entry.name.lowercased() }) else {
                summary.exercisesSkipped += 1
                continue
            }
            guard let exercise = Exercise.custom(
                name: entry.name,
                equipment: Equipment(entry.equipment),
                regions: regions,
                isTimed: entry.isTimed ?? false
            ) else {
                summary.problems.append("“\(entry.name)”: could not be built.")
                continue
            }

            library.add(exercise)
            summary.exercisesAdded += 1
        }
    }

    private static func importPlan(
        _ document: SenkuImportDocument,
        library: ExerciseLibrary,
        plans: TrainingPlanStore,
        summary: inout ImportSummary
    ) {
        if let plan = document.plan, !plan.days.isEmpty {
            // Replaced, not merged. Two plans interleaved is not a plan, and a
            // file carrying one means "this is my week now" — whether the
            // exporter wrote it or a person did.
            let days = plan.days.map { resolve($0, in: library, problems: &summary.problems) }
            for day in plans.days { plans.delete(day) }
            for day in days { plans.add(day) }
            // The target travels with the plan. Copying the days alone put
            // every restore back on 3×10, whatever it had been set to.
            plans.setTarget(plan.target)
            summary.planReplaced = true
        }
    }

    /// A day as the app stores it, from a day as a file says it.
    ///
    /// An exported day comes back unchanged: its exercises are ids and its
    /// groups are the app's own. A day written by hand — or by a tool reading
    /// someone's spreadsheet — can name exercises the way people do, "Bench
    /// Press", "RDL", or a custom exercise added earlier in the same file, and
    /// groups as "Biceps" or "shoulders". What cannot be matched is named in
    /// `problems` and left out, rather than costing the rest of the day.
    ///
    /// Groups left out are taken from the exercises, in the order they come.
    static func resolve(
        _ day: SplitDay,
        in library: ExerciseLibrary,
        problems: inout [String]
    ) -> SplitDay {
        var exerciseIDs: [String] = []
        var targets: [String: RepTarget] = [:]
        for reference in day.exerciseIDs {
            switch library.exercise(named: reference) {
            case .found(let exercise):
                if !exerciseIDs.contains(exercise.id) { exerciseIDs.append(exercise.id) }
                // Written against the name the file used; kept against the id.
                if let target = day.targets[reference] { targets[exercise.id] = target }
            case .missing:
                problems.append("\(day.name): no exercise called “\(reference)”.")
            case .ambiguous(let names):
                problems.append("\(day.name): “\(reference)” could be \(names.joined(separator: " or ")).")
            }
        }

        var groups: [WorkoutGroup] = []
        for written in day.groups {
            guard let group = WorkoutGroup.named(written.rawValue, among: library.catalogue.workoutGroups) else {
                problems.append("\(day.name): no muscle group called “\(written.rawValue)”.")
                continue
            }
            if !groups.contains(group) { groups.append(group) }
        }
        if groups.isEmpty {
            for id in exerciseIDs {
                guard let group = library.exercise(id)?.workoutGroup, !groups.contains(group) else { continue }
                groups.append(group)
            }
        }

        return SplitDay(id: day.id, name: day.name, groups: groups, exerciseIDs: exerciseIDs, targets: targets)
    }
}

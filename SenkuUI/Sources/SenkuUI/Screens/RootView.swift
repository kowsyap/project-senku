#if !os(watchOS)
import SwiftUI
import SenkuCore
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

/// The app's entry screen.
///
/// Three tabs. "Me" is a profile that persists and improves over time, while
/// "Macro calculator" is for the friend who asks a question in the gym — no account,
/// no onboarding, nothing written down. The two audiences genuinely differ.
///
/// "Rest" sits alongside them rather than inside either, because it is the one
/// screen reached mid-set with a bar waiting: it has to be one tap from
/// anywhere, and it needs no profile to be useful.
///
/// ## Why a tab view and not a drawer
///
/// The destinations are a `sidebarAdaptable` `TabView`, which is the same
/// declaration rendered as a tab bar on iPhone and as a real sidebar on iPad
/// and Mac — and which lets the person using it reorder and pin what matters to
/// them as more sections arrive. A hand-built menu would trade the one-tap
/// guarantee above for a tap, a read and a second tap, and hide every new
/// feature behind a button until someone went looking for it.
public struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @State private var store: ProfileStore
    @State private var weightLog = WeightLogStore()
    @State private var plans = TrainingPlanStore()
    @State private var workouts = WorkoutStore()
    @State private var cardioPlans = CardioProtocolStore()
    @State private var cardioRecords = CardioRecordStore()
    @State private var anime = AnimeStore()
    @State private var dueDates = DueDateStore()
    @State private var expenses = MoneyStore(.expenses)
    @State private var income = MoneyStore(.income)
    @State private var water = WaterStore()
    @State private var intake = IntakeStore()
    @State private var records = RecordStore()
    @State private var library = ExerciseLibrary()
    /// Which of Dues and the watchlist are added — see ``Extra``.
    private let extras = ExtraStore.shared
    @State private var selection: Tab

    /// Reset when a profile is saved or cleared, so the calculator rebuilds its
    /// draft from the new state instead of holding a stale one.
    @State private var profileEditionID = UUID()

    /// The hidden importer, opened by a long press on the wordmark.
    @State private var isImporting = false
    @State private var importSummary: ImportSummary?
    @State private var importFailure: String?
    /// A plan file opened through the hidden importer, waiting on its preview.
    @State private var planPreview: PlanImportPreview?
    @State private var isShowingDataMenu = false
    @State private var isConfirmingReset = false
    @State private var isSettingUpProfile = false
    @State private var isConfirmingResetAgain = false
    /// Whether Delete saves a backup first. On each time the question is asked.
    @State private var backsUpBeforeReset = true
    /// The backup being saved before a reset; the reset follows once it is.
    @State private var resetBackup: ResetBackup?
    #if os(iOS)
    @State private var exportedReport: ExportedReport?
    @State private var isChoosingExport = false
    @State private var reportSelection = ReportSelection.load()
    #endif

    /// How much room the scrolling bar needs at the bottom of every page.
    @State private var tabBarHeight: CGFloat = 62

    /// Bumped by a hard reset, and used as the identity of the whole tree.
    ///
    /// ## Why replacing the stores was not enough
    ///
    /// Several screens take a store as an init parameter and keep it in
    /// `@State`. That is the right thing for a screen that owns its store —
    /// but `@State` captures its initial value *once*, when the view is first
    /// created, and ignores anything the parent passes afterwards. So a reset
    /// that built fresh stores up here left the records screen holding the old
    /// object, still full of the records that had just been deleted from disk.
    ///
    /// Changing this id makes SwiftUI treat the whole tree as a different view
    /// and build it again from scratch, which re-runs every one of those
    /// initialisers. It is a blunt instrument and exactly right for the one
    /// action in the app that means "forget everything".
    @State private var generation = UUID()

    /// When a day starts. Watched here because a change moves every day's
    /// totals: the stores re-read their day-stamped records, the screens are
    /// rebuilt, and the widgets redrawn.
    @AppStorage(DayBoundary.storageKey, store: SenkuStorage.shared) private var dayBoundary = 0

    /// Which three screens the bar is carrying, and what More is showing.
    @State private var layout = TabLayout()
    @State private var moreDestination: Tab?
    /// Settings, pushed from More. State rather than a plain link so that
    /// tapping More again can close it — and anything opened inside it, such as
    /// the navbar editor — the way it closes any other page opened from there.
    @State private var isShowingSettings = false

    public enum Tab: String, Hashable, Identifiable, Sendable, CaseIterable {
        case me
        case quickCalc
        case plates
        case rest
        case workout
        case weight
        case water
        case food
        case records
        case anime
        case dueDates
        case expenses
        case income
        case wardrobe
        /// Not a screen: the way to the screens the bar has no room for.
        case more

        public var id: String { rawValue }

        /// The colour the tab bar takes while this tab is showing.
        ///
        /// One accent for the whole app makes five destinations look like one
        /// place; a colour each gives the bar a second signal beside the icon,
        /// so you know where you are from the corner of your eye. Each is the
        /// colour that screen already uses — the rest timer's blue, the weight
        /// trend's blue-green, the PR headline's violet — rather than a palette
        /// invented for the bar.
        @MainActor
        var title: String {
            switch self {
            case .me: "Me"
            case .quickCalc: "Macro Calculator"
            case .plates: "Plate Calculator"
            case .rest: "Rest"
            case .workout: "Workout"
            case .weight: "Weight"
            case .water: "Water"
            case .food: "Food"
            case .records: "PRs"
            case .anime: "Watchlist"
            case .dueDates: "Dues"
            case .expenses: "Expenses"
            case .income: "Income"
            case .wardrobe: "Wardrobe"
            case .more: "More"
            }
        }

        /// An image from the package's assets, where a glyph will not do.
        /// What the tab bar calls it.
        ///
        /// The bar lays each item out at its natural width — `fixedSize()` on a
        /// single line — so a long name does not truncate, it pushes the other
        /// five out of the row. Only one name is long enough to need this.
        @MainActor
        var shortTitle: String {
            switch self {
            case .quickCalc: "Macros"
            default: title
            }
        }

        /// The calculators: tools you open for a sum and close again, so they
        /// live under More and are never offered a place in the bar.
        public var staysInMore: Bool { self == .quickCalc || self == .plates }

        var mark: String? {
            self == .me ? "GokuMark" : nil
        }

        /// Whether the selected pill goes black rather than taking the tab's
        /// own colour. Only "Me": gold on white glass is a wash, and gold on
        /// black is the thing it is quoting.
        var wantsDarkPill: Bool { self == .me }

        /// What the tab is drawn in while it is the one showing. The same
        /// colour it always was — kept as its own name because the dark pill
        /// once needed a different one, and may again.
        var activeTint: Color { tint }

        var symbol: String {
            switch self {
            case .me: "person.fill"
            case .quickCalc: "function"
            case .plates: "dumbbell.fill"
            case .rest: "timer"
            case .workout: "figure.strengthtraining.traditional"
            case .weight: "scalemass"
            case .water: "drop.fill"
            case .food: "fork.knife"
            case .records: "trophy"
            case .anime: "sparkles.tv"
            case .dueDates: "calendar.badge.clock"
            case .expenses: "creditcard"
            case .income: "dollarsign.bank.building"
            case .wardrobe: "tshirt"
            case .more: "ellipsis.circle"
            }
        }

        /// Every screen, in the order they are listed wherever all of them
        /// appear — the sidebar on iPad, and the More list on a phone. "More"
        /// is not in it, because it is not a screen.
        public static let ordered: [Tab] = [.me, .quickCalc, .plates, .rest, .workout, .weight, .water, .food, .records, .anime, .dueDates, .expenses, .income]
        // `.wardrobe` is left out on purpose: the screen and its reader are
        // built, but the on-device readings need more work before it ships.
        // Adding it here is all it takes to put it back under More.

        /// One hue each, spread around the wheel.
        ///
        /// Only the tab you are on is coloured — the rest of the bar is grey —
        /// so the test is not whether nine colours look good together but
        /// whether *switching* between two screens changes anything. It did
        /// not: workout and weight were two greens a hair apart, and food and
        /// water two blues, which made half the bar feel like one place.
        ///
        /// These are deliberately not the palette's macro colours. Those mean
        /// something specific inside a screen — protein blue, carbs amber — and
        /// borrowing them for navigation made a tab look like a claim about
        /// nutrition.
        var tint: Color {
            switch self {
            case .me: Senku.Palette.saiyan                              // gold
            case .quickCalc: Color(red: 0.62, green: 0.45, blue: 0.92)  // violet
            case .plates: Color(red: 0.36, green: 0.60, blue: 0.72)     // steel
            case .rest: Color(red: 0.90, green: 0.35, blue: 0.32)       // red
            case .workout: Color(red: 0.94, green: 0.51, blue: 0.16)    // orange
            case .weight: Color(red: 0.70, green: 0.52, blue: 0.28)     // bronze
            case .food: Color(red: 0.09, green: 0.69, blue: 0.65)       // teal
            case .water: Color(red: 0.25, green: 0.60, blue: 0.94)      // azure
            case .records: Color(red: 0.35, green: 0.39, blue: 0.85)    // indigo
            case .anime: Color(red: 0.95, green: 0.45, blue: 0.75)      // pink
            case .dueDates: Color(red: 0.55, green: 0.74, blue: 0.20)   // lime
            case .expenses: Color(red: 0.70, green: 0.32, blue: 0.85)   // purple
            case .income: Color(red: 0.28, green: 0.72, blue: 0.43)     // green
            case .wardrobe: Color(red: 0.86, green: 0.38, blue: 0.47)   // rose
            case .more: Color(red: 0.45, green: 0.50, blue: 0.58)        // slate
            }
        }
    }

    public init(store: ProfileStore = ProfileStore()) {
        _store = State(initialValue: store)

        var opening: Tab = .me

        #if DEBUG
        // Lets a debug build be launched straight onto a screen, which is how
        // the screenshots in the README are taken:
        //
        //     SIMCTL_CHILD_SENKU_SCREEN=water xcrun simctl launch <device> pk.Senku
        //
        // Beside `SampleData`, and for the same reason: a screenshot of an
        // empty app teaches nobody anything.
        if let asked = ProcessInfo.processInfo.environment["SENKU_SCREEN"],
           let tab = Tab(rawValue: asked) {
            opening = tab
        }
        #endif
        let bar = [Tab.me] + TabLayout().chosen + [Tab.more]

        if bar.contains(opening) {
            _selection = State(initialValue: opening)
        } else {
            _selection = State(initialValue: .more)
            _moreDestination = State(initialValue: opening)
        }
    }

    public var body: some View {
        GeometryReader { window in
            shell
                // For the exercise picker's body map, wherever it is opened:
                // the body drawn is the profile's.
                .environment(\.senkuBodySex, store.profile?.metrics.sex ?? .male)
                // For estimating a workout's energy: the latest weigh-in, or
                // the profile's weight before there is one.
                .environment(\.senkuBodyWeightKG, weightLog.series.latest?.weightKG ?? store.profile?.metrics.weightKG)
                // How many tabs this screen can carry, asked of the window
                // rather than of the bar — the bar hugs its contents now, so
                // asking it how much room it has would be a circle.
                .onAppear { layout.fit(screenWidth: window.size.width) }
                .onChange(of: window.size.width) { _, width in
                    layout.fit(screenWidth: width)
                }
        }
    }

    private var shell: some View {
        Group {
            #if os(iOS)
            // On a phone, the app's own bar: five or six screens with the
            // rest behind More. On an iPad it is the system sidebar, which has
            // the width to show every destination at once and needs neither a
            // More list nor a bar to choose its contents. `horizontalSizeClass`
            // is the same test `sidebarAdaptable` itself uses.
            if horizontalSizeClass == .compact {
                phoneTabs
            } else {
                systemTabs
            }
            #else
            systemTabs
            #endif
        }
        .id(generation)
        .tint(accent)
        .animation(.easeInOut(duration: 0.2), value: selection)
        .onOpenURL { url in
            if RestDeepLink.handle(url) != nil {
                show(.rest)
                return
            }

            // The weight widget. It lands on the tab rather than opening the
            // sheet from here, because the sheet belongs to that screen — and a
            // widget that dropped you on the weight page with nothing to do
            // would be a link to a place you were already able to reach.
            switch url.host() {
            case "weigh-in": show(.weight)
            case "rest": show(.rest)
            case "water": show(.water)
            case "food": show(.food)
            // A money widget whose extra has been taken out lands on More,
            // where it can be added back.
            case "expenses": show(extras.isAvailable(.expenses) ? .expenses : .more)
            case "income": show(extras.isAvailable(.income) ? .income : .more)
            case "dues": show(extras.isAvailable(.dueDates) ? .dueDates : .more)
            default: break
            }
        }
        // A spend logged by Siri while the app is open, in this same process.
        .onReceive(NotificationCenter.default.publisher(for: MoneyStore.changedOutside).receive(on: RunLoop.main)) { _ in
            expenses.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: ReminderRoute.didTap).receive(on: RunLoop.main), perform: follow)
        // A notification tapped while the app was closed is answered before
        // this screen exists to hear about it, so it waits to be collected.
        .task {
            if let route = ReminderRoute.takePending() { follow(Notification(name: ReminderRoute.didTap, object: route)) }
        }
        #if DEBUG
        // Debug builds only: open a plan file as though it had just been
        // picked, so a UI test can reach the preview past the system file
        // picker, which it cannot drive.
        //
        //     SIMCTL_CHILD_SENKU_PLAN_FILE=/path/plan.json xcrun simctl launch <device> pk.Senku
        .task {
            if let path = ProcessInfo.processInfo.environment["SENKU_PLAN_FILE"] {
                // A relative path is in the app's Documents, where
                // `devicectl device copy to` puts a file on a phone.
                let url = path.hasPrefix("/")
                    ? URL(fileURLWithPath: path)
                    : URL.documentsDirectory.appending(path: path)
                importFile(.success([url]))
            }
        }
        #endif
        .task {
            // The phone publishes the profile; the watch picks it up whenever
            // it next runs. Started here rather than in the app entry point so
            // that previews and tests, which build their own store, never open
            // a session at all.
            #if os(iOS)
            ProfileSync.shared.start(applying: store)

            // A weigh-in typed on the watch lands here, in the log that owns
            // the history. The watch keeps none of its own.
            ProfileSync.shared.onWeighInReceived { weighIn in
                weightLog.add(weighIn)
                publishWeight()
            }

            // A glass logged on the wrist. The phone owns the log, so it lands
            // here and goes back out as a new summary.
            ProfileSync.shared.onDrinkReceived { drink in
                water.restore(drink)
                publishWater()
            }

            // Protein or calories typed on the wrist. The phone owns the log,
            // so it lands here and goes back out as a new summary.
            ProfileSync.shared.onMealReceived { meal in
                intake.restore(meal)
                publishIntake()
            }

            publishWeight()
            publishWater()
            publishIntake()
            // Anything logged from a widget, Siri or the watch while the app
            // was closed reaches Health here.
            syncHealth()
            #endif

            // Also at launch: `scenePhase` does not announce the value it
            // starts on, and the first run after a day the goal was met is
            // exactly when the reminders need putting back.
            restoreWaterReminders()
            refreshDueReminders()
            recordTargets()
        }
        // Each change of target kept with its day, so the streaks judge a
        // past day by the target it had — see `TargetHistory`.
        .onChange(of: store.profile) { _, _ in recordTargets() }
        .onChange(of: water.settings) { _, _ in recordTargets() }
        .onChange(of: dueDates.items) { _, _ in
            refreshDueReminders()
        }
        // Taking the current screen out of the bar would otherwise leave the
        // pager on a page that no longer exists — which looks like the app
        // jumping to "Me" of its own accord.
        .onChange(of: layout.chosen) { _, _ in
            // The screen you were on has just been taken out of the bar. It
            // still exists — under More — so send it there rather than leaving
            // a selection pointing at nothing.
            guard !barTabs.contains(selection) else { return }
            let stranded = selection
            selection = .more
            // Unless it was an extra being removed: then there is nothing to
            // open, and the More list is where you were anyway.
            moreDestination = extras.isAvailable(stranded) ? stranded : nil
        }
        .onChange(of: dayBoundary) { _, _ in dayBoundaryChanged() }
        .onChange(of: scenePhase) { _, phase in
            // Drinks can be logged from the Home Screen widget, in another
            // process, while the app is in the background — so the water it
            // read at launch is only true until you tap a glass out there. The
            // weight log is the same story with the watch as the other process:
            // `PhoneSync` writes a weigh-in from the wrist without a screen
            // existing to be told about it.
            if phase == .active {
                water.reload()
                intake.reload()
                weightLog.reload()
                // Siri logs spends from outside this screen too.
                expenses.reload()
                restoreWaterReminders()
                // Rebuilt on every return, because what is due moves with the
                // calendar: yesterday's "due tomorrow" is today's "due today",
                // and a bill that went overdue overnight needs its nudge.
                refreshDueReminders()
                // The weigh-in reminders are a week of single mornings; coming
                // back is when the week is topped up. The creatine one repeats
                // by itself, and is re-booked too: a repeating request keeps
                // the words it was booked with, so new wording in an update
                // never reached it until the switch was turned off and on.
                #if canImport(UserNotifications) && !os(macOS)
                let takesCreatine = water.settings.takesCreatine
                Task {
                    await WeightReminder.refresh()
                    await CreatineReminder.refresh(takesCreatine: takesCreatine)
                }
                #endif
            }

            // Republished whenever the app comes forward, which is the cheapest
            // honest definition of "regularly": the phone is the source, and
            // the moment you have been looking at it is the moment its numbers
            // are most likely to have changed.
            #if os(iOS)
            if phase == .active {
                publishWeight()
                publishWater()
                publishIntake()
            }
            #endif
        }
        .onChange(of: weightLog.weighIns) { _, _ in
            publishWeight()
            #if os(iOS)
            syncHealth()
            #endif
        }
        .onChange(of: water.entries) { _, _ in
            publishWater()
            #if os(iOS)
            syncHealth()
            #endif
        }
        .onChange(of: intake.entries) { _, _ in
            publishIntake()
            #if os(iOS)
            syncHealth()
            #endif
        }
        .onChange(of: profileEditionID) { _, _ in
            publishWeight()
            // A new profile is new targets, and the watch draws its rings
            // against them.
            publishIntake()
            #if os(iOS)
            syncHealth()
            #endif
        }
        #if os(iOS)
        // A deleted session takes its workout out of Health with it.
        .onChange(of: workouts.history) { _, _ in syncHealth() }
        // A kind just switched on in Settings: write what it covers straight
        // away rather than waiting for the next thing to be logged.
        .onChange(of: HealthSync.shared.settings) { _, _ in syncHealth() }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .senkuImportRequested)) { _ in
            isShowingDataMenu = true
        }
        // The hidden door behind the wordmark. Three things that all concern
        // the app's data as a whole rather than any one screen — and all three
        // rare enough that a permanent control for them would be clutter on
        // every screen in the app.
        // A sheet of its own rather than a confirmation dialog, which can only
        // hold buttons: the sample file is a link under Import Data, not a
        // fourth button as loud as the other three.
        .sheet(isPresented: $isShowingDataMenu) {
            dataMenu
                .presentationDetents([.height(300)])
                .presentationDragIndicator(.visible)
        }
        // Two alerts, not one. The first says what goes; the second is asked
        // after that has been read, and offers the way out that actually helps
        // — taking a copy — rather than only a Cancel. A single tap-through on
        // a destructive action this total is too cheap for what it costs.
        .alert("Delete everything?", isPresented: $isConfirmingReset) {
            Button("Continue", role: .destructive) {
                backsUpBeforeReset = true
                // After this alert has gone.
                DispatchQueue.main.async { isConfirmingResetAgain = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything you logged, your progress photos, settings, reminders and Gemini key are erased from this iPhone")
        }
        // A sheet, not an alert: an alert cannot hold the Backup switch.
        .sheet(isPresented: $isConfirmingResetAgain) {
            resetConfirmation
                .presentationDetents([.height(250)])
        }
        #if os(iOS)
        // Saved first, then wiped — only once the file has gone somewhere.
        // Closing the share sheet without saving deletes nothing.
        .sheet(item: $resetBackup) { backup in
            ShareSheet(urls: [backup.url]) { saved in
                resetBackup = nil
                guard saved else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { resetEverything() }
            }
        }
        #endif
        #if os(iOS)
        .sheet(isPresented: $isChoosingExport) {
            ReportOptionsView(selection: $reportSelection) {
                isChoosingExport = false
                // After the sheet is gone: two sheets cannot be presented from
                // the same view at once, and the share sheet is the one that
                // needs to be here.
                DispatchQueue.main.async { exportReport() }
            } onCancel: {
                isChoosingExport = false
            }
        }
        .sheet(item: $exportedReport) { report in
            ShareSheet(urls: report.urls)
        }
        #endif
        .sheet(isPresented: Binding(get: { planPreview != nil }, set: { if !$0 { planPreview = nil } })) {
            if let planPreview {
                NavigationStack {
                    PlanImportPreviewSheet(preview: planPreview, library: library) {
                        importSummary = planPreview.apply(library: library, plans: plans)
                        self.planPreview = nil
                    } onCancel: {
                        self.planPreview = nil
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            importFile(result)
        }
        .alert(
            importSummary?.headline ?? "Could not read that file",
            isPresented: Binding(
                get: { importSummary != nil || importFailure != nil },
                set: { if !$0 { importSummary = nil; importFailure = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            if let detail = importSummary?.detail {
                Text(detail)
            } else if let importFailure {
                Text(importFailure)
            }
        }
    }

    /// Reads the chosen file and hands it to the importer.
    ///
    /// The security-scoped dance is not optional: a file picked from Files or
    /// iCloud Drive lives outside the app's container, and the URL is readable
    /// only between `start` and `stop`. Skipping it works in the simulator with
    /// a file on the desktop and fails on the device, which is the worst shape
    /// a bug can have.
    private func importFile(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }

            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let data = try Data(contentsOf: url)

            // A plan and nothing else — what the AI converters make — is shown
            // before it replaces the week, as the Plan Builder page does. A
            // backup still restores in one go: it is a whole device, and a
            // preview of every section would be a second app.
            if PlanImportPreview.isPlanOnly(data) {
                planPreview = try PlanImportPreview.make(from: data, library: library)
                return
            }

            let document = try SenkuImportDocument.decode(data)
            let summary = SenkuImporter.apply(
                document,
                profiles: store,
                weights: weightLog,
                records: records,
                library: library,
                plans: plans,
                workouts: workouts,
                cardioRecords: cardioRecords,
                cardioPlans: cardioPlans,
                anime: anime,
                water: water,
                intake: intake,
                dueDates: dueDates,
                expenses: expenses,
                income: income,
                settingsTo: SenkuStorage.shared
            )

            if summary.settingsRestored { reloadSettings() }
            // A saved Dues or watchlist, imported after it was removed, puts
            // it back — data with no screen to show it would be lost again.
            if summary.dueDatesAdded > 0 { reinstall(.dues) }
            if summary.animeAdded > 0 { reinstall(.watchlist) }
            if summary.expensesAdded > 0 { reinstall(.expenses) }
            if summary.incomeAdded > 0 { reinstall(.income) }

            if summary.profileReplaced {
                // The same nudge every other profile edit gives: the watch is
                // told, and the screens that cache an edition redraw.
                profileEditionID = UUID()
            }
            publishWeight()
            if summary.settingsRestored {
                // After the rebuild restored settings set off, not with it: a
                // summary raised in the same pass as the screens were remade
                // was dropped with them, and a backup with settings in it
                // imported without saying so.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    importSummary = summary
                }
            } else {
                importSummary = summary
            }
        } catch is CancellationError {
            return
        } catch {
            importFailure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func reinstall(_ extra: Extra) {
        guard !extras.isInstalled(extra) else { return }
        extras.install(extra)
        layout.add(extra.tab)
    }

    /// Re-reads everything that caches a setting, after a restore wrote new
    /// ones underneath it — and books the reminders those settings switch on,
    /// since a switch restored to "on" with nothing scheduled behind it would
    /// be a reminder that never comes.
    private func reloadSettings() {
        extras.reload()
        layout = TabLayout()
        water.reload()
        #if os(iOS)
        reportSelection = ReportSelection.load()
        #endif
        // Rebuilds the screens, so the ones holding their own copy — the plate
        // calculator, the streaks — read the restored one.
        generation = UUID()
        restoreWaterReminders()

        #if canImport(UserNotifications) && !os(macOS)
        let takesCreatine = water.settings.takesCreatine
        Task {
            if WeightReminder.isOn { await WeightReminder.enable() }
            await CreatineReminder.refresh(takesCreatine: takesCreatine)
        }
        #endif
    }

    /// Everything, gone — and the screens rebuilt around the absence.
    ///
    /// The stores each hold their contents in memory, so wiping the defaults
    /// underneath them would leave every screen showing data that no longer
    /// exists until the app was relaunched. Replacing the store objects is what
    /// makes the reset visible: each one re-reads on construction and finds
    /// nothing.
    private func resetEverything() {
        DataReset.wipe()

        store = ProfileStore()
        weightLog = WeightLogStore()
        records = RecordStore()
        library = ExerciseLibrary()
        plans = TrainingPlanStore()
        workouts = WorkoutStore()
        cardioPlans = CardioProtocolStore()
        cardioRecords = CardioRecordStore()
        anime = AnimeStore()
        dueDates = DueDateStore()
        expenses = MoneyStore(.expenses)
        income = MoneyStore(.income)
        water = WaterStore()
        intake = IntakeStore()
        extras.reload()
        ProgressPhotoStore.shared.reload()
        #if os(iOS)
        HealthSync.shared.reload()
        #endif
        for extra in Extra.allCases where !extras.isInstalled(extra) {
            layout.drop(extra.tab)
        }
        profileEditionID = UUID()
        generation = UUID()
        show(.me)

        #if os(iOS)
        // The watch holds its own copy of the profile and the weight summary.
        // Told explicitly, rather than left to drift: a wiped phone and a watch
        // still showing yesterday's plan is worse than either.
        ProfileSync.shared.start(applying: store)
        publishWeight()
        #endif
    }

    /// Up to four files, shared together: health, money and watchlist reports
    /// to read, and the backup to restore.
    ///
    /// The PDF is for a person — printable, sendable, readable in ten years by
    /// something that has never heard of Senku. The JSON is for the app, and it
    /// is what "Import Data" takes back: profile, weight log, records, custom
    /// exercises, training plan, every workout, cardio records and cardio
    /// plans. Neither can do the other's job, so the export offers both rather
    /// than asking which you meant.
    /// The last word before a reset: what it means, the Backup switch, and
    /// Delete.
    private var resetConfirmation: some View {
        VStack(spacing: 14) {
            Text("Cannot be undone")
                .font(.headline)
                .padding(.top, 22)
            Text("Save data before reset?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            #if os(iOS)
            Toggle("Backup", isOn: $backsUpBeforeReset)
                .padding(.horizontal, 4)
            #endif

            HStack(spacing: 12) {
                Button {
                    isConfirmingResetAgain = false
                } label: {
                    Text("Cancel").frame(maxWidth: .infinity).frame(height: 30)
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    isConfirmingResetAgain = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { deleteEverything() }
                } label: {
                    Text("Delete").fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 30)
                }
                .buttonStyle(.borderedProminent)
                .tint(Senku.Palette.warning)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Delete, from the confirmation: straight away, or after the backup
    /// has been saved when the switch is on.
    private func deleteEverything() {
        #if os(iOS)
        if backsUpBeforeReset {
            guard let url = writeBackup() else {
                importFailure = "The backup could not be written, so nothing was deleted."
                return
            }
            resetBackup = ResetBackup(url: url)
            return
        }
        #endif
        resetEverything()
    }

    /// Import, the sample, export and reset. Each action closes the sheet
    /// first: the picker, the share sheet and the alerts it opens are presented
    /// from the app, which cannot show a second sheet over this one.
    private var dataMenu: some View {
        VStack(spacing: 12) {
            Text("Senku data")
                .font(.headline)
                .padding(.top, 20)

            VStack(alignment: .trailing, spacing: 6) {
                menuButton("Import Data", symbol: "square.and.arrow.down") { isImporting = true }
                #if os(iOS)
                Button("Sample file") { shareSample() }
                    .font(.footnote)
                    .underline()
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 4)
                #endif
            }

            #if os(iOS)
            menuButton("Export Data", symbol: "square.and.arrow.up") {
                // Each time: a backup, and no report until it is asked for.
                reportSelection.setReport(false)
                reportSelection.backup = true
                isChoosingExport = true
            }
            #endif
            menuButton("Hard Reset", symbol: "trash", role: .destructive) { isConfirmingReset = true }
        }
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func menuButton(_ title: String, symbol: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role) {
            isShowingDataMenu = false
            // Once the sheet has gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
        } label: {
            Label(title, systemImage: symbol)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 30)
        }
        .buttonStyle(.bordered)
        .tint(role == .destructive ? Senku.Palette.warning : nil)
    }

    #if os(iOS)
    private func exportReport() {
        reportSelection.save()

        // Each report only when something it holds is switched on and has
        // anything in it, so a phone with no money logged gets no empty
        // money report.
        let selection = reportSelection
        let wantsHealth = selection.report && (selection.profile || selection.weight || selection.records || selection.plan
            || selection.workouts || selection.water || selection.food)
        let wantsWatchlist = selection.report && selection.anime && extras.isInstalled(.watchlist) && !anime.entries.isEmpty
        let wantsMoney = selection.report && ((selection.dues && extras.isInstalled(.dues) && !dueDates.items.isEmpty)
            || (selection.expenses && extras.isInstalled(.expenses) && !expenses.entries.isEmpty)
            || (selection.income && extras.isInstalled(.income) && !income.entries.isEmpty))

        func report(_ part: ReportPDF.Part) -> URL? {
            ReportPDF.build(
                profile: store.profile,
                weights: weightLog,
                records: records,
                library: library,
                plans: plans,
                workouts: workouts,
                anime: anime,
                water: water,
                intake: intake,
                dues: dueDates,
                expenses: extras.isInstalled(.expenses) ? expenses : nil,
                income: extras.isInstalled(.income) ? income : nil,
                unitSystem: store.profile?.unitSystem ?? UnitPreference.current,
                selection: selection,
                part: part
            )
        }

        let pdfs = [
            wantsHealth ? report(.health) : nil,
            wantsMoney ? report(.money) : nil,
            wantsWatchlist ? report(.watchlist) : nil,
        ]
        if (wantsHealth || wantsMoney || wantsWatchlist), pdfs.allSatisfy({ $0 == nil }) {
            importFailure = "The report could not be written."
            return
        }

        var files = pdfs.compactMap { $0 }
        if reportSelection.backup, let backup = writeBackup() { files.append(backup) }

        guard !files.isEmpty else {
            importFailure = "Nothing was selected to export."
            return
        }

        exportedReport = ExportedReport(urls: files)
    }

    /// The example file — one of everything the import takes — handed to the
    /// share sheet, to save and fill in, or to give an AI as the shape to
    /// write. The same file as `docs/import-example.json`; a test keeps the
    /// two the same.
    private func shareSample() {
        guard let bundled = SampleFile.url else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Senku Sample.json")
        try? FileManager.default.removeItem(at: url)
        do {
            try FileManager.default.copyItem(at: bundled, to: url)
            isShowingDataMenu = false
            // After the menu is gone: the share sheet is presented from here.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { exportedReport = ExportedReport(urls: [url]) }
        } catch {
            importFailure = "The sample file could not be prepared."
        }
    }

    private func writeBackup() -> URL? {
        let document = SenkuImportDocument.snapshot(
            profile: store.profile,
            weights: weightLog,
            records: records,
            library: library,
            plans: plans,
            workouts: workouts,
            cardioRecords: cardioRecords,
            cardioPlans: cardioPlans,
            anime: anime,
            water: water,
            intake: intake,
            dueDates: dueDates,
            expenses: expenses,
            income: income,
            settingsFrom: SenkuStorage.shared
        )

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Senku backup \(formatter.string(from: .now)).json")

        do {
            try document.encoded().write(to: url)
            return url
        } catch {
            return nil
        }
    }

    #endif

    /// Sends the watch the two figures it shows. Cheap enough to call freely:
    /// an application context replaces the one before it, so calling this three
    /// times in a second costs one delivery.
    private func publishWeight() {
        #if os(iOS)
        ProfileSync.shared.send(weight: WeightSummary(log: weightLog, profile: store.profile))
        #endif
    }

    /// The watch's bottle, as two numbers.
    /// Puts back the reminders that meeting yesterday's goal took away.
    ///
    /// ## The loop this closes
    ///
    /// Meeting the goal cancels the rest of the day's slots, and a repeating
    /// trigger cannot skip one occurrence — so cancelling today cancels every
    /// day after it until something books them again. That something used to be
    /// logging a drink, which is the wrong way round: reminders exist to make
    /// you drink, so a schedule that only comes back once you have drunk is one
    /// good day away from being gone for good.
    ///
    /// Here instead, where it runs at launch and every time the app comes
    /// forward, after the store has been re-read so today's total is the real
    /// one.
    /// Every day's totals move with the boundary: re-read what is stamped by
    /// day, rebuild the screens, and redraw the widgets.
    private func dayBoundaryChanged() {
        water.reload()
        intake.reload()
        weightLog.reload()
        generation = UUID()
        restoreWaterReminders()
        DayBoundary.refreshWidgets()
    }

    private func restoreWaterReminders() {
        #if canImport(UserNotifications) && !os(macOS)
        WaterReminders.refresh(
            settings: water.settings,
            isMet: water.day(profile: store.profile, workouts: workouts).isMet
        )
        #endif
    }

    private func refreshDueReminders() {
        #if canImport(UserNotifications) && !os(macOS)
        let items = dueDates.items
        Task { await DueReminders.refresh(items) }
        #endif
    }

    #if os(iOS)
    /// Apple Health brought in line with the logs, for whichever kinds are on.
    /// The sync works out the difference itself, so calling this more often
    /// than strictly needed costs a comparison and nothing else.
    private func syncHealth() {
        let water = water.entries
        let food = intake.entries
        let weighIns = weightLog.weighIns
        let profile = store.profile
        let sessions = workouts.history
        Task {
            await HealthSync.shared.reconcile(
                water: water, food: food, weighIns: weighIns, profile: profile, sessions: sessions
            )
        }
    }
    #endif

    private func publishWater() {
        #if os(iOS)
        // Read before publishing rather than trusting what is in memory. The
        // watch asks for this while the phone is in a pocket, and a widget tap
        // since the app was last on screen changed the total without anything
        // here noticing — the watch would be told a figure the phone itself no
        // longer believes.
        water.reload()

        ProfileSync.shared.send(
            water: WaterSummary(store: water, profile: store.profile, workouts: workouts)
        )
        #endif
    }

    /// The watch's two rings, as four numbers.
    /// Notes today's food and water targets. Nothing is written unless one
    /// changed.
    private func recordTargets() {
        intake.recordTargets(profile: store.profile)
        water.recordGoal(profile: store.profile)
    }

    private func publishIntake() {
        #if os(iOS)
        // Read before publishing, for the same reason water does — see there.
        intake.reload()

        ProfileSync.shared.send(
            intake: IntakeSummary(store: intake, profile: store.profile)
        )
        #endif
    }

    /// The colour the app is drawn in: the screen's own, even when it was
    /// opened from More. Following the selection alone painted every page
    /// under More in More's slate, so Water opened from there was not blue.
    private var accent: Color {
        guard selection == .more, let moreDestination else { return selection.tint }
        return moreDestination.tint
    }

    /// Me, the ones you chose, and More — in that order.
    private var barTabs: [Tab] { [.me] + layout.chosen + [.more] }

    /// Which page is actually on screen.
    ///
    /// Never the raw selection: taking the current tab out of the bar would
    /// otherwise leave a selection with no page behind it, and every page
    /// hidden is a blank screen.
    /// Bumped for a tab each time it is opened, and used as that page's `id`.
    ///
    /// Changing the id rebuilds the navigation stack from scratch, which is
    /// the only thing that reliably clears it: the screens push settings and
    /// history with `navigationDestination(isPresented:)`, and those are not
    /// in a `NavigationPath` to be emptied. Rebuilding drops the scroll
    /// position too, which is what tapping a tab is understood to do.
    @State private var rootResets: [Tab: Int] = [:]

    /// The tabs currently showing something pushed on top of their front page,
    /// as the screens themselves report it — see ``SenkuStackDepthKey``.
    @State private var deepTabs: Set<Tab> = []

    private var visibleTab: Tab {
        barTabs.contains(selection) ? selection : .more
    }

    /// Opens a screen wherever it happens to live.
    ///
    /// A screen not in the bar is not unreachable — it is under More, and a
    /// deep link or an in-app jump has to land there rather than selecting a
    /// tab that is not on screen. Every `selection =` in this file goes through
    /// here for that reason.
    /// Opens the screen a tapped reminder was about.
    ///
    /// Routed through ``show(_:)`` like every other jump, so a reminder for a
    /// screen the bar is not carrying lands under More rather than selecting a
    /// tab that is not on it.
    private func follow(_ note: Notification) {
        _ = ReminderRoute.takePending()
        switch note.object as? ReminderRoute {
        case .water: show(.water)
        case .weight: show(.weight)
        case .rest: show(.rest)
        case nil: break
        }
    }

    private func show(_ tab: Tab) {
        if barTabs.contains(tab) {
            moreDestination = nil
            // Tapping More is "back to the More list", whatever was opened
            // from it — Settings included.
            if tab == .more { isShowingSettings = false }
            // Opening a tab means opening its front page, not wherever it was
            // abandoned — coming back to Food should not land on the settings
            // screen you were last reading. Only when there is something to
            // come back from, though: rebuilding a stack already at its front
            // moves nothing and reads as a flicker.
            if deepTabs.contains(tab) { rootResets[tab, default: 0] += 1 }
            selection = tab
        } else {
            moreDestination = tab
            selection = .more
        }
    }

    // MARK: - The destinations

    /// A screen without its navigation stack, so the same view can be a tab in
    /// the bar or a page pushed from More.
    @ViewBuilder
    private func screen(_ tab: Tab) -> some View {
        switch tab {
        case .me: meScreen
        case .quickCalc: quickCalcScreen
        case .plates:
            PlatesScreen(unitSystem: store.profile?.unitSystem ?? UnitPreference.current)
        case .rest: restScreen
        case .workout: workoutScreen
        case .weight: weightScreen
        case .water: waterScreen
        case .food: foodScreen
        case .records: recordsScreen
        case .anime: animeScreen
        case .dueDates: dueDatesScreen
        case .expenses:
            MoneyView(store: expenses, counterpart: extras.isInstalled(.income) ? income : nil)
                .navigationTitle("Expenses")
        case .income:
            MoneyView(store: income, counterpart: extras.isInstalled(.expenses) ? expenses : nil)
                .navigationTitle("Income")
        case .wardrobe:
            #if os(iOS)
            WardrobeView()
                .navigationTitle("Wardrobe")
            #else
            EmptyView()
            #endif
        case .more: EmptyView()   // the list itself, not a destination
        }
    }

    @ViewBuilder
    private var meScreen: some View {
        profileTab
            .senkuBottomBarInset()
            .navigationTitle(store.hasProfile ? "My Plan" : "Senku")
    }

    @ViewBuilder
    private var quickCalcScreen: some View {
        CalculatorView(
            draft: PlanDraft(),
            offersSaving: false
        )
        .senkuBottomBarInset()
            .navigationTitle("Macro Calculator")
    }

    @ViewBuilder
    private var restScreen: some View {
        RestTimerView()
            .senkuBottomBarInset()
            .navigationTitle("Rest")
    }

    @ViewBuilder
    private var weightScreen: some View {
        WeightLogView(store: weightLog, profile: store.profile) { trend in
            // Adopting the trend edits the one field it measures and leaves
            // the rest of the profile alone.
            guard var updated = store.profile else { return }
            guard let metrics = try? BodyMetrics(
                sex: updated.metrics.sex,
                age: updated.metrics.age,
                heightCM: updated.metrics.heightCM,
                weightKG: trend,
                bodyFatPercentage: updated.metrics.bodyFatPercentage
            ) else { return }

            updated.metrics = metrics
            store.save(updated)
            profileEditionID = UUID()
        }
        .senkuBottomBarInset()
            .navigationTitle("Weight")
    }

    /// The workout tab: today's checklist, and the plan behind it.
    @ViewBuilder
    private var workoutScreen: some View {
        WorkoutView(
            plans: plans,
            workouts: workouts,
            records: records,
            cardioRecords: cardioRecords,
            library: library,
            unitSystem: store.profile?.unitSystem ?? UnitPreference.current
        )
        .senkuBottomBarInset()
            .navigationTitle("Workout")
    }

    /// The target the profile has always computed, finally something to act on.
    @ViewBuilder
    private var waterScreen: some View {
        WaterView(store: water, workouts: workouts, profile: store.profile)
            .navigationTitle("Water")
    }

    @ViewBuilder
    private var foodScreen: some View {
        IntakeView(
            store: intake,
            profile: store.profile,
            onAdjustTargets: { calories, protein in
                guard var profile = store.profile else { return }
                profile.calorieAdjustment = calories == 0 ? nil : calories
                profile.proteinAdjustment = protein == 0 ? nil : protein
                store.save(profile)
                // The watch and the Me page hold the old targets.
                profileEditionID = UUID()
            }
        ) {
            show(.me)
        }
        .navigationTitle("Food")
    }

    /// Nothing to do with training, and deliberately so — see F6.
    @ViewBuilder
    private var animeScreen: some View {
        // Titled by the view itself: it shows the screen you are on.
        AnimeView(store: anime)
    }

    @ViewBuilder
    private var dueDatesScreen: some View {
        DueDatesView(store: dueDates, expenses: extras.isInstalled(.expenses) ? expenses : nil)
            .navigationTitle("Dues")
    }

    @ViewBuilder
    private var recordsScreen: some View {
        RecordsView(
            store: records,
            library: library,
            protocols: cardioPlans,
            cardioRecords: cardioRecords,
            plans: plans,
            unitSystem: store.profile?.unitSystem ?? UnitPreference.current
        )
            // Spelled out where there is room for it. The tab keeps "PRs",
            // which is both what lifters say and all a tab bar slot will
            // hold without truncating.
            .senkuBottomBarInset()
            .navigationTitle("Personal Records")
    }

    /// A screen with its own navigation stack, as a tab needs it.
    private func stack(_ tab: Tab) -> some View {
        NavigationStack {
            screen(tab)
                .senkuWordmark()
        }
    }

    /// The system arrangement: a sidebar on iPad and Mac, a tab bar elsewhere.
    @ViewBuilder
    private var systemTabs: some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            AdaptiveTabs(selection: $selection, installed: extras.installed) {
                stack(.me)
            } quickCalc: {
                stack(.quickCalc)
            } rest: {
                stack(.rest)
            } workout: {
                stack(.workout)
            } weight: {
                stack(.weight)
            } water: {
                stack(.water)
            } food: {
                stack(.food)
            } records: {
                stack(.records)
            } anime: {
                stack(.anime)
            } dueDates: {
                stack(.dueDates)
            } money: { tab in
                stack(tab)
            }
        } else {
            legacyTabs
        }
    }

    #if os(iOS)
    /// Every page kept alive, one shown, under a bar that floats over them.
    ///
    /// A `ZStack` rather than a `switch`, and that is the whole trick: a switch
    /// would build the chosen screen and throw away the others, so every tab
    /// change would reset the one you left — its navigation stack popped, its
    /// scroll position lost, a half-typed weight gone. Keeping them all
    /// mounted and hiding five is what `TabView` does, and what makes leaving a
    /// tab and coming back feel like returning rather than starting again.
    private var phoneTabs: some View {
        // Every page mounted, one visible. Swiping between them was tried and
        // taken out again: rebuilding a pager whenever the bar's contents
        // change is what left it showing a blank page.
        ZStack {
            ForEach(barTabs) { tab in
                page(tab) {
                    if tab == .more {
                        morePage
                    } else {
                        NavigationStack {
                            screen(tab)
                                .senkuWordmark()
                        }
                        .id(rootResets[tab] ?? 0)
                    }
                }
                .onPreferenceChange(SenkuStackDepthKey.self) { depth in
                    Task { @MainActor in
                        if depth > 0 { deepTabs.insert(tab) } else { deepTabs.remove(tab) }
                    }
                }
            }
        }
        // The bar floats over the pages, and each page reserves room for it
        // from the inside — see `page(_:content:)`. A `safeAreaInset` out here
        // insets the stack, and the stack is not what scrolls: the lists are,
        // several layers down inside their own navigation stacks, and they went
        // on ending underneath the bar with their last rows unreachable.
        .overlay(alignment: .bottom) {
            SenkuTabBar(
                // The bar shows More for anything it is not carrying, so a
                // screen opened from the More list still has something lit.
                selection: Binding(get: { visibleTab }, set: { show($0) }),
                tabs: barTabs
            )
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                tabBarHeight = height
            }
        }
    }

    /// The list of everything the bar has no room for.
    private var morePage: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        // In the order set in the navbar editor, not the canonical
                        // one — the list is arrangeable for the same reason the bar
                        // is.
                        ForEach(layout.others.filter { !barTabs.contains($0) }) { tab in
                            Button {
                                moreDestination = tab
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: tab.symbol)
                                        .foregroundStyle(tab.tint)
                                        .frame(width: 26)

                                    Text(tab.title)
                                        .foregroundStyle(Color.primary)

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Section {
                        Button {
                            isShowingSettings = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "gearshape")
                                    .foregroundStyle(Tab.more.tint)
                                    .frame(width: 26)
                                Text("Settings")
                                    .foregroundStyle(Color.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Senku.Surface.card)
            }
            .scrollContentBackground(.hidden)
            .pageBackground()
            .senkuBottomBarInset()
            .navigationTitle("More")
            .senkuWordmark()
            .navigationDestination(item: $moreDestination) { tab in
                // The same screen it would be in the bar, one level deeper.
                screen(tab)
            }
            .navigationDestination(isPresented: $isShowingSettings) {
                SettingsView(
                    layout: layout,
                    water: water,
                    intake: intake,
                    plans: plans,
                    library: library,
                    dues: dueDates,
                    anime: anime,
                    expenses: expenses,
                    income: income,
                    unitSystem: store.profile?.unitSystem ?? UnitPreference.current
                )
            }
        }
    }

    @ViewBuilder
    private func page<Content: View>(
        _ tab: Tab,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isOn = tab == visibleTab

        content()
            // Published, not applied. The screens inside each navigation stack
            // read it and pad themselves — see `senkuBottomBarInset()`, which
            // explains why an inset out here does nothing.
            .environment(\.senkuBottomInset, tabBarHeight)
            // A hidden page still runs its `task`; this is how the screens
            // that ask for something on appearing know to wait their turn.
            .environment(\.senkuScreenIsVisible, isOn)
            .opacity(isOn ? 1 : 0)
            // A hidden page must not answer taps or be read out by VoiceOver;
            // opacity alone leaves it doing both.
            .allowsHitTesting(isOn)
            .accessibilityHidden(!isOn)
            .zIndex(isOn ? 1 : 0)
    }
    #endif

    /// The pre-iOS 18 arrangement: a plain tab bar, no sidebar and no pinning.
    ///
    /// The system's own bar, which means the system's own "More" past the fifth
    /// item — the same shape as the phone's custom bar, arrived at by a
    /// different route.
    private var legacyTabs: some View {
        TabView(selection: $selection) {
            ForEach(Tab.ordered.filter(extras.isAvailable)) { tab in
                stack(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
    }

    @ViewBuilder
    private var profileTab: some View {
        if let profile = store.profile {
            ProfileDashboardView(
                profile: profile,
                weights: weightLog,
                intake: intake,
                onAdoptMaintenance: { measured in
                    guard var profile = store.profile else { return }
                    profile.measuredMaintenanceCalories = measured
                    store.save(profile)
                    // Every target in the app moves with it, and the watch is
                    // holding a copy of the old ones.
                    profileEditionID = UUID()
                }
            ) { updated in
                store.save(updated)
                profileEditionID = UUID()
            }
            .id(profileEditionID)
        } else {
            emptyProfile
        }
    }

    private var emptyProfile: some View {
        ContentUnavailableView {
            Label("No profile yet", systemImage: "person.crop.circle.dashed")
        } description: {
            Text("Set up your profile to get calorie targets, macro breakdowns and weight tracking.")
        } actions: {
            Button("Set up my profile") {
                isSettingUpProfile = true
            }
            .buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $isSettingUpProfile) {
            ProfileEditorSheet(draft: PlanDraft(), title: "Set Up Profile") { profile in
                store.save(profile)
                profileEditionID = UUID()
                isSettingUpProfile = false
            } onCancel: {
                isSettingUpProfile = false
            }
        }
    }
}

/// The tab view that grows into a sidebar.
///
/// Separate because its customization — the reordering and pinning, remembered
/// across launches — is an iOS 18 type, and a stored property cannot be marked
/// available only from a later system the way a view can.
@available(iOS 18.0, macOS 15.0, *)
private struct AdaptiveTabs<
    Me: View,
    QuickCalc: View,
    Rest: View,
    Workout: View,
    Weight: View,
    Water: View,
    Food: View,
    Records: View,
    Anime: View,
    DueDates: View,
    Money: View
>: View {
    @Binding var selection: RootView.Tab
    /// The extras added in Settings; the rest have no tab.
    let installed: Set<Extra>

    @ViewBuilder var me: Me
    @ViewBuilder var quickCalc: QuickCalc
    @ViewBuilder var rest: Rest
    @ViewBuilder var workout: Workout
    @ViewBuilder var weight: Weight
    @ViewBuilder var water: Water
    @ViewBuilder var food: Food
    @ViewBuilder var records: Records
    @ViewBuilder var anime: Anime
    @ViewBuilder var dueDates: DueDates
    /// Expenses or income, whichever the tab is.
    @ViewBuilder var money: (RootView.Tab) -> Money

    /// What the user has moved, pinned or hidden. Versioned, because a stored
    /// customization is keyed by the identifiers below: renaming one silently
    /// drops whatever they had arranged.
    @AppStorage("senku.tabs.v1") private var customization = TabViewCustomization()

    var body: some View {
        TabView(selection: $selection) {
            Tab("Me", systemImage: "person.fill", value: RootView.Tab.me) { me }
                .customizationID("senku.tab.me")

            Tab("Macro Calculator", systemImage: "function", value: RootView.Tab.quickCalc) { quickCalc }
                .customizationID("senku.tab.quickCalc")

            // Never hideable: this is the screen reached mid-set, and a rest
            // timer behind a customisation menu is a rest timer that is not
            // there when it is needed.
            Tab("Rest", systemImage: "timer", value: RootView.Tab.rest) { rest }
                .customizationID("senku.tab.rest")
                #if os(iOS)
                .customizationBehavior(.disabled, for: .sidebar, .tabBar)
                #endif

            Tab(
                "Workout",
                systemImage: "figure.strengthtraining.traditional",
                value: RootView.Tab.workout
            ) { workout }
                .customizationID("senku.tab.workout")

            Tab("Weight", systemImage: "scalemass", value: RootView.Tab.weight) { weight }
                .customizationID("senku.tab.weight")

            Tab("Water", systemImage: "drop.fill", value: RootView.Tab.water) { water }
                .customizationID("senku.tab.water")

            Tab("Food", systemImage: "fork.knife", value: RootView.Tab.food) { food }
                .customizationID("senku.tab.food")

            Tab("PRs", systemImage: "trophy", value: RootView.Tab.records) { records }
                .customizationID("senku.tab.records")

            // Grouped: a tab builder takes ten at most, and the extras would
            // make twelve.
            Group {
                if installed.contains(.watchlist) {
                    Tab("Watchlist", systemImage: "sparkles.tv", value: RootView.Tab.anime) { anime }
                        .customizationID("senku.tab.anime")
                }

                if installed.contains(.dues) {
                    Tab("Dues", systemImage: "calendar.badge.clock", value: RootView.Tab.dueDates) { dueDates }
                        .customizationID("senku.tab.dueDates")
                }

                if installed.contains(.expenses) {
                    Tab("Expenses", systemImage: "creditcard", value: RootView.Tab.expenses) { money(.expenses) }
                        .customizationID("senku.tab.expenses")
                }

                if installed.contains(.income) {
                    Tab("Income", systemImage: "dollarsign.bank.building", value: RootView.Tab.income) { money(.income) }
                        .customizationID("senku.tab.income")
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($customization)
    }
}

#Preview("Root") {
    RootView(store: ProfileStore(defaults: UserDefaults(suiteName: "senku.preview")!))
}

#if os(iOS)
/// A generated report, waiting to be shared.
struct ExportedReport: Identifiable {
    let urls: [URL]
    var id: String { urls.map(\.path).joined(separator: "|") }
}

/// The system share sheet, which SwiftUI has no native presentation for when
/// the thing being shared is produced on demand rather than known up front.
struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    /// Told whether the file went anywhere — saved or shared — or the sheet
    /// was closed without it.
    var onFinish: ((Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        if let onFinish {
            controller.completionWithItemsHandler = { _, completed, _, _ in onFinish(completed) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
/// The plate calculator as a page of its own under More, holding its own
/// copy of the plates: read from storage each time it opens, so a rack edited
/// from the Workout page is the rack it shows.
private struct PlatesScreen: View {
    @State private var plates: PlateStore

    init(unitSystem: UnitSystem) {
        _plates = State(initialValue: PlateStore(defaultUnit: unitSystem))
    }

    var body: some View {
        PlateCalculatorView(plates: plates)
    }
}
/// A backup written before a reset, waiting to be saved.
private struct ResetBackup: Identifiable {
    let url: URL
    var id: URL { url }
}
#endif

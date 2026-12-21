import SwiftUI
import SenkuCore
import SenkuUI

/// The watchOS entry point.
///
/// Three pages: the plan, the timer, the scale. Rest sits in the middle and is
/// what the app opens on — the page you came for is one you land on, not one
/// you scroll to, and being in the middle means either neighbour is a single
/// swipe away.
///
/// None of them carry a title. A page heading on a watch names what you are
/// already looking at and costs a fifth of the screen to do it — and with the
/// vertical page style, the dots at the edge already say where you are.
///
/// The watch reads the profile; it does not edit it. Until WatchConnectivity
/// lands in Phase 3 this reads the watch's own storage, so the plan tab stays
/// empty until the phone pushes a profile across. The rest timer needs no
/// profile, which is why it is useful on day one.
@main
struct SenkuWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase

    @State private var store = ProfileStore()
    @State private var selection = Tab.opening

    /// What the phone last said about weight. Held here rather than persisted:
    /// the phone owns the log, and a stale copy on the wrist is worth less than
    /// an empty one that fills in the moment the two are together.
    @State private var weight = WeightSummary()

    /// The phone's water figures, and what has been logged here since.
    ///
    /// The pending total is the watch being honest about what it knows: a drink
    /// sent to a sleeping phone is real, and the bottle should show it, but the
    /// phone's own total is the one that counts — so the two are kept apart and
    /// added for display, and the pending figure is dropped the moment a fresh
    /// summary arrives.
    @State private var water = WaterSummary()
    @State private var pendingWaterML: Double = 0

    /// The phone's food figures, and what has been logged here since — the same
    /// arrangement as water, for the same reason.
    @State private var intake = IntakeSummary()
    @State private var pendingProteinG: Double = 0
    @State private var pendingCalories: Double = 0

    /// Dues and this month's spending, read only. Kept on the watch between
    /// launches so the pages are there before the phone answers; nil while
    /// that extra is not added on the phone, and then the page is left out.
    @State private var dues: DuesSummary? = WatchExtrasCache.load(DuesSummary.self, "dues")
    @State private var spend: SpendSummary? = WatchExtrasCache.load(SpendSummary.self, "spend")

    private enum Tab: String, Hashable {
        case rest, plan, weight, water, food, dues, spend

        /// The rest timer, unless a debug build was asked for another page —
        /// which is how the watch screenshots in the README are taken:
        ///
        ///     SIMCTL_CHILD_SENKU_SCREEN=water xcrun simctl launch <watch> pk.Senku.watchkitapp
        static var opening: Tab {
            #if DEBUG
            if let asked = ProcessInfo.processInfo.environment["SENKU_SCREEN"],
               let tab = Tab(rawValue: asked) {
                return tab
            }
            #endif
            return .rest
        }
    }

    init() {
        // Before anything can schedule a rest. Without it the alert is
        // suppressed for arriving while the app is on screen — which, with the
        // runtime session holding the app in front, is every time.
        RestAlerts.installPresenter()

        #if DEBUG
        // Starts a rest of N seconds at launch, so the end of one can be
        // watched from a Mac without a finger on the watch:
        //
        //     xcrun devicectl device process launch --device <watch> \
        //       --console -e SENKU_REST=20 pk.Senku.watchkitapp
        //
        // The landing is the hardest part of this app to observe — it happens
        // on a device you cannot attach a debugger to, seconds after you have
        // stopped looking at it — and it is where a crash hid for months.
        if let seconds = ProcessInfo.processInfo.environment["SENKU_REST"].flatMap(Double.init),
           var timer = try? RestTimer(duration: seconds) {
            timer.start(at: .now)
            RestTimerStore.save(timer)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selection) {
                NavigationStack {
                    planTab
                }
                .tag(Tab.plan)

                NavigationStack {
                    RestTimerView()
                }
                .tag(Tab.rest)

                NavigationStack {
                    WatchWeightView(summary: weight) { weightKG in
                        guard let weighIn = try? WeighIn(date: .now, weightKG: weightKG) else { return }
                        // Sent, not stored. The phone keeps the history; the
                        // watch is a way in to it.
                        ProfileSync.shared.send(weighIn: weighIn)
                        weight.lastWeightKG = weightKG
                        weight.lastLoggedAt = .now
                    }
                }
                .tag(Tab.weight)

                NavigationStack {
                    WatchWaterView(summary: water, pendingML: pendingWaterML) { millilitres in
                        guard let drink = try? WaterEntry(millilitres: millilitres) else { return }
                        ProfileSync.shared.send(drink: drink)
                        pendingWaterML += millilitres
                    }
                }
                .tag(Tab.water)

                NavigationStack {
                    WatchFoodView(
                        summary: intake,
                        pendingProteinG: pendingProteinG,
                        pendingCalories: pendingCalories
                    ) { proteinG, calories in
                        guard let meal = try? IntakeEntry(
                            proteinG: proteinG,
                            enteredCalories: calories > 0 ? calories : nil
                        ), !meal.isEmpty else { return }

                        ProfileSync.shared.send(meal: meal)
                        pendingProteinG += proteinG
                        pendingCalories += calories > 0 ? calories : proteinG * CaloriesPerGram.protein
                    }
                }
                .tag(Tab.food)

                if let spend {
                    NavigationStack {
                        WatchSpendView(summary: spend.isCurrent() ? spend : SpendSummary(currencyCode: spend.currencyCode))
                    }
                    .tag(Tab.spend)
                }

                if let dues {
                    NavigationStack {
                        WatchDuesView(summary: dues)
                    }
                    .tag(Tab.dues)
                }
            }
            .tabViewStyle(.verticalPage)
            .task {
                // Receives the phone's profile. The watch never publishes one:
                // it reads the profile, it does not edit it.
                ProfileSync.shared.start(applying: store)
                ProfileSync.shared.onWeightSummaryReceived { summary in
                    if let summary { weight = summary }
                }
                ProfileSync.shared.onIntakeSummaryReceived { summary in
                    guard let summary else { return }
                    intake = summary
                    // Everything sent so far is now counted on the phone, so
                    // anything still held here would be counted twice.
                    pendingProteinG = 0
                    pendingCalories = 0
                    if !summary.isCurrent() {
                        intake.proteinG = 0
                        intake.calories = 0
                        intake.date = .now
                    }
                }
                ProfileSync.shared.onDuesSummaryReceived { summary in
                    dues = summary
                    WatchExtrasCache.save(summary, "dues")
                }
                ProfileSync.shared.onSpendSummaryReceived { summary in
                    spend = summary
                    WatchExtrasCache.save(summary, "spend")
                }
                ProfileSync.shared.onWaterSummaryReceived { summary in
                    guard let summary else { return }
                    water = summary
                    // The phone has counted everything sent so far, so anything
                    // held here would now be counted twice. A summary from an
                    // earlier day is a different matter: it says nothing about
                    // today, so today's total starts at zero.
                    pendingWaterML = 0
                    if !summary.isCurrent() {
                        water.totalML = 0
                        water.date = .now
                    }
                }

                // And ask, rather than only wait. A profile edited on the phone
                // while this app was closed would otherwise arrive whenever the
                // system got round to it.
                ProfileSync.shared.requestRefresh()
            }
            .onChange(of: scenePhase) { _, phase in
                // Coming back to the app is the moment its numbers are most
                // likely to be out of date.
                if phase == .active { ProfileSync.shared.requestRefresh() }
            }
            .onChange(of: selection) { _, tab in
                // Opening the tab that shows the phone's numbers is the moment
                // to make sure they are the phone's current ones.
                if tab != .rest {
                    ProfileSync.shared.requestRefresh()
                }
            }
            .onOpenURL { url in
                // A complication was pressed. The watch app owns the timer, the
                // haptic and the notification, so the rest is started here
                // rather than in the complication's own process — which cannot
                // do any of those three.
                if RestDeepLink.handle(url) != nil {
                    selection = .rest
                }
            }
        }
    }

    @ViewBuilder
    private var planTab: some View {
        if let profile = store.profile {
            WatchPlanView(plan: profile.plan, unitSystem: profile.unitSystem)
        } else {
            ContentUnavailableView(
                "No profile",
                systemImage: "iphone.gen3",
                description: Text("Set up your profile on iPhone first.")
            )
        }
    }
}

/// The last dues and spending the phone sent, kept on the watch.
private enum WatchExtrasCache {
    static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        UserDefaults.standard.data(forKey: "senku.watch.\(key)").flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    static func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: "senku.watch.\(key)")
        } else {
            UserDefaults.standard.removeObject(forKey: "senku.watch.\(key)")
        }
    }
}

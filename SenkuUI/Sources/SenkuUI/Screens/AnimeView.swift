#if !os(watchOS)
import SwiftUI
import SenkuCore

/// The watch list: what you are watching, what is waiting, what is behind you.
///
/// Anime, K-dramas, films, web series — whatever you keep. It can be split
/// into screens (Anime, Hollywood, Marvel), made under Adjust: the title is the
/// screen you are on, and with two or more it is a menu to switch.
///
/// One search field does titles and genres together, because being asked which
/// kind of thing you are looking for before you look is a question with no good
/// answer — you type "frieren" or you type "fantasy", and the list narrows
/// either way.
public struct AnimeView: View {
    @Bindable private var store: AnimeStore

    @State private var search = ""
    @FocusState private var isTypingSearch: Bool
    /// The list is moving under a finger or a fling.
    @State private var isListScrolling = false
    /// Opens on All, which is the catalogue: the shelves are the front page.
    @State private var status: AnimeStatus?
    /// The widest pill could be, "Completed 999"; every pill is this wide.
    @State private var pillWidth: CGFloat = 0
    /// The room the sign gives the pills.
    @State private var pillRoom: CGFloat = 0
    @State private var sort: AnimeSort = .status
    @State private var reversed = false
    @State private var isSorting = false
    /// A plain list instead of genre shelves, kept across launches.
    @AppStorage("senku.watchlist.listView.v1", store: SenkuStorage.shared) private var prefersList = false
    @State private var editing: AnimeEntry?
    @State private var isAdding = false
    @State private var isAdjusting = false
    @State private var deleting: AnimeEntry?
    @Namespace private var posters
    /// The screen last looked at, kept across launches.
    @AppStorage("senku.watchlist.screen.v1", store: SenkuStorage.shared) private var screenID = ""

    public init(store: AnimeStore) {
        self.store = store
    }

    /// The screen showing — the one last picked, else the first. None until
    /// screens are made, and then the list is everything.
    private var current: WatchScreen? {
        store.screen(UUID(uuidString: screenID)) ?? store.screens.first
    }

    private var shown: [AnimeEntry] {
        let all = store.list(search: search, status: status, screen: current?.id, sort: sort, reversed: reversed)
        // All is what you have started; a search still finds everything.
        guard status == nil, search.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
        return all.filter { $0.status.isStarted }
    }

    public var body: some View {
        Group {
            if store.entries.isEmpty {
                empty
            } else {
                list
            }
        }
        .senkuBottomBarInset()
        // Every collection opens on All.
        .task(id: current?.id) { status = nil }
        .navigationTitle(current.flatMap { $0.name.isEmpty ? nil : $0.name } ?? "Watchlist")
        #if os(iOS)
        // Small from the start once there is a choice of screens: the picker
        // sits where the title would.
        .navigationBarTitleDisplayMode(store.choices.count > 1 ? .inline : .automatic)
        #endif
        .toolbar {
            if store.choices.count > 1 {
                ToolbarItem(placement: .principal) {
                    ScreenPicker(screens: store.choices, current: current?.id) { screenID = $0.uuidString }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { isAdjusting = true } label: {
                    StackedActionLabel("Adjust", symbol: "slider.horizontal.3")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { isAdding = true } label: {
                    StackedActionLabel("Add", symbol: "plus")
                }
            }
        }
        .sheet(isPresented: $isAdding) {
            NavigationStack {
                // Added to the collection you are looking at — none, on Other.
                AnimeEditor(
                    entry: AnimeEntry(
                        title: "",
                        screens: current.flatMap { $0.id == WatchScreen.other.id ? nil : [$0.id] } ?? []
                    ),
                    store: store,
                    isNew: true
                )
            }
        }
        .sheet(isPresented: $isAdjusting) {
            NavigationStack {
                WatchlistAdjustView(store: store)
            }
        }
        .sheet(item: $editing) { entry in
            NavigationStack {
                AnimeEditor(entry: entry, store: store)
            }
            // Grows out of the cover that was tapped, on the shelf.
            .zoomsFrom(entry.id, in: posters)
        }
        .alert(
            "Remove “\(deleting?.title ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Remove", role: .destructive) {
                if let deleting { store.delete(deleting) }
                deleting = nil
            }
            Button("Keep", role: .cancel) { deleting = nil }
        }
    }

    // MARK: - The list

    private var list: some View {
        List {
            Group {
                searchRow
                hangingHeader

                if isCatalogue {
                    ForEach(Array(shelves.enumerated()), id: \.element.title) { index, shelf in
                        CatalogueShelf(
                            title: shelf.title,
                            driftSpeed: 11 + CGFloat(index % 3) * 3,
                            entries: shelf.entries,
                            namespace: posters,
                            tint: tint(for:),
                            onOpen: { editing = $0 },
                            statusMenu: statusMenu(for:)
                        )
                    }
                } else if shown.isEmpty {
                    if search.isEmpty {
                        Text("Nothing here yet")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                } else {
                    ForEach(shown) { entry in
                        Button {
                            editing = entry
                        } label: {
                            row(entry)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                deleting = entry
                            } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                        // The edit made most often, without opening the form for it.
                        .contextMenu { statusMenu(for: entry) }
                    }
                }
            }
            .listRowBackground(Senku.Surface.card)
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .trackingScroll($isListScrolling)
        // The sign and the shelves hold still while the list scrolls or
        // search is being typed, so neither competes with what you're doing.
        .environment(\.watchlistMotionHeld, isListScrolling || isTypingSearch)
    }

    /// Gallery or list, as picked in the sort panel, but only under All. A
    /// status filter is always a list: with a few titles, each repeated on
    /// every genre shelf it names, shelves look broken.
    private var isCatalogue: Bool {
        status == nil && !prefersList && !shown.isEmpty
    }

    /// One shelf per genre, the fullest first. A title sits on every shelf its
    /// genres name, as a book can be in two sections of a shop.
    ///
    /// A genre every title shares is left off — on an Animation collection,
    /// an "Animation" shelf would just be the whole list again — unless it is
    /// the only one there is. Titles with no genre at all go last.
    private var shelves: [(title: String, entries: [AnimeEntry])] {
        let entries = shown
        var order: [String] = []
        var names: [String: String] = [:]
        var byGenre: [String: [AnimeEntry]] = [:]
        var unsorted: [AnimeEntry] = []

        for entry in entries {
            if entry.genres.isEmpty { unsorted.append(entry); continue }
            var seen = Set<String>()
            for genre in entry.genres {
                let key = genre.lowercased()
                guard seen.insert(key).inserted else { continue }
                if names[key] == nil { names[key] = genre; order.append(key) }
                byGenre[key, default: []].append(entry)
            }
        }

        var keys = order.sorted {
            let (a, b) = (byGenre[$0]!.count, byGenre[$1]!.count)
            return a != b ? a > b : names[$0]!.localizedCaseInsensitiveCompare(names[$1]!) == .orderedAscending
        }
        let narrower = keys.filter { byGenre[$0]!.count < entries.count }
        if !narrower.isEmpty { keys = narrower }

        var result = keys.map { (title: names[$0]!, entries: byGenre[$0]!) }
        if !unsorted.isEmpty { result.append((title: "No genre", entries: unsorted)) }
        return result
    }

    @ViewBuilder
    private func statusMenu(for entry: AnimeEntry) -> some View {
        ForEach(AnimeStatus.options(isMovie: entry.isMovie)) { candidate in
            Button {
                store.setStatus(candidate, for: entry.id)
            } label: {
                Label(candidate.title, systemImage: candidate.symbol)
            }
            .disabled(candidate == entry.status)
        }
    }

    /// Statuses only.
    ///
    /// Genres were pills here too, and the row grew a chip for every genre ever
    /// typed until it was a scrolling wall of them. Searching finds a genre in
    /// one gesture; a permanent pill for each is a filter you pay for on every
    /// visit whether or not you use it.
    /// All one width, room for a three-digit count. Centred while they fit;
    /// past that, as many whole pills as fit, scrolling a pill at a time so
    /// none is ever cut at the edge.
    private var filterPills: some View {
        let spacing: CGFloat = 6
        let pills = pillItems
        // A long name may shrink a little, to `shrink` of its size, if that
        // makes room for one more pill across.
        let shrink: CGFloat = 0.8
        let fit = pillWidth > 0 ? max(1, Int((pillRoom + spacing) / (pillWidth * shrink + spacing))) : pills.count
        let across = min(pills.count, fit)
        let width = min(pillWidth, (pillRoom - CGFloat(across - 1) * spacing) / CGFloat(across))

        return ZStack {
            // Measures the widest a pill could be, without showing.
            ZStack {
                ForEach(["All"] + AnimeStatus.allCases.map(\.title), id: \.self) { title in
                    chipText(title, count: "999").fixedSize()
                }
            }
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pillWidth = $0 }

            if pills.count <= fit {
                HStack(spacing: spacing) {
                    ForEach(pills) { chip($0, width: width) }
                }
            } else {
                // Exactly `fit` fill the row, snapped a pill at a time: the
                // row always ends on a whole pill.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: spacing) {
                        ForEach(pills) { chip($0, width: width) }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pillRoom = $0 }
    }

    private struct Pill: Identifiable {
        let id: String
        let title: String
        let count: Int
        let isOn: Bool
        let tint: Color
        let action: () -> Void
    }

    private var pillItems: [Pill] {
        var pills = [Pill(
            id: "all", title: "All",
            count: store.entries.filter { $0.isOn(current?.id) && $0.status.isStarted }.count,
            isOn: status == nil,
            tint: Senku.Palette.protein
        ) { status = nil }]

        // Only statuses with something in them: a "Dropped 0" pill is a tap
        // to an empty list. The chosen one stays even at zero, so it can still
        // be tapped off.
        for candidate in AnimeStatus.allCases where candidate == status || store.count(candidate, on: current?.id) > 0 {
            pills.append(Pill(
                id: candidate.rawValue,
                title: candidate.title,
                count: store.count(candidate, on: current?.id),
                isOn: status == candidate,
                tint: tint(for: candidate)
            ) { status = status == candidate ? nil : candidate })
        }
        return pills
    }

    /// Search, with sort beside it.
    ///
    /// A field of the app's own rather than `.searchable`: the system one
    /// cannot have a button beside it.
    private var searchRow: some View {
        Section {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search by name or genre", text: $search)
                        .focused($isTypingSearch)
                        .submitLabel(.search)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                sortMenu
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowBackground(Color.clear)
        }
    }

    /// The totals card, with the filter pills hung beneath it like a sign on
    /// two ropes, swaying a little as if in a breeze.
    private var hangingHeader: some View {
        let totals = store.totals(on: current?.id)

        return Section {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    total("\(totals.titles)", "titles")
                    Divider().frame(height: 28)
                    total("\(totals.seasons)", "seasons")
                    Divider().frame(height: 28)
                    total("\(totals.episodes)", "episodes")
                }
                .padding(.vertical, 12)
                .background(CardFill.colour, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                HangingSign {
                    filterPills
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private func total(_ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
            Text(label.uppercased())
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// One line, "Watching 12", small enough for four across.
    private func chipText(_ title: String, count: String) -> some View {
        Text("\(title) \(count)")
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
    }

    private func chip(_ pill: Pill, width: CGFloat) -> some View {
        Button(action: pill.action) {
            chipText(pill.title, count: "\(pill.count)")
                .frame(width: width)
                .background(pill.tint.opacity(pill.isOn ? 0.25 : 0.10), in: .capsule)
                .foregroundStyle(pill.isOn ? pill.tint : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private func row(_ entry: AnimeEntry) -> some View {
        HStack(spacing: 12) {
            AnimePoster(url: entry.posterURL, status: entry.status, tint: tint(for: entry.status))

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.primary)

                if !entry.countSummary.isEmpty {
                    Text(entry.countSummary)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }

                if !entry.genres.isEmpty {
                    Text(entry.genres.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            // The rating, as on the covers. The status is left to the filter
            // above and the poster's own mark.
            if let rating = entry.rating {
                CoverRating(rating: rating, isPlain: true)
            }
        }
        .padding(.vertical, 2)
        // Tappable across its width, not only on the text.
        .contentShape(Rectangle())
    }

    /// A small popover: a row of quick switches, then the sort fields.
    private var sortMenu: some View {
        Button { isSorting = true } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Senku.Palette.protein)
                .frame(width: 36, height: 36)
                .background(Senku.Palette.protein.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort and view")
        .popover(isPresented: $isSorting, arrowEdge: .top) {
            sortPanel
                .presentationCompactAdaptation(.popover)
        }
    }

    private var sortPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // Direction as its own switch: picking the chosen field again
                // is a gesture nobody would guess.
                Button {
                    withAnimation(.snappy(duration: 0.25)) { reversed.toggle() }
                } label: {
                    // Both ways shown, the one in use lit.
                    HStack(spacing: 6) {
                        orderArrow(false, isOn: !reversed)
                        orderArrow(true, isOn: reversed)
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(reversed ? "Reversed order" : "Normal order")

                quickSwitch(
                    (prefersList || status != nil) ? "list.bullet" : "square.grid.2x2",
                    label: (prefersList || status != nil) ? "List" : "Gallery",
                    isOn: prefersList || status != nil
                ) { prefersList.toggle() }
                // Only All has a gallery; the other filters are lists.
                .disabled(status != nil)
                .opacity(status != nil ? 0.4 : 1)

            }

            Divider()

            VStack(spacing: 0) {
                ForEach(AnimeSort.allCases) { option in
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { sort = option }
                    } label: {
                        HStack {
                            Text(option.title)
                            Spacer(minLength: 12)
                            if sort == option {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Senku.Palette.protein)
                            }
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(sort == option ? .isSelected : [])
                }
            }
        }
        .padding(12)
        .frame(width: 210)
    }

    private func orderArrow(_ isUp: Bool, isOn: Bool) -> some View {
        HalfArrow(isUp: isUp)
            .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .foregroundStyle(isOn ? Senku.Palette.protein : Color.secondary.opacity(0.4))
            .frame(width: 7, height: 16)
            .scaleEffect(isOn ? 1.12 : 0.92)
            .offset(y: isOn ? (isUp ? -1.5 : 1.5) : 0)
    }

    private func quickSwitch(_ symbol: String, label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity, minHeight: 36)
                .foregroundStyle(isOn ? Senku.Palette.protein : Color.primary)
                .background(
                    (isOn ? Senku.Palette.protein.opacity(0.18) : Color.secondary.opacity(0.12)),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func tint(for status: AnimeStatus) -> Color {
        switch status {
        case .pending: Senku.Palette.info
        case .planned: Color(red: 0.62, green: 0.45, blue: 0.92)   // violet
        case .airing: Senku.Palette.protein
        case .watched: Senku.Palette.carbs
        case .completed: Senku.Palette.surplus
        case .dropped: Senku.Palette.warning
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Nothing on the list", systemImage: "sparkles.tv")
        } description: {
            Text("What you are watching, what you mean to watch, and what you gave up on.")
        } actions: {
            Button("Add a Title") { isAdding = true }
                .buttonStyle(.borderedProminent)
        }
    }
}

/// A poster, or the status mark when there is not one.
///
/// `AsyncImage` does the fetching and the caching, and falls back to the mark
/// on a bad link or no network — which matters more here than it looks, since
/// the URL is typed by hand and half of them will be wrong the first time.
struct AnimePoster: View {
    let url: URL?
    let status: AnimeStatus
    let tint: Color
    var width: CGFloat = 40
    /// Told whether the picture arrived: true once it shows, false for a link
    /// that gave nothing.
    var onLoad: ((Bool) -> Void)? = nil

    private var height: CGFloat { width * 1.45 }   // the usual poster shape

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
                    .onAppear { onLoad?(true) }
            case .failure:
                placeholder
                    .onAppear { onLoad?(false) }
            case .empty where url != nil:
                ZStack {
                    tint.opacity(0.10)
                    ProgressView().controlSize(.mini)
                }
            default:
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            tint.opacity(0.14)
            Image(systemName: status.symbol)
                .font(.system(size: width * 0.42))
                .foregroundStyle(tint)
        }
    }
}

/// Adding or changing one series.
struct AnimeEditor: View {
    @Environment(\.dismiss) private var dismiss

    @State private var entry: AnimeEntry
    @State private var genreText: String
    @State private var detailBySeason: Bool
    /// The link is hidden behind its picture once the picture shows, and
    /// comes back when the picture is tapped to change it.
    @State private var posterLoaded = false
    @State private var isChangingPoster = false
    @State private var lookup = TitleLookup()
    @FocusState private var isTitleFocused: Bool
    @Bindable var store: AnimeStore

    private let isNew: Bool

    init(entry: AnimeEntry, store: AnimeStore, isNew: Bool = false) {
        _entry = State(initialValue: entry)
        _genreText = State(initialValue: entry.genres.joined(separator: ", "))
        _detailBySeason = State(initialValue: entry.isDetailed)
        self.store = store
        self.isNew = isNew
    }

    /// Fills the editor from a suggestion and puts the list away.
    private func pick(_ match: TitleMatch) {
        lookup.picked(match)
        isTitleFocused = false
        withAnimation(.snappy) {
            match.fill(&entry)
            genreText = entry.genres.joined(separator: ", ")
            isChangingPoster = false
        }
        Feedback.control()
    }

    /// The score and its word above a ruler from 1 to 10.
    private var ratingSection: some View {
        let rating = entry.rating
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if let rating {
                        Text("\(rating)")
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(RatingBadge.tint(for: rating))
                            .contentTransition(.numericText(value: Double(rating)))
                    }
                    Text(rating.map { AnimeRating.word(for: $0) } ?? "Not rated")
                        .font(.headline)
                        .foregroundStyle(rating == nil ? Color.secondary : Color.primary)
                    Spacer()
                    if rating != nil {
                        Button("Clear") { withAnimation(.snappy) { entry.rating = nil } }
                            .font(.subheadline)
                            .buttonStyle(.borderless)
                    }
                }

                RatingRuler(rating: $entry.rating)
            }
            .padding(.vertical, 4)
        } header: {
            Text("Your rating")
        }
    }

    /// The model decides, so an import cannot add what the form would refuse.
    /// In no collection is allowed: it shows under Other.
    private var canSave: Bool { entry.isComplete }

    var body: some View {
        Form {
            // First, because it decides whether suggestions are films or shows.
            Section {
                Picker("Kind", selection: $entry.isMovie) {
                    Text("Series").tag(false)
                    Text("Film").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: entry.isMovie) { _, isMovie in
                    if isMovie { entry.status = entry.status.asFilm }
                    if isTitleFocused || !lookup.suggestions.isEmpty {
                        lookup.search(entry.title, isMovie: isMovie, now: true)
                    }
                }
            }

            Section {
                TextField("Title", text: $entry.title)
                    .focused($isTitleFocused)
                    #if os(iOS)
                    .textInputAutocapitalization(.words)
                    #endif
                    .onChange(of: entry.title) { _, title in
                        // Only typing searches: opening a saved title does not.
                        if isTitleFocused { lookup.search(title, isMovie: entry.isMovie) }
                    }
                    .onChange(of: isTitleFocused) { _, focused in
                        if !focused { lookup.clear() }
                    }

                ForEach(lookup.suggestions) { match in
                    Button { pick(match) } label: { TitleSuggestionRow(match: match) }
                        .buttonStyle(.plain)
                }

                if let failure = lookup.failure {
                    Text(failure.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                TextField("Genres, separated by commas", text: $genreText)
                    #if os(iOS)
                    .textInputAutocapitalization(.words)
                    #endif
            }

            Section {
                Picker("Status", selection: $entry.status) {
                    ForEach(AnimeStatus.options(isMovie: entry.isMovie)) { status in
                        Text(status.title).tag(status)
                    }
                }
            }

            screensSection

            episodeSection

            ratingSection

            Section {
                TextField("Notes", text: $entry.note, axis: .vertical)
                    .lineLimit(2...6)
            }

            // Last, because it is the one field that is decoration. Everything
            // above it changes what the list says; this changes how it looks.
            Section {
                HStack(spacing: 14) {
                    AnimePoster(
                        url: entry.posterURL,
                        status: entry.status,
                        tint: Senku.Palette.protein,
                        width: 62,
                        onLoad: { posterLoaded = $0 }
                    )
                    .onTapGesture { withAnimation(.snappy) { isChangingPoster = true } }

                    if isChangingPoster || !posterLoaded || entry.posterURL == nil {
                        TextField("Poster image URL", text: imageBinding, axis: .vertical)
                            .lineLimit(1...3)
                            .font(.footnote)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            #endif
                    } else {
                        Button("Change poster") {
                            withAnimation(.snappy) { isChangingPoster = true }
                        }
                        .font(.subheadline)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.vertical, 2)
                // Typing a link keeps the field open once its picture arrives.
                .onChange(of: entry.imageURL) { _, _ in isChangingPoster = true }
            }

            if !isNew {
                Section {
                    Button(role: .destructive) {
                        store.delete(entry)
                        dismiss()
                    } label: {
                        Text("Remove from list").frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .dismissableKeyboard()
        .navigationTitle(isNew ? "Add a Title" : entry.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(!canSave)
            }
        }
    }

    /// Either a season-by-season breakdown, or one number.
    ///
    /// The toggle is the whole design. Being made to enter four seasons of
    /// episode counts to record "about sixty episodes" is the kind of friction
    /// that stops a list being kept — and being unable to say "season 3 was the
    /// 24-episode one" when you do know it is the kind of omission that makes a
    /// list not worth keeping.
    @ViewBuilder
    private var episodeSection: some View {
        // A film has no seasons to count, so the whole section goes rather than
        // sitting there asking for numbers that do not exist.
        if entry.isMovie {
            EmptyView()
        } else {
        Section {
            Toggle("Count season by season", isOn: $detailBySeason)

            if detailBySeason {
                // Numbered only. A name per season was one more field to fill
                // in for almost no gain; titles saved before are kept in the
                // data, just not shown.
                ForEach($entry.seasons) { $season in
                    HStack(spacing: 12) {
                        Text("Season \(season.number)")
                        Spacer()
                        episodeField($season.episodes)
                        Text("eps")
                            .foregroundStyle(.secondary)
                        Button {
                            entry.seasons.removeAll { $0.id == season.id }
                            renumber()
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove season \(season.number)")
                    }
                }

                Button {
                    entry.seasons.append(
                        AnimeSeason(number: entry.seasons.count + 1, episodes: 12)
                    )
                } label: {
                    Label("Add a season", systemImage: "plus")
                }
            } else {
                Stepper(value: seasonBinding, in: 0...50) {
                    LabeledContent("Seasons", value: "\(entry.seasonCountOverride ?? 0)")
                }
                LabeledContent("Episodes in total") {
                    episodeField(episodeBinding)
                }
            }
        } footer: {
            if entry.isComplete, !entry.countSummary.isEmpty {
                Text(entry.countSummary)
            }
        }
        }
    }

    /// Which screens it shows on — as many as fit it: a film can be Hollywood
    /// and Marvel both.
    @ViewBuilder
    private var screensSection: some View {
        if !store.screens.isEmpty {
            Section {
                // One line however many screens there are: a menu that stays
                // open while you tick, so several can be picked in one go.
                Menu {
                    ForEach(store.screens) { screen in
                        Toggle(screen.name, isOn: Binding(
                            get: { entry.screens.contains(screen.id) },
                            set: { on in
                                if on {
                                    entry.screens.append(screen.id)
                                } else {
                                    entry.screens.removeAll { $0 == screen.id }
                                }
                            }
                        ))
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text("Collections")
                            .foregroundStyle(Color.primary)
                        Spacer()
                        Text(chosenScreens)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                #if os(iOS)
                .menuActionDismissBehavior(.disabled)
                #endif
            }
        }
    }

    /// "Hollywood, Marvel", in the order the screens are kept.
    private var chosenScreens: String {
        let names = store.screens.filter { entry.screens.contains($0.id) }.map(\.name)
        return names.isEmpty ? "None" : names.joined(separator: ", ")
    }

    /// Typed rather than stepped.
    ///
    /// A stepper is right for a season count and wrong for episodes: One Piece
    /// is past a thousand, and reaching it a tap at a time is not a feature.
    /// The keypad gets you there in four.
    private func episodeField(_ value: Binding<Int>) -> some View {
        TextField(
            "0",
            value: value,
            format: .number
        )
        #if os(iOS)
        .keyboardType(.numberPad)
        #endif
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 90)
        .monospacedDigit()
    }

    private var seasonBinding: Binding<Int> {
        Binding(
            get: { entry.seasonCountOverride ?? 0 },
            set: { entry.seasonCountOverride = $0 == 0 ? nil : $0 }
        )
    }

    private var episodeBinding: Binding<Int> {
        Binding(
            get: { entry.totalEpisodes ?? 0 },
            set: { entry.totalEpisodes = $0 == 0 ? nil : $0 }
        )
    }

    private var imageBinding: Binding<String> {
        Binding(
            get: { entry.imageURL ?? "" },
            set: { entry.imageURL = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        )
    }

    private func renumber() {
        for index in entry.seasons.indices {
            entry.seasons[index].number = index + 1
        }
    }

    private func save() {
        entry.title = entry.title.trimmingCharacters(in: .whitespaces)
        entry.genres = genreText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // The toggle decides which count is kept, so the two can never be left
        // disagreeing in storage.
        if detailBySeason {
            entry.totalEpisodes = nil
            entry.seasonCountOverride = nil
        } else {
            entry.seasons = []
        }

        store.save(entry)
        dismiss()
    }
}

/// The title as a dropdown of screens, once there are two to choose between.
///
/// A popover of its own rather than the system title menu, so the screen you
/// are on can be shown in colour rather than with a tick.
private struct ScreenPicker: View {
    let screens: [WatchScreen]
    let current: UUID?
    let pick: (UUID) -> Void

    @State private var isOpen = false
    private let tint = RootView.Tab.anime.tint

    private var title: String {
        let name = screens.first { $0.id == current }?.name ?? ""
        return name.isEmpty ? "Watchlist" : name
    }

    var body: some View {
        Button { isOpen.toggle() } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), choose a collection")
        .popover(isPresented: $isOpen) {
            VStack(spacing: 4) {
                ForEach(screens) { screen in
                    let isOn = screen.id == current
                    Button {
                        pick(screen.id)
                        isOpen = false
                    } label: {
                        Text(screen.name.isEmpty ? "Untitled" : screen.name)
                            .font(.body.weight(isOn ? .semibold : .regular))
                            .foregroundStyle(isOn ? tint : Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(isOn ? tint.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .frame(minWidth: 200)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// The watchlist's settings: the screens it is split into.
struct WatchlistAdjustView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: AnimeStore

    @State private var draft = ""
    @State private var deleting: WatchScreen?

    var body: some View {
        List {
            Group {
                Section {
                    ForEach(store.screens) { screen in
                        HStack(spacing: 12) {
                            Image(systemName: "rectangle.stack")
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            TextField("Name", text: Binding(
                                get: { store.screen(screen.id)?.name ?? "" },
                                set: { store.renameScreen(screen.id, to: $0) }
                            ))
                            .submitLabel(.done)
                            Text("\(store.count(on: screen.id))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { deleting = screen } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                    .onMove { store.moveScreens(from: $0, to: $1) }

                    HStack(spacing: 12) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Senku.Palette.surplus)
                            .frame(width: 22)
                        TextField("New collection", text: $draft)
                            .submitLabel(.done)
                            .onSubmit(add)
                        Button("Add", action: add)
                            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Collections")
                } footer: {
                    if store.screens.isEmpty {
                        Text("The first collection takes everything already on the list.")
                    }
                }

                Section {
                    NavigationLink {
                        TMDBKeySettings()
                    } label: {
                        Label("Title suggestions", systemImage: "text.magnifyingglass")
                    }
                }
            }
            .listRowBackground(Senku.Surface.card)
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("Adjust")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .alert(
            "Delete \u{201C}\(deleting?.name ?? "")\u{201D}?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let deleting { store.deleteScreen(deleting.id) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
    }

    private func add() {
        store.addScreen(draft)
        draft = ""
    }
}
#endif

#if !os(watchOS)
/// One genre's shelf: its name, then its covers in a row that scrolls
/// sideways and settles on a cover.
///
/// Covers tilt and shrink a little as they slide off either edge, the way
/// books on a shelf turn away from you, and press in when held.
private struct CatalogueShelf<Menu: View>: View {
    let title: String
    /// Points a second the shelf creeps along by itself when left alone.
    let driftSpeed: CGFloat
    let entries: [AnimeEntry]
    let namespace: Namespace.ID
    let tint: (AnimeStatus) -> Color
    let onOpen: (AnimeEntry) -> Void
    @ViewBuilder let statusMenu: (AnimeEntry) -> Menu

    @State private var appeared = false

    private let coverWidth: CGFloat = 112

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(.title3.weight(.bold))
                    Text("\(entries.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.horizontal, 20)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            Button { onOpen(entry) } label: { cover(entry) }
                                .buttonStyle(CoverPress())
                                .contextMenu { statusMenu(entry) }
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.86)
                                        .opacity(phase.isIdentity ? 1 : 0.55)
                                        .rotation3DEffect(
                                            .degrees(phase.value * -18),
                                            axis: (x: 0, y: 1, z: 0),
                                            perspective: 0.6
                                        )
                                }
                                // Covers deal in from the right on first sight,
                                // one after another.
                                .offset(x: appeared ? 0 : 40)
                                .opacity(appeared ? 1 : 0)
                                .animation(
                                    .spring(response: 0.5, dampingFraction: 0.8)
                                        .delay(Double(min(index, 6)) * 0.05),
                                    value: appeared
                                )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                }
                // No snapping to covers: it would round the slow drift
                // below into a jump from one cover to the next.
                .drifting(speed: driftSpeed)
                // Covers run to the screen's edges rather than stopping at the
                // card's, as a shelf runs on past the frame.
                .scrollClipDisabled()
            }
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .onAppear { appeared = true }
        }
        .listSectionSeparator(.hidden)
        .fullWidth()
    }

    private func cover(_ entry: AnimeEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            AnimePoster(url: entry.posterURL, status: entry.status, tint: tint(entry.status), width: coverWidth)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
                .overlay(alignment: .bottom) {
                    if let rating = entry.rating {
                        CoverRating(rating: rating)
                            .padding(.bottom, 6)
                    }
                }
                .zoomSource(entry.id, in: namespace)

            Text(entry.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
        }
        .frame(width: coverWidth)
        .contentShape(Rectangle())
    }
}

/// Pressed in and dimmed while held, sprung back on release.
private struct CoverPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private extension View {
    /// A section without the inset list's side margins, so a shelf can run
    /// to the screen's edges. The rows clip to the section, so without this
    /// the last cover was cut off a margin short of the edge.
    @ViewBuilder
    func fullWidth() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            listSectionMargins(.horizontal, 0)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// The zoom from a cover into its sheet, where the system has it (iOS 18).
    @ViewBuilder
    func zoomSource(_ id: UUID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func zoomsFrom(_ id: UUID, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
        #else
        self
        #endif
    }
}
#endif

#if !os(watchOS)
/// A rating on a cover: the number, in its colour, on a dark pill that reads
/// over any poster.
struct RatingBadge: View {
    let rating: Int

    /// Red for the bottom, violet, blue, green, and gold kept for a 10 alone.
    /// Amber was the middle once, and beside gold the two read as one colour.
    static let violet = Color(red: 0.62, green: 0.45, blue: 0.92)

    static func tint(for rating: Int) -> Color {
        switch rating {
        case ...3: Senku.Palette.warning
        case 4...5: violet
        case 6...7: Senku.Palette.protein
        case 8...9: Senku.Palette.surplus
        default: Senku.Palette.saiyan
        }
    }

    var body: some View {
        Text("\(rating)")
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Self.tint(for: rating))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.black.opacity(0.72), in: .capsule)
            .overlay(Capsule().stroke(Self.tint(for: rating).opacity(0.6), lineWidth: 1))
            .accessibilityLabel("Rated \(rating), \(AnimeRating.word(for: rating))")
    }
}
#endif

#if !os(watchOS)
/// A rating on a catalogue cover, centred at the foot: the score large in
/// gold, a star over a small "/10" beside it.
struct CoverRating: View {
    let rating: Int
    /// Bare: no glass and no outline, larger — for the list, where it sits
    /// on the plain row rather than on a poster.
    var isPlain = false

    private let gold = Senku.Palette.saiyan
    private var scale: CGFloat { isPlain ? 1.3 : 1 }

    var body: some View {
        let figure = HStack(alignment: .bottom, spacing: 0) {
            Text("\(rating)")
                .font(.system(size: 25 * scale, weight: .heavy, design: .rounded))
                .monospacedDigit()
            // Tucked against the number: a "/10" one space off read as a
            // separate thing.
            VStack(alignment: .leading, spacing: -1) {
                Image(systemName: "star.fill")
                    .font(.system(size: 7 * scale, weight: .bold))
                    .padding(.leading, 1)
                Text("/10")
                    .font(.system(size: 8 * scale, weight: .bold, design: .rounded))
                    .fixedSize()
            }
            .padding(.bottom, 4 * scale)
        }
        .foregroundStyle(gold)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rated \(rating) out of 10, \(AnimeRating.word(for: rating))")

        if isPlain {
            figure
        } else {
            figure
                .padding(.horizontal, 9)
                .padding(.vertical, 1)
                .glassCapsule()
                .overlay(Capsule().stroke(gold.opacity(0.45), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        }
    }
}
#endif

#if !os(watchOS)
private extension View {
    /// Liquid glass where the system has it, frosted glass before; darkened a
    /// touch either way so gold stays readable on a bright poster.
    @ViewBuilder
    func glassCapsule() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(.black.opacity(0.6)), in: .capsule)
        } else {
            background(.ultraThinMaterial.opacity(0.9), in: .capsule)
                .background(.black.opacity(0.3), in: .capsule)
        }
        #else
        background(.ultraThinMaterial, in: .capsule)
        #endif
    }
}
#endif

#if !os(watchOS)
/// A rating scale drawn like a ruler: a gold track filled to the score, a
/// tick and a number under each point, and a glass thumb that snaps to them.
/// Drag along it or tap a point.
struct RatingRuler: View {
    @Binding var rating: Int?
    /// Counts finger lifts, to tap once when a rating is set.
    @State private var settled = 0

    private let points = Array(AnimeRating.range)
    /// The rating colours from 1 to 10, as a gradient along the track.
    static let spectrum: [Color] = [
        Senku.Palette.warning, RatingBadge.violet, Senku.Palette.protein,
        Senku.Palette.surplus, Senku.Palette.saiyan,
    ]
    /// Room at each end for half the thumb.
    private let inset: CGFloat = 22
    private let trackY: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let usable = max(1, geo.size.width - inset * 2)
            let x = { (value: Int) -> CGFloat in
                inset + usable * CGFloat(value - 1) / CGFloat(points.count - 1)
            }

            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.22))
                    .frame(width: geo.size.width - inset * 2 + 8, height: 8)
                    .position(x: geo.size.width / 2, y: trackY)

                if let rating {
                    // The whole scale's colours, red through to gold, shown as
                    // far as the score: a higher score uncovers more of them.
                    let full = geo.size.width - inset * 2 + 8
                    Capsule()
                        .fill(LinearGradient(colors: Self.spectrum, startPoint: .leading, endPoint: .trailing))
                        .frame(width: full, height: 8)
                        .mask(alignment: .leading) {
                            Capsule().frame(width: x(rating) - inset + 8)
                        }
                        .position(x: geo.size.width / 2, y: trackY)
                }

                ForEach(points, id: \.self) { value in
                    let isOn = value == rating
                    let reached = value <= (rating ?? 0)
                    let colour = reached ? RatingBadge.tint(for: value) : Color.secondary
                    Rectangle()
                        .fill(colour.opacity(reached ? 1 : 0.7))
                        .frame(width: 1.5, height: 6)
                        .position(x: x(value), y: trackY + 13)
                    Text("\(value)")
                        .font(.system(size: isOn ? 15 : 13, weight: isOn ? .heavy : .semibold, design: .rounded))
                        .foregroundStyle(colour)
                        .position(x: x(value), y: trackY + 30)
                }

                if let rating {
                    Capsule()
                        .fill(.clear)
                        .frame(width: 46, height: 30)
                        .rulerThumbGlass()
                        .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 1))
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                        .position(x: x(rating), y: trackY)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let fraction = (drag.location.x - inset) / usable
                        let value = Int((fraction * CGFloat(points.count - 1)).rounded()) + 1
                        let clamped = AnimeRating.clamped(value)
                        if clamped != rating {
                            withAnimation(.snappy(duration: 0.18)) { rating = clamped }
                        }
                    }
                    .onEnded { _ in settled += 1 }
            )
        }
        .frame(height: 60)
        // A tick for every point passed, and a firmer tap when the finger
        // lifts, heavier the higher the score; a 10 gets a little celebration.
        .sensoryFeedback(.selection, trigger: rating)
        .sensoryFeedback(trigger: settled) { _, _ in
            guard let rating else { return nil }
            if rating == AnimeRating.range.upperBound { return .success }
            return .impact(weight: rating >= 8 ? .heavy : rating >= 4 ? .medium : .light)
        }
        .accessibilityElement()
        .accessibilityLabel("Your rating")
        .accessibilityValue(rating.map { "\($0), \(AnimeRating.word(for: $0))" } ?? "Not rated")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rating = AnimeRating.clamped((rating ?? 0) + 1)
            case .decrement: rating = rating.map { AnimeRating.clamped($0 - 1) }
            @unknown default: break
            }
        }
    }
}

private extension View {
    /// The thumb: clear glass where the system has it, frosted before.
    @ViewBuilder
    func rulerThumbGlass() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .capsule)
        } else {
            background(.ultraThinMaterial, in: .capsule)
        }
        #else
        background(.ultraThinMaterial, in: .capsule)
        #endif
    }
}
#endif

#if !os(watchOS)
/// The colour of a list's cards, for one drawn by hand.
enum CardFill {
    static var colour: Color { Senku.Surface.card }
}

/// A card hung on two ropes from whatever is above it, swinging gently.
///
/// The ropes are tied to fixed points on the support and drawn to wherever
/// the card's corners have swung to, so they stretch and lean with it rather
/// than lifting off the support. The card swings like a pendulum — a little
/// sideways, a little tilt — on two slow waves of different lengths so the
/// motion never quite repeats. Still, with Reduce Motion on.
struct HangingSign<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.watchlistMotionHeld) private var isHeld

    private let ropeLength: CGFloat = 18
    /// How far in from each side the ropes hang.
    private let ropeInset: CGFloat = 44

    var body: some View {
        // 30 frames a second: the swing is slow enough that more is wasted.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || isHeld)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let wave = reduceMotion ? 0 : sin(t * 0.9) + 0.25 * sin(t * 2.3 + 1)
            let angle = wave * 1.2          // degrees of tilt
            let drift = CGFloat(wave) * 3   // points of sideways swing

            VStack(spacing: 0) {
                Color.clear.frame(height: ropeLength)
                content
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CardFill.colour, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 8)
                    .rotationEffect(.degrees(angle), anchor: .top)
                    .offset(x: drift)
                    // Narrower than the card above and clear of the row's
                    // edges, so a corner swinging down or out is never cut off
                    // by the list, and it reads as hanging in front.
                    .padding(.horizontal, 10)
                    .padding(.bottom, 18)
            }
            .overlay(alignment: .top) {
                ropes(angle: angle, drift: drift)
                    .allowsHitTesting(false)
            }
        }
    }

    private func ropes(angle: Double, drift: CGFloat) -> some View {
        Canvas { context, size in
            let width = size.width
            let radians = angle * .pi / 180
            let colour = Color.secondary.opacity(0.55)

            for x in [ropeInset, width - ropeInset] {
                let anchor = CGPoint(x: x, y: 0)
                // Where this corner of the card has swung to: turned about the
                // card's top centre, then carried sideways.
                let fromCentre = x - width / 2
                let end = CGPoint(
                    x: width / 2 + drift + fromCentre * cos(radians),
                    y: ropeLength + fromCentre * sin(radians)
                )

                var rope = Path()
                rope.move(to: anchor)
                rope.addLine(to: end)
                context.stroke(rope, with: .color(colour), lineWidth: 1.5)

                context.fill(
                    Path(ellipseIn: CGRect(x: anchor.x - 2.5, y: anchor.y - 1, width: 5, height: 5)),
                    with: .color(Color.secondary.opacity(0.7))
                )
                context.stroke(
                    Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)),
                    with: .color(Color.secondary.opacity(0.7)),
                    lineWidth: 1.5
                )
            }
        }
        .frame(height: ropeLength + 8)
    }
}

extension EnvironmentValues {
    /// The watchlist is being scrolled or searched: its moving parts wait.
    @Entry var watchlistMotionHeld = false
}

private extension View {
    /// Notes whether a scroll view is moving; nothing before iOS 18, which
    /// cannot say.
    @ViewBuilder
    func trackingScroll(_ isScrolling: Binding<Bool>) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            onScrollPhaseChange { _, phase in isScrolling.wrappedValue = phase != .idle }
        } else {
            self
        }
    }

    /// Lets a shelf creep along by itself; nothing before iOS 18, which lacks
    /// the scroll position it needs.
    @ViewBuilder
    func drifting(speed: CGFloat) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            modifier(ShelfDrift(speed: speed))
        } else {
            self
        }
    }
}

/// A shelf that moves slowly on its own while nobody is touching it, to one
/// end and back again. A touch stops it where it is; it starts again a few
/// seconds after the scroll comes to rest, from wherever that left it.
@available(iOS 18.0, macOS 15.0, *)
private struct ShelfDrift: ViewModifier {
    let speed: CGFloat

    @State private var position = ScrollPosition(edge: .leading)
    @State private var offset: CGFloat = 0
    @State private var maxOffset: CGFloat = 0
    @State private var direction: CGFloat = 1
    @State private var isTouching = false
    @State private var resumeAt = Date.now.addingTimeInterval(1.5)
    @State private var isHeld = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.watchlistMotionHeld) private var heldByList

    func body(content: Content) -> some View {
        content
            .onChange(of: heldByList, initial: true) { _, held in
                isHeld = held
                if !held { resumeAt = max(resumeAt, .now.addingTimeInterval(1)) }
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentSize.width - geometry.containerSize.width
            } action: { _, overflow in
                maxOffset = max(0, overflow)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x
            } action: { _, x in
                if isTouching { offset = x }
            }
            .onScrollPhaseChange { _, phase in
                isTouching = phase != .idle
                if phase == .idle { resumeAt = .now.addingTimeInterval(3) }
            }
            .task(id: reduceMotion) {
                guard !reduceMotion else { return }
                var last = Date.now
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(33))
                    let now = Date.now
                    let step = now.timeIntervalSince(last)
                    last = now
                    guard !isTouching, !isHeld, now >= resumeAt, maxOffset > 0 else { continue }

                    offset += direction * speed * step
                    if offset >= maxOffset { offset = maxOffset; direction = -1 }
                    if offset <= 0 { offset = 0; direction = 1 }
                    position.scrollTo(x: offset)
                }
            }
    }
}
/// An arrow with a head on one side only, as in a sort icon. Down sits on the
/// left and up on the right, each barb pointing outwards.
private struct HalfArrow: Shape {
    let isUp: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let head = rect.width
        if isUp {
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + head, y: rect.minY + head))
        } else {
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.maxY - head))
        }
        return path
    }
}

#endif

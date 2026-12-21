#if !os(watchOS)
import SwiftUI
import SenkuCore

/// One day of the plan: its name, the muscles it is for, and the movements.
///
/// The coverage section is the reason this screen is worth opening. Picking
/// exercises from a list is a task any app can offer; saying "that is 54% of a
/// back, and the half you are missing is lats" is the thing Senku knows how to
/// do, and it belongs next to the choice rather than in a report afterwards.
struct SplitDayEditor: View {
    @Environment(\.dismiss) private var dismiss

    @State private var day: SplitDay
    @Bindable private var store: TrainingPlanStore
    @Bindable private var library: ExerciseLibrary

    private let isNew: Bool

    @State private var adding: WorkoutGroup?
    @State private var info: Exercise?
    /// The exercise whose sets and reps are being set.
    @State private var targeting: Exercise?
    /// Adding from outside the day's muscles, through the Other card.
    @State private var isAddingOther = false

    init(
        day: SplitDay,
        store: TrainingPlanStore,
        library: ExerciseLibrary,
        isNew: Bool = false
    ) {
        _day = State(initialValue: day)
        self.store = store
        self.library = library
        self.isNew = isNew
    }

    private var exercises: [Exercise] {
        day.exerciseIDs.compactMap { library.exercise($0) }
    }

    private var addTitle: String {
        let name = day.name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Add Exercise" : "Add to \(name)"
    }

    private var planTarget: RepTarget { store.plan.target }

    /// "3 × 8–12", and whether it is the exercise's own or the plan's.
    private func target(of exercise: Exercise) -> (text: String, isOwn: Bool) {
        let own = day.targets[exercise.id]
        return ((own ?? planTarget).text, own != nil)
    }

    private func remove(_ exercise: Exercise) {
        day.exerciseIDs.removeAll { $0 == exercise.id }
        day.targets[exercise.id] = nil
    }

    private var canSave: Bool {
        !day.name.trimmingCharacters(in: .whitespaces).isEmpty && !day.groups.isEmpty
    }

    var body: some View {
        Form {
            nameSection
            groupSection

            if !day.groups.isEmpty {
                coverageSection
                otherSection
            }
        }
        .navigationTitle(isNew ? "New Day" : day.name)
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
        .sheet(item: $adding) { group in
            NavigationStack {
                ExercisePicker(
                    library: library,
                    hidden: Set(day.exerciseIDs),
                    within: group,
                    deletionRefusal: deletionRefusal
                ) { exercise in
                    day.exerciseIDs.append(exercise.id)
                    adding = nil
                }
                // The day, not the group: the picker opens on the group but
                // can leave it, and "Add to Legs" over a page of biceps would
                // be wrong. The group is still named by the glyph in the list.
                .navigationTitle(addTitle)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseButton { adding = nil }
                    }
                }
            }
        }
        .sheet(isPresented: $isAddingOther) {
            NavigationStack {
                // Unfenced, and opening on the groups: what goes here is by
                // definition from a muscle the day did not pick.
                ExercisePicker(
                    library: library,
                    hidden: Set(day.exerciseIDs),
                    deletionRefusal: deletionRefusal
                ) { exercise in
                    day.exerciseIDs.append(exercise.id)
                    isAddingOther = false
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        CloseButton { isAddingOther = false }
                    }
                }
            }
        }
        .sheet(item: $targeting) { exercise in
            NavigationStack {
                ExerciseTargetEditor(
                    name: exercise.name,
                    plan: planTarget,
                    own: day.targets[exercise.id]
                ) { chosen in
                    day.targets[exercise.id] = chosen
                    targeting = nil
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $info) { exercise in
            NavigationStack {
                ExerciseContribution(
                    exercise: exercise,
                    within: exercises,
                    groups: day.groups,
                    catalogue: library.catalogue,
                )
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Sections

    private var nameSection: some View {
        Section {
            TextField("Name", text: $day.name, prompt: Text("Pull"))
                #if os(iOS)
                .textInputAutocapitalization(.words)
                #endif
        } header: {
            Text("Call it something")
        }
    }

    /// The groups as a wrapping row of glyphs, tapped to include.
    ///
    /// Multi-select and order-free: "chest and triceps" is the same day as
    /// "triceps and chest", and making it a list with checkmarks would spend a
    /// screenful on words the icons already say.
    private var groupSection: some View {
        Section {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 74), spacing: 10)],
                spacing: 10
            ) {
                ForEach(library.catalogue.workoutGroups) { group in
                    groupTile(group)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Muscles this day is for")
        }
    }

    private func groupTile(_ group: WorkoutGroup) -> some View {
        let isOn = day.groups.contains(group)

        return Button {
            if isOn {
                day.groups.removeAll { $0 == group }
            } else {
                day.groups.append(group)
            }
        } label: {
            VStack(spacing: 4) {
                GroupGlyph(group: group, size: 30)
                Text(group.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isOn ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(group.tint.opacity(isOn ? 0.22 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(group.tint.opacity(isOn ? 0.9 : 0), lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group.title)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    /// What this day trains, and — since there is no separate list any more —
    /// where its exercises are added and removed.
    ///
    /// One section rather than two. A flat list above the coverage said the
    /// same names twice and answered the less interesting question: "what is in
    /// this day" is a list anyone can keep in their head, while "what does it
    /// train, and which movement is doing it" is the thing worth a screen. So
    /// the muscles are the structure and the exercises live inside them.
    private var coverageSection: some View {
        ForEach(day.groups) { group in
            let picked = MuscleCoverage.contributors(
                among: exercises,
                to: group,
                in: library.catalogue
            )
            let suggestions = MuscleCoverage.suggestions(
                for: group,
                given: exercises,
                in: library.catalogue,
                limit: 2
            )

            Section {
                CoverageRow(
                    coverage: MuscleCoverage.of(exercises, for: group, in: library.catalogue),
                    contributors: picked,
                    target: target(of:),
                    onInspect: { info = $0 },
                    onTarget: { targeting = $0 },
                    onRemove: { exercise in
                        // Removed from the day, not from this muscle: an
                        // exercise listed under two groups is one entry, and
                        // pretending otherwise would let the same tap mean
                        // different things in different rows.
                        remove(exercise)
                    },
                    onAdd: { adding = group }
                )
            }

            // Suggestions sit outside the card on purpose. What is in the card
            // is the day as it stands; a suggestion is a thing the app is
            // offering, and giving it the same white ground would make Senku's
            // opinion look like your own choices.
            if !suggestions.isEmpty {
                Section {
                    SuggestionStrip(group: group, suggestions: suggestions) { exercise in
                        day.exerciseIDs.append(exercise.id)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
                #if os(iOS)
                .listSectionSpacing(.compact)
                #endif
            }
        }
    }

    /// Exercises in the day that none of its muscles account for, and the way
    /// to add one — a forearm finisher on leg day.
    ///
    /// Always there, so the way in is always there. It also catches the case
    /// that made it necessary: pick a chest day, add dips, then remove chest
    /// from the day's muscles. Without a home of their own those exercises
    /// would simply stop being drawn — still in the day, still on the
    /// checklist, and impossible to get rid of from the one screen that is
    /// supposed to manage them.
    private var otherSection: some View {
        let covered = Set(
            day.groups.flatMap { group in
                MuscleCoverage.contributors(among: exercises, to: group, in: library.catalogue)
                    .map(\.exercise.id)
            }
        )
        let others = exercises.filter { !covered.contains($0.id) }

        return Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                    Text("Other")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }

                if others.isEmpty {
                    Text("Anything from outside this day’s muscles.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ForEach(others) { exercise in
                    HStack(spacing: 8) {
                        Button {
                            remove(exercise)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(exercise.name)")

                        Button {
                            info = exercise
                        } label: {
                            HStack(spacing: 8) {
                                Text(exercise.name)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        let aim = target(of: exercise)
                        TargetChip(text: aim.text, isOwn: aim.isOwn, tint: exercise.workoutGroup.tint) {
                            targeting = exercise
                        }
                    }
                }

                HStack {
                    Spacer()
                    Button {
                        isAddingOther = true
                    } label: {
                        Label("Exercise", systemImage: "plus")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.secondary.opacity(0.15), in: .capsule)
                            .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add an exercise from another muscle group")
                }
                .padding(.top, 2)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Actions

    private func save() {
        day.name = day.name.trimmingCharacters(in: .whitespaces)
        if isNew {
            store.add(day)
        } else {
            store.update(day)
        }
        dismiss()
    }

    /// Deleting an exercise the plan names would leave a checklist row nothing
    /// can label — so it is refused rather than cascaded. Records are a
    /// different matter and are guarded separately, on the PR page.
    private func deletionRefusal(_ exercise: Exercise) -> String? {
        if day.exerciseIDs.contains(exercise.id) {
            return "“\(exercise.name)” is in this day. Remove it from the list first."
        }
        guard store.isUsed(exercise: exercise.id) else { return nil }
        return "“\(exercise.name)” is in another day of your plan. Take it out there first."
    }
}

/// One group's coverage: the number, the bar, and the way to improve it.
private struct CoverageRow: View {
    let coverage: MuscleCoverage
    let contributors: [(exercise: Exercise, fraction: Double)]
    let target: (Exercise) -> (text: String, isOwn: Bool)
    let onInspect: (Exercise) -> Void
    let onTarget: (Exercise) -> Void
    let onRemove: (Exercise) -> Void
    let onAdd: () -> Void

    private var tint: Color { coverage.group.tint }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                GroupGlyph(group: coverage.group, size: 22)
                Text(coverage.group.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(coverage.percentage)%")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }

            ProgressView(value: coverage.fraction)
                .tint(tint)

            // The exercises doing the work, under the muscle they work — a
            // triceps movement that trains chest is listed here too, which is
            // the only way the number above adds up to what is shown.
            ForEach(contributors, id: \.exercise.id) { entry in
                HStack(spacing: 8) {
                    Button {
                        onRemove(entry.exercise)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(entry.exercise.name)")

                    Button {
                        onInspect(entry.exercise)
                    } label: {
                        HStack(spacing: 8) {
                            Text(entry.exercise.name)
                                .font(.subheadline)
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)

                            Spacer(minLength: 8)
                            Text("\(Int((entry.fraction * 100).rounded()))%")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    let aim = target(entry.exercise)
                    TargetChip(text: aim.text, isOwn: aim.isOwn, tint: tint) {
                        onTarget(entry.exercise)
                    }
                }
            }

            if !coverage.gaps.isEmpty {
                Text("Missing: " + coverage.gaps.map(\.name).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Bottom right, in the muscle's own colour: the action belongs to
            // this card and to no other, and a full-width row would have read
            // as a list item rather than as this group's button.
            HStack {
                Spacer()
                Button(action: onAdd) {
                    Label("Exercise", systemImage: "plus")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(tint.opacity(0.18), in: .capsule)
                        .foregroundStyle(tint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add an exercise to \(coverage.group.title)")
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }
}

/// What the app would add next, offered outside the card.
private struct SuggestionStrip: View {
    let group: WorkoutGroup
    let suggestions: [(exercise: Exercise, gain: Double)]
    let onAdd: (Exercise) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(suggestions, id: \.exercise.id) { suggestion in
                Button {
                    onAdd(suggestion.exercise)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text(suggestion.exercise.name)
                            .lineLimit(1)
                        Text("+\(Int((suggestion.gain * 100).rounded()))%")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                    }
                    .font(.caption.weight(.medium))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(group.tint)
            }
        }
        .padding(.top, 2)
    }
}

/// What one exercise is doing for this day.
///
/// The marginal figure rather than the raw contribution: a second flat press
/// looks substantial on its own and adds almost nothing after the first, and
/// someone deciding what to cut needs the second number, not the first.
private struct ExerciseContribution: View {
    @Environment(\.dismiss) private var dismiss

    let exercise: Exercise
    let within: [Exercise]
    let groups: [WorkoutGroup]
    let catalogue: ExerciseCatalogue

    var body: some View {
        List {
            Group {
                Section {
                    Text(exercise.name).font(.headline)
                    if !exercise.description.isEmpty {
                        Text(exercise.description)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Equipment", value: exercise.equipment.title)
                }

                Section {
                    ForEach(groups) { group in
                        let marginal = MuscleCoverage.marginalValue(
                            of: exercise,
                            within: within,
                            for: group,
                            in: catalogue
                        )
                        LabeledContent(group.title) {
                            Text(marginal < 0.005 ? "nothing it does not already have" : "\(Int((marginal * 100).rounded()))%")
                                .foregroundStyle(marginal < 0.005 ? .secondary : .primary)
                        }
                    }
                } header: {
                    Text("Dropping this would cost")
                }

                Section {
                    ForEach(exercise.targetMuscles, id: \.self) { muscle in
                        Text(muscle)
                    }
                } header: {
                    Text("Trains")
                } footer: {
                    if exercise.isCustom {
                        Text("You classified this exercise, so these figures rest on your own reading of it rather than on the catalogue.")
                    }
                }
            }
            .listRowBackground(Senku.Surface.card)
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("Contribution")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                CloseButton { dismiss() }
            }
        }
    }
}

/// An exercise's sets and reps on a day, as a chip: grey when it is the plan's,
/// in the muscle's colour when the exercise has its own.
private struct TargetChip: View {
    let text: String
    let isOwn: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background((isOwn ? tint : Color.secondary).opacity(isOwn ? 0.18 : 0.12), in: .capsule)
                .foregroundStyle(isOwn ? tint : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOwn ? "Target \(text), set for this exercise" : "Target \(text), the plan's")
    }
}

/// Sets and reps for one exercise on one day.
///
/// Starts from what it uses now — its own, or the plan's — so the common edit,
/// one figure, is one tap. "Use the plan's" takes its own away again, so a
/// later change to the plan reaches it.
struct ExerciseTargetEditor: View {
    let name: String
    let plan: RepTarget
    let own: RepTarget?
    let onDone: (RepTarget?) -> Void

    @State private var sets: Int
    @State private var reps: Int
    @State private var maxReps: Int

    init(name: String, plan: RepTarget, own: RepTarget?, onDone: @escaping (RepTarget?) -> Void) {
        self.name = name
        self.plan = plan
        self.own = own
        self.onDone = onDone
        let start = own ?? plan
        _sets = State(initialValue: start.sets)
        _reps = State(initialValue: start.reps)
        _maxReps = State(initialValue: start.topReps)
    }

    private var chosen: RepTarget { RepTarget(sets: sets, reps: reps, maxReps: maxReps) }

    var body: some View {
        Form {
            RepTargetFields(sets: $sets, reps: $reps, maxReps: $maxReps)

            if own != nil {
                Section {
                    Button("Use the plan’s, \(plan.text)") { onDone(nil) }
                }
            }
        }
        .navigationTitle(name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { onDone(own) }
            }
            ToolbarItem(placement: .confirmationAction) {
                // The same numbers as the plan's are no exercise target at
                // all: saved as one, a later change to the plan would pass it by.
                Button("Done") { onDone(chosen == plan ? nil : chosen) }
                    .fontWeight(.semibold)
            }
        }
    }
}

/// Sets, then reps as a range: the bottom, and how high it goes. A top equal
/// to the bottom is one figure, "3 × 10".
struct RepTargetFields: View {
    @Binding var sets: Int
    @Binding var reps: Int
    @Binding var maxReps: Int
    var header: String? = nil

    var body: some View {
        Section {
            Stepper(value: $sets, in: RepTarget.setRange) {
                LabeledContent("Sets", value: "\(sets)")
            }
            Stepper(value: Binding(
                get: { reps },
                set: { reps = $0; maxReps = max(maxReps, $0) }
            ), in: RepTarget.repRange) {
                LabeledContent("Reps Min", value: "\(reps)")
            }
            Stepper(value: $maxReps, in: reps...RepTarget.repRange.upperBound) {
                LabeledContent("Reps Max", value: maxReps == reps ? "—" : "\(maxReps)")
            }
        } header: {
            // What the range does, behind an ⓘ rather than under the fields.
            HStack(spacing: 4) {
                Text(header ?? "Target")
                InfoButton("• Hit Max on every set: go heavier.\n• Fall under Min on most sets: go lighter.")
            }
        }
    }
}
#endif

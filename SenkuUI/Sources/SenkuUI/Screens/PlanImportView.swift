#if !os(watchOS)
import SwiftUI
import SenkuCore
import UniformTypeIdentifiers

/// Bringing in a plan from somewhere else: a programme in a spreadsheet, a PDF
/// from a coach, a list in Notes.
///
/// Importing comes first, because most visits are a return with the file in
/// hand. Below it, the ways to get one from an AI: a prompt to make a plan, a
/// prompt to convert one, and the skill, published on its own for AIs that
/// take skills. The prompts are built from this app's own catalogue and your
/// own exercises when you ask for them, so neither can be out of date.
struct PlanImportView: View {
    @Bindable var store: TrainingPlanStore
    @Bindable var library: ExerciseLibrary

    @State private var isPicking = false
    @State private var preview: PlanImportPreview?
    @State private var failure: String?
    @State private var files: (make: URL, convert: URL)?
    @State private var copied = false
    @State private var imported: String?
    @State private var converter: Converter = .make
    @AppStorage("senku.planImport.chat.v1", store: SenkuStorage.shared)
    private var chat: PlanConverter.Chat = .claude
    @Environment(\.openURL) private var openURL

    enum Converter: String, CaseIterable, Identifiable {
        case make, convert, skill

        var id: String { rawValue }

        var title: String {
            switch self {
            case .make: "Generate"
            case .convert: "Convert"
            case .skill: "AI skill"
            }
        }

        var subtitle: String {
            switch self {
            case .make: "Generate a new workout plan using any AI chat"
            case .convert: "Convert a plan you already have using any AI chat"
            case .skill: "Use the skill to generate or convert the workout plan"
            }
        }

        var steps: [String] {
            switch self {
            case .make: [
                "Ask Claude, ChatGPT or Gemini, or copy the prompt into any AI chat.",
                "Answer its questions.",
                "Import the .json it gives you.",
            ]
            case .convert: [
                "Ask Claude, ChatGPT or Gemini, or copy the prompt into any AI chat.",
                "Attach your plan: PDF, Excel, Word, a photo or text.",
                "Import the .json it gives you.",
            ]
            case .skill: [
                "Open the skill page and download senku-plan.zip.",
                "Install it in your AI. The page shows how.",
                "Type /senku-plan, then ask for a plan or attach yours.",
                "Import the .json it gives you.",
            ]
            }
        }
    }

    var body: some View {
        List {
            Group {
                Section {
                    Button {
                        isPicking = true
                    } label: {
                        Label("Import plan (.json)", systemImage: "square.and.arrow.down")
                            .font(.headline)
                    }
                }

                converterCard
            }
            .listRowBackground(Senku.Surface.card)
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        // Clear of the floating tab bar, like every other page under it.
        .senkuBottomBarInset()
        .navigationTitle("Plan Builder")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            // Built on arrival, from what the app has now — your own
            // exercises included — and not again while the page is open.
            if files == nil { files = try? PlanConverter.files(own: library.custom, aboutMe: aboutMe) }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.json, .plainText, .text]) { result in
            read(result)
        }
        .sheet(isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } })) {
            if let preview {
                NavigationStack {
                    PlanImportPreviewSheet(preview: preview, library: library) {
                        let summary = preview.apply(library: library, plans: store)
                        let days = store.days.count
                        imported = "Your week now has \(days) \(days == 1 ? "day" : "days")."
                            + (summary.problems.isEmpty ? "" : " \(summary.problems.count) skipped.")
                        self.preview = nil
                    } onCancel: {
                        self.preview = nil
                    }
                }
            }
        }
        .alert("Can’t import this file", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
        .alert("Plan imported", isPresented: Binding(get: { imported != nil }, set: { if !$0 { imported = nil } })) {
            Button("OK", role: .cancel) { imported = nil }
        } message: {
            Text(imported ?? "")
        }
    }

    /// The two ways to make a file, as one card: the prompt for any AI chat,
    /// the skill for an AI that takes skills. Same last step for both.
    private var converterCard: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Converter", selection: $converter) {
                    ForEach(Converter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                Text(converter.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(converter.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 14, alignment: .trailing)
                            Text(step)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Group {
                    switch converter {
                    case .make, .convert: promptActions
                    case .skill: skillActions
                    }
                }
                .controlSize(.large)
                .padding(.top, 4)
            }
            .padding(.vertical, 6)
        } header: {
            // Both lines in the header, so the second sits on the card
            // rather than a section's gap away from it.
            VStack(alignment: .leading, spacing: 4) {
                Text("Don’t have a file yet?")
                Text("Generate or convert a plan with AI.")
                    .font(.subheadline)
                    .textCase(nil)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Pick a chat, then ask it — or copy or share the whole prompt for any
    /// other. Drawn as one panel of rounded rectangles: the chats on the
    /// left, the actions on the right.
    private var promptActions: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(PlanConverter.Chat.allCases) { option in
                    Button {
                        withAnimation(.snappy) { chat = option }
                    } label: {
                        // Marks only: the Ask button below names the chosen one.
                        Image(option.mark, bundle: .module)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(chat == option ? Color.primary : .clear)
                            )
                            .foregroundStyle(chat == option ? AnyShapeStyle(.background) : AnyShapeStyle(.secondary))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.name)
                    .accessibilityAddTraits(chat == option ? .isSelected : [])
                }
            }
            .padding(4)
            .background(roundedBox(radius: 14))
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .trailing)

            HStack(spacing: 8) {
                Button(action: copyPrompt) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.body.weight(.semibold))
                        .frame(width: 48, height: 48)
                        .background(roundedBox(radius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "Copied" : "Copy prompt")

                if let files {
                    ShareLink(item: converter == .make ? files.make : files.convert) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                            .frame(width: 48, height: 48)
                            .background(roundedBox(radius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share prompt")
                }

                Spacer(minLength: 0)

                Button(action: ask) {
                    HStack(spacing: 10) {
                        Text("Ask \(chat.name)")
                            .font(.body.weight(.semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.bold))
                            .frame(width: 30, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(RootView.Tab.workout.tint)
                            )
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 9)
                    .frame(minHeight: 48)
                    .foregroundStyle(.background)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.primary)
                    )
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(.primary)
        }
    }

    /// A rounded rectangle with a hairline border, the panel's one shape.
    private func roundedBox(radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(Color.secondary.opacity(0.3), lineWidth: 1)
    }

    /// Opens the chat with the short prompt typed in. Copied too, since not
    /// every chat keeps a prompt given in a link — then it is one paste away.
    private func ask() {
        let kind: PlanConverter.Kind = converter == .make ? .make : .convert
        let text = PlanConverter.linkPrompt(kind, own: library.custom, aboutMe: kind == .make ? aboutMe : nil)
        #if os(iOS)
        UIPasteboard.general.string = text
        #endif
        Feedback.control()
        if let url = chat.url(for: text) { openURL(url) }
    }

    /// What the profile already says, for the make prompt.
    private var aboutMe: String? {
        PlanConverter.aboutMe(ProfileStore().profile)
    }

    private var skillActions: some View {
        Button {
            openURL(PlanConverter.skillPage)
        } label: {
            HStack(spacing: 10) {
                Text("Open skill page")
                    .font(.body.weight(.semibold))
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.bold))
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(RootView.Tab.workout.tint)
                    )
            }
            .padding(.leading, 16)
            .padding(.trailing, 9)
            .frame(minHeight: 48)
            .foregroundStyle(.background)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary)
            )
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func copyPrompt() {
        let kind: PlanConverter.Kind = converter == .make ? .make : .convert
        guard let text = try? PlanConverter.prompt(kind, own: library.custom, aboutMe: kind == .make ? aboutMe : nil) else { return }
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        Feedback.control()
        withAnimation { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { copied = false }
        }
    }

    private func read(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            preview = try PlanImportPreview.make(from: data, library: library)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// The week a file would make, shown before it replaces yours.
///
/// Drawn the way the Week page draws your week — each day a card with its
/// muscles and how well its exercises cover them — so a plan from somewhere
/// else can be judged by the same eye as one built here. Every exercise opens
/// its info sheet, body map included, new ones from the file too. Nothing is
/// changed until Replace, and confirmed.
struct PlanImportPreviewSheet: View {
    let preview: PlanImportPreview
    let library: ExerciseLibrary
    let onReplace: () -> Void
    let onCancel: () -> Void

    @State private var isConfirming = false
    @State private var info: Exercise?

    private var plan: TrainingPlan { preview.plan }

    var body: some View {
        List {
            Group {
                Section {
                    HStack(spacing: 0) {
                        figure("\(plan.days.count)", label: plan.days.count == 1 ? "day" : "days")
                        Divider().frame(height: 34)
                        figure(plan.target.text, label: "target")
                        Divider().frame(height: 34)
                        figure("\(Set(plan.days.flatMap(\.exerciseIDs)).count)", label: "exercises")
                    }
                    .padding(.vertical, 4)
                }

                if !preview.problems.isEmpty {
                    Section {
                        ForEach(preview.problems, id: \.self) { problem in
                            Label(problem, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(Senku.Palette.caution)
                        }
                    } header: {
                        Text("Will be skipped")
                    } footer: {
                        Text("Ask the AI that made the file to fix these, or import anyway and add them yourself.")
                    }
                }

                ForEach(plan.days) { day in
                    Section {
                        dayHeader(day)
                        ForEach(day.exerciseIDs, id: \.self) { id in
                            exerciseRow(id, on: day)
                        }
                    }
                }

                if !plan.untrainedGroups.isEmpty {
                    Section {
                        HStack(spacing: 6) {
                            ForEach(plan.untrainedGroups) { GroupGlyph(group: $0, size: 22) }
                        }
                    } header: {
                        Text("Not in this week")
                    }
                }

                if !preview.newExercises.isEmpty {
                    Section {
                        ForEach(preview.newExercises, id: \.self) { Text($0) }
                    } header: {
                        Text("New exercises")
                    } footer: {
                        Text("Not in Senku’s list, so they are added as your own.")
                    }
                }

                if preview.madeWithOtherCatalogue {
                    Section {
                        Text("Made with an older exercise list. A skipped name may have changed since.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if !preview.ignoredSections.isEmpty {
                    Section {
                        Text("This file also has \(preview.ignoredSections.joined(separator: ", ")). Only the plan is imported here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listRowBackground(Senku.Surface.card)
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("Preview")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Replace") { isConfirming = true }
                    .fontWeight(.semibold)
                    .buttonStyle(.borderedProminent)
                    // The Workout colour wherever the preview opens — from the
                    // Week page it inherits it, from the long press it would not.
                    .tint(RootView.Tab.workout.tint)
            }
        }
        .alert("Replace your week?", isPresented: $isConfirming) {
            Button("Replace", role: .destructive, action: onReplace)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your current days and their exercises are replaced by these \(plan.days.count). Logged workouts are kept.")
        }
        .sheet(item: $info) { exercise in
            ExerciseInfoSheet(
                exercise: exercise,
                library: library,
                refusal: nil,
                onDelete: nil,
                onClose: { info = nil }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(ExercisePicker.solidSheet)
        }
    }

    private func figure(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// The day as the Week page shows it: name, count, muscles, coverage.
    private func dayHeader(_ day: SplitDay) -> some View {
        let exercises = day.exerciseIDs.compactMap { preview.exercises[$0] }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(day.name.isEmpty ? "Untitled day" : day.name)
                    .font(.headline)
                Spacer()
                Text(day.isEmpty ? "No exercises" : "\(day.exerciseIDs.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(day.groups) { GroupGlyph(group: $0, size: 22) }
            }
            if !day.isEmpty, !day.groups.isEmpty {
                Text(day.groups.map { group in
                    let coverage = MuscleCoverage.of(exercises, for: group, in: library.catalogue)
                    return "\(group.title) \(coverage.percentage)%"
                }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func exerciseRow(_ id: String, on day: SplitDay) -> some View {
        let exercise = preview.exercises[id]
        let tint = exercise?.workoutGroup.tint ?? .secondary
        return Button {
            info = exercise
        } label: {
            HStack(spacing: 10) {
                if let group = exercise?.workoutGroup {
                    GroupGlyph(group: group, size: 18)
                }
                Text(exercise?.name ?? id)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                if exercise?.isCustom == true {
                    Text("New")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15), in: .capsule)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(aim(for: id, on: day))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((day.targets[id] == nil ? Color.secondary : tint).opacity(day.targets[id] == nil ? 0.12 : 0.18), in: .capsule)
                    .foregroundStyle(day.targets[id] == nil ? Color.secondary : tint)
                Image(systemName: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(exercise == nil)
    }

    private func aim(for id: String, on day: SplitDay) -> String {
        if preview.cardio.contains(id) { return "Cardio" }
        let target = day.target(for: id, plan: plan.target)
        return preview.held.contains(id) ? "\(target.sets) sets" : target.text
    }
}

#endif

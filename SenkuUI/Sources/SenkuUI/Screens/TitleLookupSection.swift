#if !os(watchOS)
import SwiftUI
import SenkuCore

/// Suggestions under the watchlist title field: up to five TMDB matches for
/// what is typed, films or shows depending on the Kind picker.
@MainActor @Observable
final class TitleLookup {
    static let limit = 5

    private(set) var suggestions: [TitleMatch] = []
    private(set) var failure: TitleSearchError?

    /// The title a pick just wrote, so writing it does not search again.
    private var filled: String?
    private var task: Task<Void, Never>?

    /// Searches for what is typed, after a short pause.
    func search(_ text: String, isMovie: Bool, now: Bool = false) {
        task?.cancel()
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2, query != filled, TMDBAccount.isActive, let key = TMDBAccount.key else {
            suggestions = []
            failure = nil
            return
        }
        task = Task { [weak self] in
            if !now { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            do {
                let found = try await TMDB.search(query, isMovie: isMovie, key: key)
                guard !Task.isCancelled else { return }
                self?.suggestions = Array(found.prefix(Self.limit))
                self?.failure = nil
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self?.suggestions = []
                self?.failure = error as? TitleSearchError ?? .unreadable
            }
        }
    }

    /// Remembers the picked title and hides the list.
    func picked(_ match: TitleMatch) {
        filled = match.title
        clear()
    }

    func clear() {
        task?.cancel()
        suggestions = []
        failure = nil
    }
}

/// One suggestion row: poster, name, year.
struct TitleSuggestionRow: View {
    let match: TitleMatch

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: match.posterURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.15)
                    .overlay(Image(systemName: match.isMovie ? "film" : "tv").foregroundStyle(.tertiary))
            }
            .frame(width: 30, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(match.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                if let year = match.year {
                    Text(String(year))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.left")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

/// Where title suggestions are switched on and the TMDB key is kept, the
/// same way Photo reading keeps the Gemini key.
struct TMDBKeySettings: View {
    @State private var isEnabled = TMDBAccount.isEnabled
    @State private var key = ""
    @State private var hasStoredKey = TMDBAccount.key != nil
    @State private var saveFailed = false
    @State private var isConfirmingRemove = false

    var body: some View {
        Form {
            Section {
                Toggle("Suggest titles from TMDB", isOn: $isEnabled)
                    .disabled(!hasStoredKey)
            } header: {
                Text("TMDB")
            }

            Section {
                if hasStoredKey {
                    HStack(spacing: 12) {
                        Text(String(repeating: "●", count: 12))
                            .font(.system(size: 13))
                            .tracking(3)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Key saved")
                        Spacer()
                        Button(role: .destructive) { isConfirmingRemove = true } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove key")
                    }
                } else {
                    HStack(spacing: 12) {
                        SecureField("API key or read token", text: $key)
                            .textContentType(.password)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .autocorrectionDisabled()
                        Button("Save") { save() }
                            .buttonStyle(.borderless)
                            .fontWeight(.semibold)
                            .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            } header: {
                Text("Key")
            } footer: {
                Text("Free from [TMDB](https://www.themoviedb.org/settings/api).")
            }
        }
        .navigationTitle("Title Suggestions")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: isEnabled) { _, new in TMDBAccount.isEnabled = new }
        .alert("Remove the key?", isPresented: $isConfirmingRemove) {
            Button("Remove", role: .destructive) { clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Suggestions turn off until you add one again.")
        }
        .alert("That key could not be saved.", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Keychain refused it. Nothing was stored.")
        }
    }

    private func save() {
        guard TMDBAccount.save(key) else {
            saveFailed = true
            return
        }
        key = ""
        hasStoredKey = true
        // Saving a key is asking for it to be used.
        isEnabled = true
        Feedback.control()
    }

    private func clear() {
        TMDBAccount.clear()
        hasStoredKey = false
        isEnabled = false
        TMDBAccount.isEnabled = false
        key = ""
    }
}
#endif

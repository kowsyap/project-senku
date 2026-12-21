import SwiftUI

/// A red ✕ for leaving a sheet that has nothing to confirm — a logger, a
/// picker, a page of records. "Done" read as if it saved something; the ✕
/// says the sheet is simply being shut.
public struct CloseButton: View {
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .fontWeight(.semibold)
                .foregroundStyle(Senku.Palette.warning)
        }
        .tint(Senku.Palette.warning)
        .accessibilityLabel("Close")
    }
}

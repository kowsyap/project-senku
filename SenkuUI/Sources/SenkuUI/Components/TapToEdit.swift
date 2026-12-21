import SwiftUI

/// A form row — label, number, unit — that starts editing wherever it is tapped.
///
/// A row like "Amount 1 ……… 0" reads as one control, but only the few points
/// of the text field itself took the tap: a finger on the label, the gap or the
/// unit did nothing, and it looked as if the row would not take input. Here the
/// whole row is the target. Buttons inside the row still win their own taps.
///
/// The content is handed a focus binding to put on its field with `.focused`.
public struct TapToEdit<Content: View>: View {
    @FocusState private var focused: Bool
    private let content: (FocusState<Bool>.Binding) -> Content

    public init(@ViewBuilder _ content: @escaping (FocusState<Bool>.Binding) -> Content) {
        self.content = content
    }

    public var body: some View {
        content($focused)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
    }
}

extension View {
    /// The tinted box that marks where a number is typed, lit while editing —
    /// so a field holding only a grey "0" still looks like somewhere to type.
    public func fieldBox(editing: Bool, cornerRadius: CGFloat = 8) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .textFieldStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(shape.fill(Color.secondary.opacity(editing ? 0.2 : 0.13)))
            .overlay(shape.strokeBorder(Senku.Palette.protein.opacity(editing ? 0.9 : 0), lineWidth: 2))
            // The padding is part of the field: a tap beside the digits counts.
            .contentShape(shape)
    }
}

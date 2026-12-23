import SwiftUI

/// A button on a plain fill. System glass fades when the window loses focus; this looks the same either way.
struct PanelButtonStyle: ButtonStyle {
    var fill = Color.primary.opacity(0.08)
    /// A circle for an icon alone.
    var isRound = false
    @Environment(\.isEnabled) private var isEnabled

    static let roundSize: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        // With a radius of half the side, the rectangle is a circle and still takes a border inside its edge.
        let shape = RoundedRectangle(cornerRadius: isRound ? Self.roundSize / 2 : 8,
                                     style: isRound ? .circular : .continuous)
        configuration.label
            .padding(.horizontal, isRound ? 0 : 7)
            .frame(minWidth: Self.roundSize, minHeight: isRound ? Self.roundSize : 30)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(.primary.opacity(0.10)) }
            .opacity(configuration.isPressed ? 0.6 : isEnabled ? 1 : 0.4)
            .contentShape(isRound ? AnyShape(shape) : AnyShape(Rectangle()))
    }
}

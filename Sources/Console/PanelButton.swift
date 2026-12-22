import SwiftUI

/// A button on a plain fill. System glass fades when the window loses focus; this looks the same either way.
struct PanelButtonStyle: ButtonStyle {
    var fill = Color.primary.opacity(0.08)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 7)
            .frame(minWidth: 34, minHeight: 30)
            .background(fill, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.10)) }
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect)
    }
}

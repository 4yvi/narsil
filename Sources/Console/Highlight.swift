import SwiftUI

/// Lights a button up under the pointer. Plain buttons show nothing of their own.
private struct HoverHighlight<S: Shape>: ViewModifier {
    let shape: S
    @State private var isHovered = false

    func body(content: Self.Content) -> some View {
        content
            .overlay {
                shape.fill(Color.primary.opacity(isHovered ? 0.11 : 0))
                    .allowsHitTesting(false)
            }
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

extension View {
    func hoverHighlight(cornerRadius: CGFloat = 8) -> some View {
        modifier(HoverHighlight(shape: RoundedRectangle(cornerRadius: cornerRadius)))
    }
}

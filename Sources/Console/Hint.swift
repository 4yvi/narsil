import SwiftUI

/// A caption under a button of the top edge, shown on hover. The system's own tooltips (`help`) do not
/// appear there, where the window has its title bar.
private struct Hint: ViewModifier {
    let text: String
    /// The corner of the button the caption grows from, so that it stays inside the window.
    let alignment: Alignment
    @State private var isHovered = false
    @State private var isShown = false

    func body(content: Self.Content) -> some View {
        content
            .onHover { isHovered = $0 }
            .task(id: isHovered) {
                // A pointer passing over shows nothing.
                if isHovered { try? await Task.sleep(for: .milliseconds(350)) }
                if !Task.isCancelled { isShown = isHovered }
            }
            .overlay(alignment: alignment) {
                if isShown {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 7))
                        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.12)) }
                        .offset(y: 32)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func hint(_ text: String, alignment: Alignment = .topTrailing) -> some View {
        modifier(Hint(text: text, alignment: alignment))
    }
}

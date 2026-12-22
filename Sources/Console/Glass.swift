import AppKit
import SwiftUI

/// What lies under the panels. In the light theme the window is clear Liquid Glass and shows the desktop
/// through; the dark theme keeps its solid gradient.
struct WindowBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if colorScheme == .dark {
            Theme.windowGradient
        } else {
            GlassBackdrop()
        }
    }
}

private struct GlassBackdrop: NSViewRepresentable {
    /// Lets the window behind the content through while it is on screen.
    final class View: NSGlassEffectView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.isOpaque = false
            window?.backgroundColor = .clear
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                window?.isOpaque = true
                window?.backgroundColor = .windowBackgroundColor
            }
        }

        // Clicks on the empty parts belong to the title bar above.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> View {
        let view = View()
        view.style = .clear
        // A little white keeps the labels on the glass readable over a dark desktop.
        view.tintColor = NSColor(white: 1, alpha: 0.22)
        view.cornerRadius = 16
        return view
    }

    func updateNSView(_ view: View, context: Context) {}
}

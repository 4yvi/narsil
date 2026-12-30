import AppKit
import SwiftUI

/// Glass in the light and the clear theme, a solid gradient in the dark one.
struct Backdrop: View {
    let look: Look

    var body: some View {
        if look == .dark {
            Theme.windowGradient
        } else {
            WindowBackdrop(isDark: look == .clear).padding(-40)
        }
    }
}

/// What lies under the panels of the light and the clear theme: Liquid Glass that shows the desktop through,
/// misted white or smoked dark.
struct WindowBackdrop: NSViewRepresentable {
    let isDark: Bool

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
        // Square, and laid past the edges of the window, which rounds the corners itself. Rounding of its own
        // never matches and leaves slivers there.
        view.cornerRadius = 0
        return view
    }

    func updateNSView(_ view: View, context: Context) {
        // Enough of a tint to keep the labels on the glass readable over any desktop.
        // Enough of a tint to keep the labels on the glass readable over any desktop.
        view.tintColor = isDark
            ? NSColor(red: 0.02, green: 0.03, blue: 0.04, alpha: 0.62)
            : NSColor(white: 1, alpha: 0.22)
    }
}

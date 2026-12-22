import AppKit
import SwiftUI

/// The empty parts of the top edge behave as a title bar: drag moves the window, a double click fills the screen.
/// The content is drawn under the hidden title bar and would otherwise swallow both.
struct TitleBarArea: NSViewRepresentable {
    final class View: NSView {
        // The first click on a window in the background counts too, as on a real title bar.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        // An empty toolbar makes the title bar tall, which centres the window buttons on the line of the tabs.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.toolbar == nil else { return }
            window.toolbar = NSToolbar()
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                // Follows "Double-click a window's title bar to" from System Settings.
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": window.performMiniaturize(nil)
                case "None": break
                default: window.performZoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> View { View() }
    func updateNSView(_ view: View, context: Context) {}
}

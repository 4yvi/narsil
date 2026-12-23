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
                default: zoom(window)
                }
            } else {
                window.performDrag(with: event)
            }
        }

        /// A window opened at the size of the screen has no earlier frame: zooming back leaves it as it is or takes off
        /// a few points, so it gets the default size instead.
        private func zoom(_ window: NSWindow) {
            guard !window.styleMask.contains(.fullScreen) else { return }
            let wasZoomed = window.isZoomed
            window.performZoom(nil)
            guard wasZoomed, let screen = window.screen?.visibleFrame,
                  window.frame.width > screen.width - 40, window.frame.height > screen.height - 40 else { return }
            let size = NSSize(width: min(ConsoleApp.defaultSize.width, screen.width * 0.8),
                              height: min(ConsoleApp.defaultSize.height, screen.height * 0.8))
            window.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2,
                                   width: size.width, height: size.height), display: true, animate: true)
        }
    }

    func makeNSView(context: Context) -> View { View() }
    func updateNSView(_ view: View, context: Context) {}
}

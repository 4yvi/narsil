import AppKit
import SwiftUI

/// The only Settings window. A panel like About, so Esc closes it too.
@MainActor
enum SettingsWindow {
    static let size = CGSize(width: 780, height: 520)
    private static var panel: NSPanel?

    static func show(_ model: AppModel) {
        let panel = panel ?? makePanel(model)
        self.panel = panel
        if !panel.isVisible { panel.center() }
        panel.makeKeyAndOrderFront(nil)
    }

    static var isKey: Bool { panel?.isKeyWindow == true }

    static func close() { panel?.close() }

    private static func makePanel(_ model: AppModel) -> NSPanel {
        let content = NSHostingView(rootView: SettingsView().environment(model))
        // The header goes under the transparent title bar.
        content.safeAreaRegions = []
        let panel = MainPanel(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        panel.title = "Settings"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.contentView = content
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let speaker = model.speaker
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { _ in
            // Nothing is left to stop the sample with.
            MainActor.assumeIsolated { speaker.stopSample() }
        }
        return panel
    }
}

/// Takes the place of the main window too: Edit > Paste looks for a target there as well, and would find the terminal.
final class MainPanel: NSPanel {
    override var canBecomeMain: Bool { true }
}

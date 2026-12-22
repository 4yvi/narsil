import AppKit
import SwiftTerm
import SwiftUI

/// The running process of one tab and the view that shows it. Lives as long as the tab,
/// so switching tabs keeps the output and the process.
@MainActor
final class Terminal: NSObject, @preconcurrency LocalProcessTerminalViewDelegate {
    let view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    private let onExit: () -> Void

    init(directory: String, command: String?, onExit: @escaping () -> Void) {
        self.onExit = onExit
        super.init()
        view.processDelegate = self
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.nativeBackgroundColor = Theme.terminalBackground
        view.nativeForegroundColor = NSColor(white: 0.90, alpha: 1)

        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "Pult"
        if environment["LANG"] == nil { environment["LANG"] = "en_US.UTF-8" }
        let shell = environment["SHELL"] ?? "/bin/zsh"
        // An app started from Finder has a bare PATH; the login shell finds `claude`.
        view.startProcess(executable: shell,
                          args: command.map { ["-l", "-i", "-c", $0] } ?? ["-l"],
                          environment: environment.map { "\($0.key)=\($0.value)" },
                          currentDirectory: directory)
    }

    /// An interactive shell ignores SIGTERM, so the whole group gets a hang-up, as when a window closes.
    func stop() {
        let pid = view.process.shellPid
        if pid > 0, view.process.running { killpg(pid, SIGHUP) }
        view.terminate()
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}
    func processTerminated(source: SwiftTerm.TerminalView, exitCode: Int32?) { onExit() }
}

/// Puts the tab's terminal on screen and gives it the keyboard.
struct TerminalPane: NSViewRepresentable {
    let terminal: Terminal

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ container: NSView, context: Context) {
        let view = terminal.view
        guard view.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    }
}

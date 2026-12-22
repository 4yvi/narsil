import AppKit
import ConsoleCore
import SwiftTerm
import SwiftUI

/// The running process of one tab and the view that shows it. Lives as long as the tab,
/// so switching tabs keeps the output and the process.
@MainActor
final class Terminal: NSObject, @preconcurrency LocalProcessTerminalViewDelegate {
    let view = LinkTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    private let onExit: () -> Void
    private let onTitle: () -> Void
    /// What the shell or the program last asked the window to be called.
    private var programTitle = ""

    /// `statusFile` is where the hooks of a Claude Code started here report to.
    init(directory: String, statusFile: URL, command: String?,
         onTitle: @escaping () -> Void, onExit: @escaping () -> Void) {
        self.onExit = onExit
        self.onTitle = onTitle
        super.init()
        view.processDelegate = self
        view.directory = { [weak self] in self?.workingDirectory }
        applyLook()

        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
        environment["NARSIL_STATUS"] = statusFile.path
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        // Claude Code and others print real links only for terminals they know by name, unless told.
        environment["FORCE_HYPERLINK"] = "1"
        environment["TERM_PROGRAM"] = "Narsil"
        if environment["LANG"] == nil { environment["LANG"] = "en_US.UTF-8" }
        let shell = environment["SHELL"] ?? "/bin/zsh"
        // An app started from Finder has a bare PATH; the login shell finds `claude`.
        view.startProcess(executable: shell, args: ["-l"],
                          environment: environment.map { "\($0.key)=\($0.value)" },
                          currentDirectory: directory)
        // Typed into the shell, so that the tab stays a terminal after the program ends.
        if let command { view.send(txt: command + "\n") }
    }

    /// A terminal of the demo mode: it shows the text and starts nothing.
    init(demoOutput: String) {
        onExit = {}
        onTitle = {}
        super.init()
        applyLook()
        view.feed(text: demoOutput.replacingOccurrences(of: "\n", with: "\r\n"))
    }

    private func applyLook() {
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.nativeBackgroundColor = Theme.terminalBackground
        view.nativeForegroundColor = NSColor(white: 0.90, alpha: 1)
        view.installColors(Theme.palette)
        view.caretColor = Theme.cursor
        view.selectedTextBackgroundColor = Theme.selection
    }

    /// The shell itself has the keyboard: whatever it ran has ended.
    var isAtPrompt: Bool {
        view.process.running && tcgetpgrp(view.process.childfd) == view.process.shellPid
    }

    /// An interactive shell ignores SIGTERM, so the whole group gets a hang-up, as when a window closes.
    func stop() {
        let pid = view.process.shellPid
        if pid > 0, view.process.running { killpg(pid, SIGHUP) }
        view.terminate()
    }

    /// As in Ghostty: the folder at the prompt, and what the running program calls itself otherwise.
    var title: String? {
        if !isAtPrompt, !programTitle.isEmpty { return programTitle }
        return workingDirectory.map { ($0 as NSString).abbreviatingWithTildeInPath }
    }

    var workingDirectory: String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(view.process.shellPid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        programTitle = title
        onTitle()
    }
    func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}
    func processTerminated(source: SwiftTerm.TerminalView, exitCode: Int32?) { onExit() }
}

/// ⌘-click on a path shows the file in Finder. Web addresses keep SwiftTerm's own checks.
final class LinkTerminalView: LocalProcessTerminalView {
    var directory: () -> String? = { nil }

    override func requestOpenLink(source: SwiftTerm.TerminalView, request: TerminalLinkRequest) {
        // Shown, not opened: the output chose the path, and opening could run it.
        if let directory = directory(), let file = FileLink.resolve(request.link, in: directory) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else {
            super.requestOpenLink(source: source, request: request)
        }
    }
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

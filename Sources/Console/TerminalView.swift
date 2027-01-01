import AppKit
import Carbon.HIToolbox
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
    private var look: Look?
    private let typist: Typist

    /// `statusFile` is where the hooks of a Claude Code started here report to.
    init(directory: String, statusFile: URL, command: String?,
         onTitle: @escaping () -> Void, onChange: @escaping () -> Void = {}, onExit: @escaping () -> Void) {
        self.onExit = onExit
        self.onTitle = onTitle
        typist = Typist(process: view.process)
        super.init()
        view.onChange = { [typist] characters in
            typist.inputChanged(by: characters)
            onChange()
        }
        view.processDelegate = self
        view.directory = { [weak self] in self?.workingDirectory }
        applyLook(Self.startingLook)

        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
        environment["NARSIL_STATUS"] = statusFile.path
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        // Claude Code and others print real links only for terminals they know by name, unless told.
        environment["FORCE_HYPERLINK"] = "1"
        environment["TERM_PROGRAM"] = "Narsil"
        // Tells programs that ask whether the background is light.
        environment["COLORFGBG"] = Self.startingLook == .light ? "0;15" : "15;0"
        if environment["LANG"] == nil { environment["LANG"] = "en_US.UTF-8" }
        let shell = environment["SHELL"] ?? "/bin/zsh"
        // An app started from Finder has a bare PATH; the login shell finds `claude`.
        view.startProcess(executable: shell, args: ["-l"],
                          environment: environment.map { "\($0.key)=\($0.value)" },
                          currentDirectory: directory)
        // Typed into the shell, so that the tab stays a terminal after the program ends.
        if let command { view.send(txt: command + "\n") }
    }

    /// A terminal that shows a text and starts nothing: a past conversation, or the demo mode.
    init(text: String) {
        onExit = {}
        onTitle = {}
        typist = Typist(screen: view)
        super.init()
        applyLook(Self.startingLook)
        // A long conversation has to be scrolled back through.
        view.changeScrollback(20_000)
        view.feed(text: text.replacingOccurrences(of: "\n", with: "\r\n"))
    }

    /// The look before the view is on screen and can tell its own.
    private static var startingLook: Look {
        let isLight = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        return Appearance.saved.look(in: isLight ? .light : .dark)
    }

    func applyLook(_ new: Look) {
        guard new != look else { return }
        look = new
        let colors = Theme.terminal(new)
        view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.nativeBackgroundColor = colors.background
        view.nativeForegroundColor = colors.foreground
        view.installColors(colors.palette)
        view.caretColor = colors.cursor
        view.selectedTextBackgroundColor = colors.selection
        // Answers programs that ask whether the background is light, and tells the ones that subscribed.
        view.updateColorScheme(new == .light ? .light : .dark)
    }

    /// The shell itself has the keyboard: whatever it ran has ended.
    var isAtPrompt: Bool {
        view.process.running && tcgetpgrp(view.process.childfd) == view.process.shellPid
    }

    /// The process of the shell while it runs. SwiftTerm may keep the number of one that has ended.
    var shell: Int32? {
        view.process.running && view.process.shellPid > 1 ? view.process.shellPid : nil
    }

    /// Types what is dictated.
    func dictated(_ event: DictationEvent) { typist.take(event) }

    /// Nothing more of what was dictated is typed or erased.
    func dropDictated() { typist.drop() }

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
    /// A key, a paste or a click got into the input. Called before the program gets it.
    var onChange: (String) -> Void = { _ in }
    /// Reads and copies the agent's messages; only in a tab.
    var messageButton: MessageButton?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        messageButton?.windowChanged()
    }

    override func rangeChanged(source: SwiftTerm.TerminalView, startY: Int, endY: Int) { messageButton?.screenChanged() }
    override func scrolled(source: SwiftTerm.TerminalView, position: Double) { messageButton?.screenChanged() }

    /// Keys go to the program past anything a subclass can override, so they are watched on their way here.
    /// Nothing is held back.
    static func watchKeys() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isCommand = event.modifierFlags.contains(.command)
            if !isCommand || editingKeys.contains(Int(event.keyCode)),
               let view = event.window?.firstResponder as? LinkTerminalView {
                view.onChange(event.characters ?? "")
            }
            return event
        }
    }

    /// The ones that change the input or move in it with ⌘ too.
    private static let editingKeys: Set = [
        kVK_Return, kVK_ANSI_KeypadEnter, kVK_Delete, kVK_ForwardDelete, kVK_Home, kVK_End,
        kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow
    ]

    /// Text that no key of its own brings: an input method, the emoji palette, macOS Dictation.
    override func insertText(_ string: Any, replacementRange: NSRange) {
        onChange((string as? NSAttributedString)?.string ?? string as? String ?? "")
        super.insertText(string, replacementRange: replacementRange)
    }

    /// Every paste passes here, whatever has asked for it.
    override func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
        if DictatedInput.isPaste(data) { onChange("") }
        super.send(source: source, data: data)
    }

    /// A click may move the cursor of the program, and erasing would then hit other words.
    override func mouseDown(with event: NSEvent) {
        onChange("")
        super.mouseDown(with: event)
    }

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
    let look: Look

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ container: NSView, context: Context) {
        let view = terminal.view
        terminal.applyLook(look)
        guard view.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    }
}

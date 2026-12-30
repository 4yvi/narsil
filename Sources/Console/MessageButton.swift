import AppKit
import ConsoleCore
import SwiftTerm

/// The microphone beside the agent's message under the mouse, which reads it aloud. The message being read has
/// a crossed out one that stops it, in the top corner once the message is off the screen.
@MainActor
final class MessageButton: NSObject {
    private weak var view: LinkTerminalView?
    private let tab: UUID
    private let speaker: Speaker
    private let conversation: () -> ConversationReference?
    private let readButton = NSButton()
    private let stopButton = NSButton()
    private static let size: CGFloat = 20
    /// More than any screen has.
    private static let allRows = 10_000

    private var isHovered = false
    private var watch: Task<Void, Never>?
    private var isLooking = false
    private var looked = ContinuousClock.now
    private var rows: [String] = []
    private var reference: ConversationReference?
    /// For each row of the screen the message it belongs to.
    private var answers: [String?] = []
    /// The row the button to read stands at, and its message.
    private var place: (row: Int, text: String)?

    init(on view: LinkTerminalView, tab: UUID, speaker: Speaker, conversation: @escaping () -> ConversationReference?) {
        self.view = view
        self.tab = tab
        self.speaker = speaker
        self.conversation = conversation
        super.init()
        // Without `.mouseMoved`, for which macOS 26 may send clicks nobody made.
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                            owner: self))
        add(readButton, "mic", "Read aloud", #selector(read), to: view)
        add(stopButton, "mic.slash", "Stop reading", #selector(stop), to: view)
    }

    private func add(_ button: NSButton, _ symbol: String, _ title: String, _ action: Selector, to view: NSView) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.isBordered = false
        button.imagePosition = .imageOnly
        // The keyboard stays with the terminal.
        button.refusesFirstResponder = true
        button.wantsLayer = true
        button.layer?.cornerRadius = 5
        button.autoresizingMask = [.minXMargin, .minYMargin]
        button.target = self
        button.action = action
        button.isHidden = true
        view.addSubview(button)
    }

    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) {
        isHovered = true
        follow()
    }

    @objc(mouseExited:) func mouseExited(with event: NSEvent) { isHovered = false }

    private var isReading: Bool { speaker.message?.tab == tab }

    @objc private func stop() {
        speaker.stop()
        update()
    }

    /// The screen may have moved on since the button was put there: the message beside it now is read, or none.
    @objc private func read() {
        guard let view, let row = place?.row, let reference = conversation() else { return }
        let rows = view.visibleRowsText(0..<Self.allRows)
        guard rows.count == self.rows.count else { return }
        Task { [finder = speaker.finder] in
            let answers = await finder.answers(on: rows, of: reference)
            guard view.window != nil, conversation() == reference, let text = answers[row] else { return }
            speaker.read(text, in: tab) { await finder.latest(text, of: reference) }
            follow()
            update()
        }
    }

    // MARK: Following the mouse and the screen

    /// Five times a second, only while the mouse is over the terminal or its message is read.
    private func follow() {
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while self?.tick() == true { try? await Task.sleep(for: .milliseconds(200)) }
            self?.watch = nil
        }
    }

    private func tick() -> Bool {
        guard let view, view.window != nil, mouse != nil || isReading else {
            isHovered = false
            hide()
            return false
        }
        look(at: view)
        update()
        return true
    }

    /// In the terminal, while it is over it.
    private var mouse: NSPoint? {
        guard isHovered, let view, let window = view.window else { return nil }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return view.bounds.contains(point) ? point : nil
    }

    /// Asks for the messages when the screen has changed, or the conversation may have.
    private func look(at view: LinkTerminalView) {
        guard !isLooking else { return }
        guard let reference = conversation() else { return answers = [] }
        let rows = view.visibleRowsText(0..<Self.allRows)
        guard rows != self.rows || reference != self.reference
                || looked.duration(to: .now) >= MessageFinder.interval else { return }
        if reference != self.reference { answers = [] }
        (self.rows, self.reference, looked, isLooking) = (rows, reference, .now, true)
        Task {
            let found = await speaker.finder.answers(on: rows, of: reference)
            isLooking = false
            // The tab may have gone on to another conversation meanwhile.
            guard conversation() == reference else { return }
            answers = found
            if watch != nil { update() }
        }
    }

    // MARK: The buttons

    private func update() {
        guard let view, !rows.isEmpty else { return hide() }
        let height = view.getOptimalFrameSize().height / CGFloat(rows.count)
        place = mouse.flatMap { message(at: $0, rowHeight: height) }
        if let place { put(readButton, at: place.row, rowHeight: height, on: view) }
        if isReading, let text = speaker.message?.text {
            let row = answers.firstIndex { $0.map { SpokenMessages.isSame($0, text) } == true }
            put(stopButton, at: row ?? 0, rowHeight: height, on: view)
        }
        stopButton.isHidden = !isReading
        readButton.isHidden = place == nil || isReading && readButton.frame.intersects(stopButton.frame)
    }

    private func put(_ button: NSButton, at row: Int, rowHeight: CGFloat, on view: LinkTerminalView) {
        let scroller = NSScroller.scrollerWidth(for: .small, scrollerStyle: .overlay)
        let top = view.bounds.height - (CGFloat(row) + 0.5) * rowHeight - Self.size / 2
        button.frame = NSRect(x: view.bounds.width - scroller - Self.size - 2,
                              y: min(max(top, 0), view.bounds.height - Self.size), width: Self.size, height: Self.size)
        button.layer?.backgroundColor = view.nativeBackgroundColor.cgColor
        button.contentTintColor = view.nativeForegroundColor
    }

    private func hide() {
        place = nil
        readButton.isHidden = true
        stopButton.isHidden = true
    }

    /// The message under the mouse and its first row on screen.
    private func message(at mouse: NSPoint, rowHeight: CGFloat) -> (row: Int, text: String)? {
        var row = Int(((view?.bounds.height ?? 0) - mouse.y) / rowHeight)
        // The button is higher than a row: on its edge the mouse is still at its message.
        if let place, readButton.frame.contains(mouse), answers.indices.contains(place.row), answers[place.row] == place.text {
            row = place.row
        }
        guard answers.indices.contains(row), let text = answers[row] else { return nil }
        while row > 0, answers[row - 1] == text { row -= 1 }
        return (row, text)
    }
}

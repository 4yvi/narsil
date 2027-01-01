import AppKit
import ConsoleCore
import SwiftTerm

/// Under each finished message of the agent, on the empty row it leaves there: a button that reads the message aloud,
/// or stops that, and one that copies it. None where the end of the message is not on screen.
@MainActor
final class MessageButton: NSObject {
    private typealias Place = SpokenMessages.Place

    private weak var view: LinkTerminalView?
    private let tab: UUID
    private let speaker: Speaker
    private let conversation: () -> ConversationReference?
    /// Made as they are needed, one pair for each place.
    private var pairs: [(speak: IconButton, copy: IconButton)] = []
    /// More than any screen has.
    private static let allRows = 10_000
    /// How often the conversation is compared with the screen at most.
    private static let interval = Duration.seconds(1)

    private var watch: Task<Void, Never>?
    private var isLooking = false
    private var looked: ContinuousClock.Instant?
    private var isCheckDue = false
    private var reference: ConversationReference?
    private var places: [Place] = []
    /// The screen the places were found on.
    private var rows: [String] = []
    /// What was clicked last to be read, and what has just been copied.
    private var reading: Place?
    private var copied: Place?

    init(on view: LinkTerminalView, tab: UUID, speaker: Speaker, conversation: @escaping () -> ConversationReference?) {
        self.view = view
        self.tab = tab
        self.speaker = speaker
        self.conversation = conversation
        super.init()
        view.notifyUpdateChanges = true
    }

    // MARK: Following the screen

    func windowChanged() {
        let name = NSWindow.didChangeOcclusionStateNotification
        NotificationCenter.default.removeObserver(self, name: name, object: nil)
        guard let window = view?.window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(follow), name: name, object: window)
        follow()
    }

    /// Only while any part of the window can be seen.
    @objc private func follow() {
        check()
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while let pause = self?.tick() { try? await Task.sleep(for: pause) }
            self?.watch = nil
        }
    }

    /// Returns how long to wait for the next one, nil to end.
    private func tick() -> Duration? {
        guard let view, view.window?.occlusionState.contains(.visible) == true else { return nil }
        let reference = conversation()
        if reference != self.reference { (self.reference, places) = (reference, []) }
        check()
        if let reference { look(at: view, for: reference) }
        update()
        return reference == nil ? Self.interval : .milliseconds(200)
    }

    private func look(at view: LinkTerminalView, for reference: ConversationReference) {
        guard !isLooking, looked.map({ $0.duration(to: .now) >= Self.interval }) ?? true else { return }
        (looked, isLooking) = (.now, true)
        let rows = view.visibleRowsText(0..<Self.allRows)
        Task {
            let found = await speaker.finder.places(on: rows, of: reference)
            isLooking = false
            // The tab may have gone on to another conversation meanwhile.
            guard self.reference == reference else { return }
            (self.rows, places) = (rows, found)
            check()
            update()
        }
    }

    /// Called with every change of the screen, in the middle of SwiftTerm's own work.
    func screenChanged() {
        guard !places.isEmpty, !isCheckDue else { return }
        isCheckDue = true
        DispatchQueue.main.async { [weak self] in
            self?.isCheckDue = false
            self?.check()
        }
    }

    /// Drops the places whose message, or the empty row under it, is not where it was.
    private func check() {
        guard let view, !places.isEmpty else { return }
        let now = view.visibleRowsText(0..<Self.allRows)
        let kept = places.filter { now.count == rows.count && now[$0.rows] == rows[$0.rows] }
        guard kept.count < places.count else { return }
        places = kept
        update()
    }

    // MARK: The buttons

    private func isReading(_ place: Place) -> Bool {
        speaker.message?.tab == tab && reading?.isSame(as: place) == true
    }

    private func update() {
        // A button does not move or change between the press and the release.
        guard let view, !pairs.contains(where: { $0.speak.isPressed || $0.copy.isPressed }) else { return }
        while pairs.count < places.count {
            pairs.append((addButton(#selector(speak), to: view), addButton(#selector(copyMessage), to: view)))
        }
        let size = view.getWindowSize()
        let scale = view.window?.backingScaleFactor ?? 1
        let cell = NSSize(width: CGFloat(size.ws_xpixel) / CGFloat(max(size.ws_col, 1)) / scale,
                          height: CGFloat(size.ws_ypixel) / CGFloat(max(size.ws_row, 1)) / scale)
        for (index, pair) in pairs.enumerated() {
            guard places.indices.contains(index) else {
                pair.speak.isHidden = true
                pair.copy.isHidden = true
                continue
            }
            let place = places[index]
            pair.speak.face = isReading(place) ? .stop : .speak
            pair.copy.face = copied?.isSame(as: place) == true ? .copied : .copy
            // Three cells each. The symbol in the middle of the first begins about where the text does.
            var frame = NSRect(x: max((CGFloat(place.column) - 0.5) * cell.width, 0),
                               y: view.bounds.height - CGFloat(place.rows.upperBound + 1) * cell.height,
                               width: 3 * cell.width, height: cell.height)
            for button in [pair.speak, pair.copy] {
                button.place = place
                button.contentTintColor = view.nativeForegroundColor
                button.show(at: frame)
                frame.origin.x += frame.width
            }
        }
    }

    private func addButton(_ action: Selector, to view: NSView) -> IconButton {
        let button = IconButton(frame: .zero)
        button.target = self
        button.action = action
        button.onRelease = { [weak self] in self?.update() }
        view.addSubview(button)
        return button
    }

    /// The message a button stands under, unless the screen has moved on since.
    private func message(of button: IconButton) -> (Place, ConversationReference)? {
        check()
        guard let place = button.place, places.contains(place), let reference, conversation() == reference else { return nil }
        return (place, reference)
    }

    @objc private func speak(_ button: IconButton) {
        if button.face == .stop {
            if let place = button.place, isReading(place) { speaker.stop() }
        } else if let (place, reference) = message(of: button) {
            reading = place
            speaker.read(place.text, in: tab) { [finder = speaker.finder] in await finder.latest(place.text, of: reference) }
        }
    }

    @objc private func copyMessage(_ button: IconButton) {
        guard let (place, reference) = message(of: button) else { return }
        Task {
            let text = await speaker.finder.latest(place.text, of: reference)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = place
            update()
            try? await Task.sleep(for: .seconds(1))
            // Another one may have been copied since.
            if copied == place { copied = nil }
            update()
        }
    }
}

/// Pale until the mouse is over it. The keyboard stays with the terminal.
private final class IconButton: NSButton {
    enum Face: String {
        case speak = "speaker.wave.2", stop = "stop.fill", copy = "square.on.square", copied = "checkmark"

        var title: String {
            switch self {
            case .speak: "Read aloud"
            case .stop: "Stop reading"
            case .copy: "Copy message"
            case .copied: "Copied"
            }
        }
    }

    var place: SpokenMessages.Place?
    var onRelease: () -> Void = {}
    private(set) var isPressed = false
    var face: Face? {
        didSet {
            guard let face, face != oldValue else { return }
            image = NSImage(systemSymbolName: face.rawValue, accessibilityDescription: face.title)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
            toolTip = face.title
            setAccessibilityLabel(face.title)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        refusesFirstResponder = true
        autoresizingMask = [.maxXMargin, .minYMargin]
        isHidden = true
        // Without `.mouseMoved`, for which macOS 26 may send clicks nobody made.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(at new: NSRect) {
        guard isHidden || frame != new else { return }
        frame = new
        isHidden = false
        // It may have come to the mouse, or left it.
        let mouse = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }
        light(mouse.map(bounds.contains) ?? false)
    }

    private func light(_ isOn: Bool) { alphaValue = isOn ? 1 : 0.5 }

    override func mouseEntered(with event: NSEvent) { light(true) }
    override func mouseExited(with event: NSEvent) { light(false) }

    /// Returns with the release, after the action.
    override func mouseDown(with event: NSEvent) {
        isPressed = true
        super.mouseDown(with: event)
        isPressed = false
        onRelease()
    }
}

import ConsoleCore
import Darwin
import SwiftTerm

/// Types dictated words into the program of a tab as keys would, and corrects them as the recognition does.
@MainActor
final class Typist {
    private static let pause = Duration.milliseconds(15)
    /// How long a program may leave what was typed unread before the next step is sent all the same.
    private static let patience = 40

    private var input = DictatedInput()
    private let process: LocalProcess?
    /// In place of a process, in the demo.
    private weak var screen: SwiftTerm.TerminalView?
    private var isTyping = false

    init(process: LocalProcess) { self.process = process }
    init(screen: SwiftTerm.TerminalView) {
        process = nil
        self.screen = screen
    }

    func take(_ event: DictationEvent) {
        switch event {
        case .draft(let text): input.setDraft(text)
        case .text(let text): input.confirm(text)
        case .ended: input.finish()
        case .preparing, .listening, .finishing: return
        }
        type()
    }

    /// Before a key gets there: all that was heard goes first, and stays.
    func inputChanged(by characters: String) {
        input.finish()
        while let step = input.next() { send(step) {} }
        input.changed(by: characters)
    }

    func drop() { input.drop() }

    /// One step at a time. The program must have read one before it gets the next, or it finds both in one read
    /// and may take them for something else. Meanwhile newer words replace those still to be typed.
    private func type() {
        guard !isTyping, let step = input.next() else { return }
        isTyping = true
        send(step) { [weak self] in
            Task { @MainActor in
                await self?.waitUntilRead()
                self?.isTyping = false
                self?.type()
            }
        }
    }

    private func waitUntilRead() async {
        for _ in 0..<Self.patience {
            let isRead = unread == 0
            // Also after the read: the program has yet to take it in.
            try? await Task.sleep(for: Self.pause)
            if isRead { return }
        }
    }

    private func send(_ step: DictatedInput.Step, then done: @escaping @Sendable () -> Void) {
        guard let process else {
            switch step {
            case .erase(let count): screen?.feed(text: String(repeating: "\u{8} \u{8}", count: count))
            case .type(let text): screen?.feed(text: text)
            }
            return done()
        }
        let bytes = switch step {
        case .erase(let count): [UInt8](repeating: 0x7F, count: count)
        case .type(let text): Array(text.utf8)
        }
        // The way the keys go, so that the order holds.
        process.send(data: bytes[...]) { _ in done() }
    }

    /// Bytes the program has not read yet. A terminal that takes whole lines counts none.
    private var unread: Int32 {
        guard let process, process.childfd >= 0, let name = ptsname(process.childfd) else { return 0 }
        let terminal = open(name, O_RDONLY | O_NOCTTY | O_NONBLOCK)
        guard terminal >= 0 else { return 0 }
        defer { close(terminal) }
        var count: Int32 = 0
        // FIONREAD, a macro Swift does not import.
        return ioctl(terminal, 0x4004_667F, &count) == 0 ? count : 0
    }
}

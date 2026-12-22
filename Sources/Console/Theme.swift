import ConsoleCore
import ConsoleCore
import SwiftTerm
import SwiftUI

enum Theme {
    static let windowGradient = LinearGradient(
        colors: [Color(red: 0.055, green: 0.055, blue: 0.063), Color(red: 0.027, green: 0.066, blue: 0.078)],
        startPoint: .top, endPoint: .bottom)
    static let terminalBackground = NSColor(red: 0.030, green: 0.038, blue: 0.046, alpha: 1)
    /// The 16 ANSI colours, tuned to the window: cool and soft on near black. Blue carries the links,
    /// so it stays light; the green is the one of the tick.
    static let palette: [SwiftTerm.Color] = [
        // black, red, green, yellow, blue, magenta, cyan, white
        0x39454d, 0xf07a80, 0x66c98c, 0xe6c07b, 0x6fc3e8, 0xb3a1ee, 0x5fd3d0, 0xc6d0d6,
        // the same, brighter
        0x62717b, 0xff979c, 0x86e0a8, 0xf5d599, 0x93d6f5, 0xcbbcfb, 0x86e8e4, 0xeef4f6
    ].map { (hex: Int) in
        // 8 bits per channel, stretched to the 16 that SwiftTerm takes.
        SwiftTerm.Color(red: UInt16(hex >> 16 & 0xff) * 257, green: UInt16(hex >> 8 & 0xff) * 257,
                        blue: UInt16(hex & 0xff) * 257)
    }
    /// The orange of Claude.
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    /// The colour an agent is shown in.
    static func tint(_ agent: Agent) -> SwiftUI.Color {
        switch agent {
        case .claude: claude
        case .codex: SwiftUI.Color(red: 0.62, green: 0.71, blue: 1.0)
        case .opencode: SwiftUI.Color(red: 0.98, green: 0.70, blue: 0.51)
        }
    }
    static let cursor = NSColor(red: 0.37, green: 0.83, blue: 0.82, alpha: 1)
    static let selection = NSColor(red: 0.16, green: 0.36, blue: 0.44, alpha: 1)
    static let cardFill = Color.white.opacity(0.04)
    static let cardRadius: CGFloat = 20
}

extension SessionStatus {
    var title: String {
        switch self {
        case .idle: "открыт"
        case .working: "работает"
        case .waiting: "ждёт вас"
        case .done: "готово"
        }
    }
}

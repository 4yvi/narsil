import ConsoleCore
import SwiftTerm
import SwiftUI

enum Theme {
    static let windowGradient = LinearGradient(
        colors: [Color(red: 0.055, green: 0.055, blue: 0.063), Color(red: 0.027, green: 0.066, blue: 0.078)],
        startPoint: .top, endPoint: .bottom)
    /// The colours of the terminal, which takes plain values and not ones that follow the system.
    struct TerminalColors {
        let background: NSColor
        let foreground: NSColor
        let cursor: NSColor
        let selection: NSColor
        /// The 16 ANSI colours: black, red, green, yellow, blue, magenta, cyan, white, then the same, brighter.
        let palette: [SwiftTerm.Color]
    }
    /// Cool and soft on near black. Blue carries the links, so it stays light; the green is the one of the tick.
    static let darkTerminal = TerminalColors(
        background: NSColor(red: 0.030, green: 0.038, blue: 0.046, alpha: 1),
        foreground: NSColor(white: 0.90, alpha: 1),
        cursor: NSColor(white: 0.90, alpha: 1),
        selection: NSColor(red: 0.16, green: 0.36, blue: 0.44, alpha: 1),
        palette: ansi([
            0x39454d, 0xf07a80, 0x66c98c, 0xe6c07b, 0x6fc3e8, 0xb3a1ee, 0x5fd3d0, 0xc6d0d6,
            0x62717b, 0xff979c, 0x86e0a8, 0xf5d599, 0x93d6f5, 0xcbbcfb, 0x86e8e4, 0xeef4f6
        ]))
    /// Deep enough to read on near white; "white" stays a grey that can still be seen.
    static let lightTerminal = TerminalColors(
        background: NSColor(red: 0.985, green: 0.988, blue: 0.992, alpha: 1),
        foreground: NSColor(red: 0.11, green: 0.13, blue: 0.15, alpha: 1),
        cursor: NSColor(white: 0.20, alpha: 1),
        selection: NSColor(red: 0.74, green: 0.85, blue: 0.97, alpha: 1),
        palette: ansi([
            0x1f2529, 0xc4333c, 0x1f7a45, 0x8a5a00, 0x1565c0, 0x7443c4, 0x0f7378, 0x6a757c,
            0x59646b, 0xb3262f, 0x17663a, 0x734b00, 0x0f55a6, 0x6234ad, 0x0b6166, 0x3a4349
        ]))

    static func terminal(_ look: Look) -> TerminalColors { look == .light ? lightTerminal : darkTerminal }

    private static func ansi(_ colors: [Int]) -> [SwiftTerm.Color] {
        // 8 bits per channel, stretched to the 16 that SwiftTerm takes.
        colors.map { hex in
            SwiftTerm.Color(red: UInt16(hex >> 16 & 0xff) * 257, green: UInt16(hex >> 8 & 0xff) * 257,
                            blue: UInt16(hex & 0xff) * 257)
        }
    }

    /// A colour that follows the appearance of the view it is drawn in.
    static func adaptive(light: NSColor, dark: NSColor) -> SwiftUI.Color {
        SwiftUI.Color(nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    /// The orange of Claude.
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    /// Of the sun that holds the Mac awake; deeper on white, where a bright yellow is lost.
    static let sunYellow = adaptive(light: NSColor(red: 0.90, green: 0.66, blue: 0.0, alpha: 1),
                                    dark: NSColor(red: 1.0, green: 0.84, blue: 0.22, alpha: 1))
    /// The colour an agent is shown in.
    static func tint(_ agent: Agent) -> SwiftUI.Color {
        switch agent {
        case .claude: claude
        case .codex: adaptive(light: NSColor(red: 0.29, green: 0.40, blue: 0.86, alpha: 1),
                              dark: NSColor(red: 0.62, green: 0.71, blue: 1.0, alpha: 1))
        case .opencode: adaptive(light: NSColor(red: 0.80, green: 0.42, blue: 0.16, alpha: 1),
                                 dark: NSColor(red: 0.98, green: 0.70, blue: 0.51, alpha: 1))
        }
    }
    static let ready = adaptive(light: NSColor(red: 0.13, green: 0.55, blue: 0.27, alpha: 1),
                                dark: NSColor(red: 0.40, green: 0.75, blue: 0.45, alpha: 1))
    /// The sidebar and the tabs: faint over the solid dark window; over glass black in the clear theme
    /// and frosted, letting the desktop tint through, in the light one. The cards on the sidebar are faint.
    static func sidebarTint(_ look: Look) -> SwiftUI.Color {
        switch look {
        case .light: .white.opacity(0.38)
        case .dark: .black.opacity(0.45)
        case .clear: SwiftUI.Color(white: 0.02, opacity: 0.82)
        }
    }
    static func tabFill(_ look: Look, isSelected: Bool) -> SwiftUI.Color {
        switch look {
        case .light: .white.opacity(isSelected ? 0.82 : 0.38)
        case .dark: .white.opacity(isSelected ? 0.12 : 0.04)
        // The black of the terminal; an edge marks the selected tab.
        case .clear: SwiftUI.Color(nsColor: darkTerminal.background)
        }
    }
    static let cardFill = adaptive(light: NSColor(white: 0, alpha: 0.045), dark: NSColor(white: 1, alpha: 0.04))
    static let cardRadius: CGFloat = 20
}

/// How the window is drawn.
enum Look {
    case light, dark, clear
}

/// Light, dark, dark on see-through glass, or whichever of the first two macOS is set to.
enum Appearance: String, CaseIterable {
    case system, light, dark, clear

    /// The choice made earlier; the clear theme at the first start.
    static var saved: Appearance {
        Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .clear
    }
    var title: String {
        switch self {
        case .system: "Match System"
        case .light: "Light"
        case .dark: "Dark"
        case .clear: "Clear"
        }
    }
    /// Nil leaves the choice to macOS.
    var system: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        // Clear is dark panels with white text, whatever macOS is set to.
        case .dark, .clear: NSAppearance(named: .darkAqua)
        }
    }

    func look(in scheme: ColorScheme) -> Look {
        if self == .clear { return .clear }
        return scheme == .dark ? .dark : .light
    }
}

extension SessionStatus {
    var title: String {
        switch self {
        case .idle: "open"
        case .working: "working"
        case .waiting: "needs you"
        case .done: "done"
        }
    }
}

import ConsoleCore
import SwiftUI

enum Theme {
    static let windowGradient = LinearGradient(
        colors: [Color(red: 0.055, green: 0.055, blue: 0.063), Color(red: 0.027, green: 0.066, blue: 0.078)],
        startPoint: .top, endPoint: .bottom)
    static let terminalBackground = NSColor(red: 0.030, green: 0.038, blue: 0.046, alpha: 1)
    static let cardFill = Color.white.opacity(0.04)
    static let cardRadius: CGFloat = 20
}

extension SessionStatus {
    var title: String {
        switch self {
        case .working: "работает"
        case .waiting: "ждёт вас"
        case .done: "готово"
        }
    }

    var tint: Color {
        switch self {
        case .working: .cyan
        case .waiting: .orange
        case .done: Color(red: 0.36, green: 0.80, blue: 0.56)
        }
    }
}

struct StatusDot: View {
    let status: SessionStatus?

    var body: some View {
        Circle()
            .fill(status?.tint ?? Color.secondary.opacity(0.4))
            .frame(width: 8, height: 8)
            .help(status?.title ?? "")
            .accessibilityLabel(status?.title ?? "")
    }
}

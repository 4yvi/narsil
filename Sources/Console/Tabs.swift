import ConsoleCore
import SwiftUI

struct TabBar: View {
    @Environment(AppModel.self) private var model
    let project: Project

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(model.workspace.sessions(of: project.id)) { TabItem(session: $0) }
                }
            }
            .scrollIndicators(.never)
            Menu {
                NewSessionButtons()
            } label: {
                Image(systemName: "plus").accessibilityLabel("Новая вкладка")
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        // Leaves room for the window buttons when the sidebar is hidden.
        .padding(.leading, model.showSidebar ? 0 : 116)
        .frame(height: 34)
    }
}

struct TabItem: View {
    @Environment(AppModel.self) private var model
    let session: Session

    var body: some View {
        let isSelected = model.workspace.selectedSession == session.id
        HStack(spacing: 8) {
            Button { model.select(session: session.id) } label: {
                HStack(spacing: 8) {
                    SessionIcon(session: session)
                    Text(session.title)
                    StatusMark(status: model.statuses[session.id])
                    ShortcutHint(session: session)
                }
                .contentShape(.rect)
            }
            Button("Закрыть \(session.title)", systemImage: "xmark") { model.close(session.id) }
                .labelStyle(.iconOnly)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(isSelected ? Color.white.opacity(0.12) : Theme.cardFill, in: .capsule)
    }
}

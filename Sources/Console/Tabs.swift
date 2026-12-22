import ConsoleCore
import SwiftUI

/// The terminals of every folder, so that switching folders hides none.
struct TabBar: View {
    @Environment(AppModel.self) private var model
    let project: Project

    var body: some View {
        HStack(spacing: 6) {
            // Scrolls only when the tabs do not fit, so that the empty rest stays part of the title bar.
            ViewThatFits(in: .horizontal) {
                tabs
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) { tabs }
                        .scrollIndicators(.never)
                        .onAppear { scroll.scrollTo(model.workspace.selectedSession) }
                        .onChange(of: model.workspace.selectedSession) { _, id in scroll.scrollTo(id) }
                }
            }
            Spacer(minLength: 0)
            GlassEffectContainer {
                HStack(spacing: 8) { FolderButtons(project: project) }
                    .buttonStyle(.glass)
            }
        }
        // Leaves room for the window buttons when the sidebar is hidden.
        .padding(.leading, model.showSidebar ? 0 : 116)
        .frame(height: 34)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(model.workspace.orderedSessions) { TabItem(session: $0).id($0.id) }
        }
    }
}

struct TabItem: View {
    @Environment(AppModel.self) private var model
    let session: Session

    var body: some View {
        let isSelected = model.workspace.selectedSession == session.id
        let title = model.title(of: session)
        HStack(spacing: 8) {
            Button { model.select(session: session.id) } label: {
                HStack(spacing: 8) {
                    SessionIcon(session: session)
                    Text(title).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220)
                    StatusMark(status: model.statuses[session.id], agent: session.kind.agent ?? .claude)
                    ShortcutHint(session: session)
                }
                .contentShape(.rect)
            }
            .help(title)
            Button("Закрыть \(title)", systemImage: "xmark") { model.close(session.id) }
                .labelStyle(.iconOnly)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(isSelected ? Color.white.opacity(0.12) : Theme.cardFill, in: .capsule)
    }
}

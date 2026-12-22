import ConsoleCore
import SwiftUI

/// The terminals of every folder, so that switching folders hides none.
struct TabBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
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
            HStack(spacing: 6) {
                FolderButtons(project: project, inTitleBar: true)
                KeepAwakeButton().hoverHighlight()
            }
            // The fill of the tabs beside them; in the dark window that one is too faint for a button.
            .buttonStyle(PanelButtonStyle(fill: model.appearance.look(in: colorScheme) == .dark
                ? .white.opacity(0.08)
                : Theme.tabFill(model.appearance.look(in: colorScheme), isSelected: false)))
        }
        .frame(height: 34)
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(model.workspace.orderedSessions) { TabItem(session: $0).id($0.id) }
        }
    }
}

/// Lit while the switch is on.
struct KeepAwakeButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isOn = model.keepsAwake
        Button("Keep the Mac awake while agents work", systemImage: isOn ? "sun.max.fill" : "sun.max") {
            model.keepsAwake.toggle()
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(isOn ? Theme.claude : Color.secondary)
        .frame(width: 22, height: 22)
        .contentShape(.rect)
        .hint(isOn ? "On: screen stays on while agents work" : "Keep the Mac awake while agents work")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct TabItem: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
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
            Button("Close \(title)", systemImage: "xmark") { model.close(session.id) }
                .labelStyle(.iconOnly)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .contentShape(.rect)
                .hoverHighlight(cornerRadius: 9)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Theme.tabFill(model.appearance.look(in: colorScheme), isSelected: isSelected), in: .capsule)
        .overlay {
            if isSelected, model.appearance == .clear { Capsule().strokeBorder(.white.opacity(0.3)) }
        }
        .hoverHighlight(cornerRadius: 15)
    }
}

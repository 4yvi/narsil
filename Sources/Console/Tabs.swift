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
                HStack(spacing: 8) {
                    FolderButtons(project: project)
                    KeepAwakeButton()
                    KeepScreenOnButton()
                }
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

struct KeepAwakeButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SwitchButton(title: "Keep Mac awake while agents work", symbol: "cup.and.saucer", isOn: $model.keepsAwake,
                     state: "The Mac will not sleep while an agent works")
    }
}

struct KeepScreenOnButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SwitchButton(title: "Keep the screen on while agents work", symbol: "sun.max", isOn: $model.keepsScreenOn,
                     state: "The screen will stay on while an agent works")
    }
}

/// A button of the top corner that is lit, with its symbol filled, while on.
private struct SwitchButton: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool
    /// The tooltip while on.
    let state: String

    var body: some View {
        Button(title, systemImage: isOn ? "\(symbol).fill" : symbol) { isOn.toggle() }
            .labelStyle(.iconOnly)
            .foregroundStyle(isOn ? Theme.claude : Color.secondary)
            .frame(width: 22, height: 22)
            .contentShape(.rect)
            .help(isOn ? state : title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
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
            Button("Close \(title)", systemImage: "xmark") { model.close(session.id) }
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

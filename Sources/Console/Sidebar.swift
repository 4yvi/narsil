import ConsoleCore
import SwiftUI

struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.workspace.projects) { project in
                        ProjectRows(project: project)
                    }
                }
                .padding(10)
            }
            UsageView()
            Button("Добавить папку", systemImage: "folder.badge.plus") { model.chooseFolder() }
                .buttonStyle(.glass)
                .padding(10)
        }
    }
}

struct ProjectRows: View {
    @Environment(AppModel.self) private var model
    let project: Project

    var body: some View {
        HStack(spacing: 4) {
            SidebarRow(isSelected: model.workspace.selectedProject == project.id
                       && model.workspace.selectedSession == nil) {
                model.select(project: project.id)
            } label: {
                Image(systemName: "folder.fill").foregroundStyle(.secondary).frame(width: 20)
                Text(project.name).font(.headline).lineLimit(1)
                Spacer()
            }
            FolderButtons(project: project)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .help(project.path)
        .contextMenu {
            Button("Показать в Finder") { model.showInFinder(project) }
            Button("Убрать из списка") { model.removeProject(project.id) }
        }
        .padding(.top, 8)

        ForEach(model.workspace.sessions(of: project.id)) { session in
            SidebarRow(isSelected: model.workspace.selectedSession == session.id) {
                model.select(session: session.id)
            } label: {
                SessionIcon(session: session).frame(width: 20)
                Text(model.title(of: session)).lineLimit(1).truncationMode(.middle)
                Spacer()
                StatusMark(status: model.statuses[session.id], agent: session.kind.agent ?? .claude)
                ShortcutHint(session: session)
            }
            .padding(.leading, 14)
            .contextMenu { Button("Закрыть вкладку") { model.close(session.id) } }
        }
    }
}

/// Show the folder in Finder, or open one more terminal in it.
struct FolderButtons: View {
    @Environment(AppModel.self) private var model
    let project: Project

    var body: some View {
        Button("Открыть \(project.name) в Finder", systemImage: "folder") {
            model.showInFinder(project)
        }
        .labelStyle(.iconOnly)
        .frame(width: 22, height: 22)
        .contentShape(.rect)
        .help("Открыть в Finder")
        Button("Новый терминал в \(project.name)", systemImage: "plus") { model.add(.shell, to: project.id) }
            .labelStyle(.iconOnly)
            .frame(width: 22, height: 22)
            .contentShape(.rect)
            .help("Новый терминал")
    }
}

/// The key that brings this tab forward; only the first nine have one.
struct ShortcutHint: View {
    @Environment(AppModel.self) private var model
    let session: Session

    var body: some View {
        if let index = model.workspace.orderedSessions.firstIndex(where: { $0.id == session.id }), index < 9 {
            Text("⌘\(index + 1)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 5))
        }
    }
}

struct SidebarRow<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { label }
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(isSelected ? Color.white.opacity(0.1) : .clear, in: .rect(cornerRadius: 10))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

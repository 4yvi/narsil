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
            HStack {
                Button("Add Folder", systemImage: "folder.badge.plus") { model.chooseFolder() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(PanelButtonStyle(isRound: true))
                    .hoverHighlight(cornerRadius: PanelButtonStyle.roundSize / 2)
                    .help("Add Folder… (⌘O)")
                Spacer()
                DictationButton()
            }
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
            Button("Show in Finder") { model.showInFinder(project) }
            Button("Remove from List") { model.removeProject(project.id) }
        }
        .padding(.top, 8)

        ForEach(model.workspace.sessions(of: project.id)) { session in
            SidebarRow(isSelected: model.preview == nil && model.workspace.selectedSession == session.id) {
                model.select(session: session.id)
            } label: {
                SessionIcon(session: session).frame(width: 20)
                Text(model.title(of: session)).lineLimit(1).truncationMode(.middle)
                Spacer()
                StatusMark(status: model.statuses[session.id], agent: session.kind.agent ?? .claude)
                ShortcutHint(session: session)
            }
            .padding(.leading, 14)
            .contextMenu { Button("Close Tab") { model.close(session.id) } }
        }
        RecentRows(project: project)
    }
}

/// The folder's past conversations, folded away until asked for.
struct RecentRows: View {
    @Environment(AppModel.self) private var model
    let project: Project

    var body: some View {
        let isShown = model.recentShown.contains(project.path)
        let recent = isShown ? model.recent(of: project) : nil
        let page = recent?.page.flatMap { $0.total > 0 ? $0 : nil }
        HStack(spacing: 2) {
            SidebarRow(isSelected: false) {
                model.toggleRecent(project)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isShown ? 90 : 0))
                    .frame(width: 20)
                Text("Recent").font(.callout).fixedSize()
                Spacer(minLength: 0)
                if let page {
                    Text(page.title).font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .accessibilityLabel("Recent")
            .accessibilityValue([isShown ? "shown" : "hidden", page?.spokenTitle].compactMap(\.self).joined(separator: ", "))
            if let page, !(page.isFirst && page.isLast) {
                pageButton("Newer sessions", "chevron.up", to: page.index - 1).disabled(page.isFirst)
                pageButton("Older sessions", "chevron.down", to: page.index + 1).disabled(page.isLast)
            }
        }
        .foregroundStyle(.secondary)
        .padding(.leading, 14)

        if let sessions = recent?.sessions {
            ForEach(sessions) { session in
                SidebarRow(isSelected: model.preview?.session.id == session.id) {
                    model.show(session, of: project)
                } label: {
                    AgentMark(agent: session.agent).grayscale(1).opacity(0.6).frame(width: 20)
                    Text(session.title).font(.callout).lineLimit(1).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(Self.when(session.date)).font(.caption).foregroundStyle(.tertiary)
                }
                .padding(.leading, 14)
                .help(session.title)
            }
            if sessions.isEmpty {
                Text("No past sessions")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 48)
                    .padding(.vertical, 3)
            }
        }
    }

    private func pageButton(_ title: String, _ icon: String, to page: Int) -> some View {
        Button { model.turnRecent(project, to: page) } label: {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverHighlight(cornerRadius: 6)
        .accessibilityLabel(title)
        .help(title)
    }

    /// The time for today, the day otherwise.
    private static func when(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        return date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
    }
}

/// Show the folder in Finder, or open one more terminal in it.
struct FolderButtons: View {
    @Environment(AppModel.self) private var model
    let project: Project
    /// In the top edge, where `help` shows nothing, the buttons carry captions of their own.
    var inTitleBar = false

    var body: some View {
        Button("Open \(project.name) in Finder", systemImage: "folder") {
            model.showInFinder(project)
        }
        .labelStyle(.iconOnly)
        .frame(width: inTitleBar ? nil : 22, height: inTitleBar ? nil : 22)
        .contentShape(.rect)
        .modifier(FolderCaption(text: "Open in Finder", inTitleBar: inTitleBar))
        .hoverHighlight(cornerRadius: inTitleBar ? 8 : 6)
        Button("New terminal in \(project.name)", systemImage: "plus") { model.add(.shell, to: project.id) }
            .labelStyle(.iconOnly)
            .frame(width: inTitleBar ? nil : 22, height: inTitleBar ? nil : 22)
            .contentShape(.rect)
            .modifier(FolderCaption(text: "New terminal (⌘T)", inTitleBar: inTitleBar))
            .hoverHighlight(cornerRadius: inTitleBar ? 8 : 6)
    }
}

private struct FolderCaption: ViewModifier {
    let text: String
    let inTitleBar: Bool

    func body(content: Self.Content) -> some View {
        if inTitleBar {
            content.hint(text)
        } else {
            content.help(text)
        }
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
                .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 5))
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
        .background(isSelected ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 10))
        .hoverHighlight(cornerRadius: 10)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

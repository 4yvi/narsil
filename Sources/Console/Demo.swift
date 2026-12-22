import ConsoleCore
import SwiftUI

/// Invented content for the screenshots in the README: `Narsil.app/Contents/MacOS/Console --demo [scene]`.
/// Nothing is read from disk, started or saved.
struct Demo {
    enum Scene: String {
        /// The main window with a tab of each agent in front, and the sheet of all icons.
        case claude, codex, opencode, terminal, statuses
        /// The past conversations of a folder unfolded, and one of them on screen.
        case history
    }

    private struct Tab {
        let id = UUID()
        let project: Int
        let kind: SessionKind
        let title: String
        var status: SessionStatus?
    }

    let scene: Scene
    private let tabs: [Tab] = [
        Tab(project: 0, kind: .claude, title: "Fix the flaky checkout test", status: .working),
        Tab(project: 0, kind: .codex, title: "Rate limit for /orders", status: .done),
        Tab(project: 0, kind: .shell, title: "~/Projects/shop-api"),
        Tab(project: 1, kind: .opencode, title: "New hero section", status: .waiting),
        Tab(project: 1, kind: .claude, title: "Which font to use?", status: .waiting),
        Tab(project: 2, kind: .claude, title: "Onboarding screens", status: .done),
        Tab(project: 2, kind: .codex, title: "Migrate to async/await", status: .working)
    ]
    private let projectNames = ["shop-api", "landing", "mobile-app"]

    static func fromArguments(_ arguments: [String] = CommandLine.arguments) -> Demo? {
        guard let index = arguments.firstIndex(of: "--demo") else { return nil }
        let name = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
        return Demo(scene: Scene(rawValue: name) ?? .claude)
    }

    var workspace: Workspace {
        var workspace = Workspace()
        let projects = projectNames.map { workspace.addProject(path: "/Users/demo/Projects/\($0)").id }
        let ids = tabs.map { tab in
            // The workspace gives out its own ids; the tabs are matched by their order.
            workspace.addSession(tab.kind, to: projects[tab.project])?.id
        }
        let front = switch scene {
        case .claude, .statuses, .history: 0
        case .codex: 1
        case .terminal: 2
        case .opencode: 3
        }
        if let id = ids[front] { workspace.select(session: id) }
        return Self.renamed(workspace, to: tabs.map(\.id))
    }

    /// Gives the tabs the ids of the demo, so that statuses and titles find them.
    private static func renamed(_ workspace: Workspace, to ids: [UUID]) -> Workspace {
        guard let data = try? JSONEncoder().encode(workspace), var text = String(data: data, encoding: .utf8)
        else { return workspace }
        for (session, id) in zip(workspace.sessions, ids) {
            text = text.replacingOccurrences(of: session.id.uuidString, with: id.uuidString)
        }
        return (try? JSONDecoder().decode(Workspace.self, from: Data(text.utf8))) ?? workspace
    }

    var past: [String: [PastSession]] {
        func session(_ agent: Agent, _ number: Int, _ title: String, hours: Double) -> PastSession {
            PastSession(agent: agent, id: "demo-\(number)", title: title,
                        date: .now.addingTimeInterval(-hours * 3600), source: URL(fileURLWithPath: "/dev/null"))
        }
        return ["/Users/demo/Projects/shop-api": [
            session(.claude, 1, "Add idempotency keys to payments", hours: 3),
            session(.codex, 2, "Why is the cart total rounded?", hours: 27),
            session(.opencode, 3, "Docker image is 1.2 GB", hours: 49),
            session(.claude, 4, "Update the API changelog", hours: 98),
            session(.codex, 5, "Remove the legacy coupon code", hours: 190)
        ]]
    }

    var recentShown: Set<String> { scene == .history ? ["/Users/demo/Projects/shop-api"] : [] }

    var preview: PastSession? {
        scene == .history ? past["/Users/demo/Projects/shop-api"]?.first : nil
    }

    func transcript(of session: PastSession) -> String { Self.text(of: session) }

    static func text(of session: PastSession) -> String {
        Transcript.render(DemoOutput.past(session.title), as: session.agent)
    }

    var statuses: [UUID: SessionStatus] {
        Dictionary(uniqueKeysWithValues: tabs.compactMap { tab in tab.status.map { (tab.id, $0) } })
    }

    var titles: [UUID: String] {
        Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, $0.title) })
    }

    static var usage: [Agent: [Usage.Limit]] {
        func limit(_ title: String, _ used: Double, hours: Double) -> Usage.Limit {
            Usage.Limit(title: title, usedPercentage: used, resetsAt: .now.addingTimeInterval(hours * 3600))
        }
        return [
            .claude: [limit("Session", 42, hours: 2), limit("Week", 63, hours: 50), limit("Week · Fable", 18, hours: 50)],
            .codex: [limit("Session", 27, hours: 3), limit("Week", 92, hours: 75)],
            .opencode: [limit("Session", 8, hours: 4), limit("Week", 34, hours: 100)]
        ]
    }

    func output(of id: UUID) -> String {
        switch tabs.first(where: { $0.id == id })?.kind {
        case .claude: DemoOutput.claude
        case .codex: DemoOutput.codex
        case .opencode: DemoOutput.opencode
        default: DemoOutput.shell
        }
    }
}

/// Every icon in every status, as the sidebar draws them.
struct StatusSheet: View {
    private let columns: [(title: String, status: SessionStatus)] = [
        ("Open", .idle), ("Working", .working), ("Needs you", .waiting), ("Done", .done)
    ]

    var body: some View {
        Grid(horizontalSpacing: 48, verticalSpacing: 28) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(columns, id: \.title) { Text($0.title).font(.headline).foregroundStyle(.secondary) }
            }
            ForEach(Agent.allCases, id: \.self) { agent in
                GridRow {
                    Text(agent.name).font(.headline).gridColumnAlignment(.leading)
                    ForEach(columns, id: \.title) { column in
                        HStack(spacing: 14) {
                            AgentMark(agent: agent, size: 22, isWorking: column.status == .working)
                            StatusMark(status: column.status, agent: agent).scaleEffect(1.6).frame(width: 34)
                        }
                    }
                }
            }
            GridRow {
                Text("Terminal").font(.headline)
                Image(systemName: "terminal").font(.system(size: 22)).foregroundStyle(.secondary)
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.windowGradient.ignoresSafeArea())
    }
}

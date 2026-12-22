import ConsoleCore
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate {
    var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // Notifications need a bundle; `swift run` has none.
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// A click on a notification opens its tab.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["session"] as? String
        if let id, let session = UUID(uuidString: id) { model?.select(session: session) }
        NSApp.activate()
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler handler: @escaping (UNNotificationPresentationOptions) -> Void) {
        handler([.banner, .sound])
    }

    func applicationWillTerminate(_ notification: Notification) { model?.stopAll() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ConsoleApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Pult", id: "main") {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .frame(minWidth: 820, minHeight: 500)
                .onAppear { delegate.model = model }
        }
        .defaultSize(width: 1240, height: 800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Новый Claude Code") { model.add(.claude) }.keyboardShortcut("n")
                Button("Новый терминал") { model.add(.shell) }.keyboardShortcut("t")
                Button("Добавить папку…") { model.chooseFolder() }.keyboardShortcut("o")
                Divider()
                Button("Закрыть вкладку") {
                    if let id = model.workspace.selectedSession { model.close(id) } else { NSApp.keyWindow?.close() }
                }
                .keyboardShortcut("w")
            }
            // Its "Close" would take ⌘W from the tabs.
            CommandGroup(replacing: .saveItem) {}
            CommandMenu("Вкладки") {
                ForEach(1...9, id: \.self) { number in
                    Button("Вкладка \(number)") { model.selectTab(at: number - 1) }
                        .keyboardShortcut(KeyEquivalent(Character("\(number)")))
                }
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            if model.showSidebar {
                Sidebar()
                    .frame(width: 250)
                    .glassEffect(.regular.tint(.black.opacity(0.45)), in: .rect(cornerRadius: 22))
                    .padding(EdgeInsets(top: 52, leading: 10, bottom: 10, trailing: 0))
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            Content()
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .topLeading) {
            Button("Боковая панель", systemImage: "sidebar.leading") {
                withAnimation { model.showSidebar.toggle() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .keyboardShortcut("s", modifiers: [.command, .control])
            .frame(height: 32)
            .padding(.leading, 86)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(Theme.windowGradient.ignoresSafeArea())
        .alert("Что-то пошло не так", isPresented: Binding(get: { model.failure != nil },
                                                          set: { if !$0 { model.failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.failure ?? "")
        }
    }
}

struct Content: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let project = model.workspace.currentProject {
            VStack(spacing: 10) {
                TabBar(project: project)
                if let session = model.workspace.currentSession {
                    SessionView(session: session).id(session.id)
                } else {
                    ContentUnavailableView {
                        Label(project.name, systemImage: "terminal")
                    } description: {
                        Text("Вкладок пока нет")
                    } actions: {
                        NewSessionButtons()
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        } else {
            ContentUnavailableView {
                Label("Добавьте папку проекта", systemImage: "folder.badge.plus")
            } actions: {
                Button("Добавить папку…") { model.chooseFolder() }.buttonStyle(.glassProminent)
            }
        }
    }
}

struct SessionView: View {
    @Environment(AppModel.self) private var model
    let session: Session
    /// Bumped to ask for a new process after the old one has ended.
    @State private var generation = 0

    var body: some View {
        if let terminal = model.terminal(for: session) {
            TerminalPane(terminal: terminal)
                .id(generation)
                .padding(10)
                .background(Color(nsColor: Theme.terminalBackground), in: .rect(cornerRadius: Theme.cardRadius))
                .overlay(alignment: .bottom) {
                    if model.exited.contains(session.id) {
                        HStack(spacing: 12) {
                            Text("Процесс завершён")
                            Button("Запустить снова") {
                                model.restart(session.id)
                                generation += 1
                            }
                        }
                        .padding(10)
                        .glassEffect()
                        .padding(14)
                    }
                }
        }
    }
}

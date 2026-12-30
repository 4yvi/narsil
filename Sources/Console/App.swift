import ConsoleCore
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate {
    var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(openLink(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification,
                                               object: nil)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // Notifications need a bundle; `swift run` has none.
        guard Bundle.main.bundleIdentifier != nil, model?.demo == nil, Demo.fromArguments() == nil else { return }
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

    /// The scheme is not declared in Info.plist on purpose: macOS still delivers a link addressed to this very app,
    /// while web pages cannot call it. Not `application(_:open:)`: before calling it SwiftUI closes the window
    /// and opens it again.
    @objc private func openLink(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: text), let pid = TabLink.pid(from: url) else { return }
        // There are no tabs to choose from before the window has appeared.
        model?.select(tabOf: pid)
        Self.showMainWindow()
    }

    /// The windows of About and of the settings are panels, and so are the system's own.
    static var mainWindow: NSWindow? { NSApp.windows.first(where: isMain) }

    private static func isMain(_ window: NSWindow) -> Bool { !(window is NSPanel) && window.styleMask.contains(.titled) }

    /// Also out of the Dock.
    static func showMainWindow() {
        let window = mainWindow
        if let window, window.isMiniaturized { window.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// The panels go with it: the app ends with its last window.
    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, Self.isMain(window) else { return }
        SettingsWindow.close()
        AboutWindow.close()
    }

    func applicationDidBecomeActive(_ notification: Notification) { model?.readPast() }

    func applicationWillTerminate(_ notification: Notification) { model?.stopAll() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ConsoleApp: App {
    static let defaultSize = CGSize(width: 1240, height: 800)
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Narsil", id: "main") {
            MainView()
                .environment(model)
                // The sheet of icons is pictured dark; the rest follows the system.
                .preferredColorScheme(model.demo?.scene == .statuses ? .dark : nil)
                .frame(minWidth: 820, minHeight: 500)
                .onAppear { delegate.model = model }
                .onChange(of: model.appearance, initial: true) { NSApp.appearance = model.appearance.system }
        }
        .defaultSize(Self.defaultSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(AboutInfo().name)") { AboutWindow.show() }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { SettingsWindow.show(model) }.keyboardShortcut(",")
            }
            // What is done to the tabs is shown, also when another window was in front.
            CommandGroup(replacing: .newItem) {
                Button("New Claude Code") { inMainWindow { model.add(.claude) } }.keyboardShortcut("n")
                Button("New Terminal") { inMainWindow { model.add(.shell) } }.keyboardShortcut("t")
                Button("Add Folder…") { inMainWindow { model.chooseFolder() } }.keyboardShortcut("o")
                Divider()
                Button("Close Tab") {
                    if AboutWindow.isKey {
                        AboutWindow.close()
                    } else if SettingsWindow.isKey {
                        SettingsWindow.close()
                    } else if model.preview != nil {
                        model.closePreview()
                    } else if let id = model.workspace.selectedSession {
                        model.close(id)
                    } else {
                        NSApp.keyWindow?.close()
                    }
                }
                .keyboardShortcut("w")
            }
            // Its "Close" would take ⌘W from the tabs.
            CommandGroup(replacing: .saveItem) {}
            CommandGroup(before: .toolbar) {
                @Bindable var model = model
                Picker("Appearance", selection: $model.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Divider()
            }
            CommandMenu("Tabs") { TabsMenu(model: model) }
        }
    }
}

@MainActor
private func inMainWindow(_ action: () -> Void) {
    AppDelegate.showMainWindow()
    action()
}

/// The open tabs under their names, the current one ticked; ⌘1–9 reach the first nine.
struct TabsMenu: View {
    let model: AppModel

    var body: some View {
        let sessions = model.workspace.orderedSessions
        Button(model.dictation.state.isOn ? "Stop Dictation" : "Dictate into Tab") { inMainWindow { model.toggleDictation() } }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(model.dictation.state.phase == .off && model.dictationTarget == nil)
        Divider()
        if sessions.isEmpty {
            Button("No Open Tabs") {}.disabled(true)
        }
        ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
            Toggle(title(of: session), isOn: Binding(get: { model.workspace.selectedSession == session.id },
                                                     set: { _ in inMainWindow { model.select(session: session.id) } }))
                .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil)
        }
    }

    /// With the folder, unless the title already names it.
    private func title(of session: Session) -> String {
        let title = model.title(of: session)
        let folder = model.workspace.projects.first { $0.id == session.projectID }?.name
        guard let folder, !title.hasSuffix(folder) else { return title }
        return "\(title) — \(folder)"
    }
}

/// The window's content; the demo mode may show the sheet of icons instead, and sets the size for screenshots.
struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.demo?.scene == .statuses {
            StatusSheet()
        } else {
            RootView().task {
                guard model.demo != nil else { return }
                AppDelegate.mainWindow?.setContentSize(NSSize(width: 1440, height: 940))
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let look = model.appearance.look(in: colorScheme)
        VStack(spacing: 0) {
            // One line across the whole window, level with the window buttons.
            TopBar()
            HStack(spacing: 0) {
                if model.showSidebar {
                    Sidebar()
                        .frame(width: 250)
                        // A plain fill: tinted system glass changes its colour when the window loses focus.
                        .background(Theme.sidebarTint(look), in: .rect(cornerRadius: 22))
                        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.08)) }
                        .padding(EdgeInsets(top: 0, leading: 10, bottom: 10, trailing: 0))
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                Content()
                    .padding(EdgeInsets(top: 0, leading: 10, bottom: 10, trailing: 10))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(Backdrop(look: look).ignoresSafeArea())
        .alert("Something went wrong", isPresented: Binding(get: { model.failure != nil },
                                                          set: { if !$0 { model.failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.failure ?? "")
        }
    }
}

/// The sidebar button, the tabs of all folders and the buttons of the current one.
struct TopBar: View {
    @Environment(AppModel.self) private var model
    /// Twice the height of the window buttons' centre, which the toolbar of `TitleBarArea` puts there.
    static let height: CGFloat = 52

    var body: some View {
        HStack(spacing: 8) {
            Button("Sidebar", systemImage: "sidebar.leading") {
                withAnimation { model.showSidebar.toggle() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .keyboardShortcut("s", modifiers: [.command, .control])
            .frame(width: 28, height: 24)
            .contentShape(.rect)
            .hoverHighlight(cornerRadius: 7)
            .hint("Show or hide the sidebar (⌃⌘S)", alignment: .topLeading)
            if let project = model.workspace.currentProject {
                TabBar(project: project)
            } else {
                Spacer()
            }
        }
        // Past the window buttons.
        .padding(EdgeInsets(top: 0, leading: 90, bottom: 0, trailing: 10))
        .frame(height: Self.height)
        // Not behind the whole window: the scroll view of the sidebar reaches under this bar and would take the clicks.
        .background { TitleBarArea() }
        // The captions hang over what is below.
        .zIndex(1)
    }
}

struct Content: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let project = model.workspace.currentProject {
            VStack(spacing: 0) {
                if let preview = model.preview {
                    PastSessionView(preview: preview).id(preview.session.id)
                } else if let session = model.workspace.currentSession {
                    SessionView(session: session).id(session.id)
                } else {
                    ContentUnavailableView(project.name, systemImage: "terminal",
                                           description: Text("⌘T opens a terminal"))
                        .frame(maxHeight: .infinity)
                }
            }
        } else {
            ContentUnavailableView {
                Label("Add a project folder", systemImage: "folder.badge.plus")
            } actions: {
                Button("Add Folder…") { model.chooseFolder() }.buttonStyle(.glassProminent)
            }
        }
    }
}

struct SessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let session: Session
    /// Bumped to ask for a new process after the old one has ended.
    @State private var generation = 0

    var body: some View {
        if let terminal = model.terminal(for: session) {
            TerminalPane(terminal: terminal, look: model.appearance.look(in: colorScheme))
                .id(generation)
                .padding(10)
                .background(Color(nsColor: Theme.terminal(model.appearance.look(in: colorScheme)).background),
                            in: .rect(cornerRadius: Theme.cardRadius))
                .overlay(alignment: .bottom) {
                    if model.exited.contains(session.id) {
                        HStack(spacing: 12) {
                            Text("Process ended")
                            Button("Run Again") {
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

/// A past conversation, only to read, with the way back into it.
struct PastSessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let preview: Preview

    var body: some View {
        let look = model.appearance.look(in: colorScheme)
        VStack(spacing: 0) {
            TerminalPane(terminal: preview.terminal, look: look)
                .padding(10)
            Divider()
            HStack(spacing: 10) {
                AgentMark(agent: preview.session.agent)
                Text(preview.session.title).lineLimit(1).truncationMode(.tail)
                Text(preview.session.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened)
                    .locale(Locale(identifier: "en_US"))))
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
                Spacer()
                Button("Close") { model.closePreview() }
                    .buttonStyle(PanelButtonStyle())
                    .hoverHighlight()
                Button("Restore", systemImage: "arrow.uturn.backward") { model.restorePreview() }
                    .buttonStyle(PanelButtonStyle(fill: Color.accentColor.opacity(0.35)))
                    .hoverHighlight()
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(10)
        }
        .background(Color(nsColor: Theme.terminal(look).background), in: .rect(cornerRadius: Theme.cardRadius))
    }
}

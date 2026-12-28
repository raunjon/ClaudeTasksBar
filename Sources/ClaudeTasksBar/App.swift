import SwiftUI
import AppKit
import ServiceManagement
import Shared

/// Clicking the widget launches this app with a claudetasks:// URL; send the user on to Claude:
/// claudetasks://session/<local_id> opens that chat, claudetasks://needs-input the waiting list.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = SessionStore()
    lazy var floating = FloatingPanelController(store: store)

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = floating   // reopens the panel if it was showing when the app quit
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if url.host == "session", let id = url.pathComponents.dropFirst().first,
           let target = Session.claudeURL(hostSessionId: id) {
            NSWorkspace.shared.open(target)
        } else if url.host == "needs-input" {
            NSWorkspace.shared.open(Session.needsInputURL)
        } else {
            openClaude()
        }
    }
}

@main
struct ClaudeTasksBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var store: SessionStore { appDelegate.store }

    init() {
        // Turn on launch-at-login the first time the app runs; the menu toggle controls it after that.
        if !UserDefaults.standard.bool(forKey: "didSetUpLoginItem") {
            LoginItem.isEnabled = true
            UserDefaults.standard.set(true, forKey: "didSetUpLoginItem")
        }
    }

    var body: some Scene {
        MenuBarExtra {
            SessionMenu(store: store, floating: appDelegate.floating)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Icon plus counts: "● 2  ! 1" — busy sessions, then sessions waiting on you.
struct MenuBarLabel: View {
    @ObservedObject var store: SessionStore

    var body: some View {
        let busy = store.busy.count, waiting = store.waiting.count
        HStack(spacing: 3) {
            Image(systemName: waiting > 0 ? "sparkles" : (busy > 0 ? "sparkle" : "moon.zzz"))
            if busy > 0 { Text("\(busy)") }
            if waiting > 0 { Text("· \(waiting)!") }
        }
    }
}

struct SessionMenu: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var floating: FloatingPanelController
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if store.sessions.isEmpty {
                        Text("No Claude Code sessions running")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    }
                    section("Needs you", store.waiting, color: .orange)
                    section("Working", store.busy, color: .green)
                    section("Idle", store.idle, color: .secondary)
                }
                .padding(12)
            }
            .frame(maxHeight: 460)

            Divider()
            HStack {
                Text("\(store.sessions.count) sessions").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(floating.isVisible ? "Unpin" : "Pin to desktop") { floating.toggle() }
                    .help("Keep the session list floating above your windows")
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .onChange(of: launchAtLogin) { _, on in
                        LoginItem.isEnabled = on
                        launchAtLogin = LoginItem.isEnabled
                    }
                Button("Open Claude") { openClaude() }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 340)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Session], color: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased() + "  \(items.count)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)
                ForEach(items) { SessionRow(session: $0, color: color) }
            }
        }
    }
}

struct SessionRow: View {
    let session: Session
    let color: Color
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(color).frame(width: 7, height: 7).padding(.top, 5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(session.folder)
                        if let since = session.statusSince {
                            Text("·")
                            Text(since, style: .relative)
                        }
                        if session.entrypoint == "cli" { Text("· terminal") }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.primary.opacity(0.08) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(session.cwd)
        .contextMenu { SessionActions(session: session) }
    }

    private func open() { openSession(session) }
}

/// Right-click actions shared by the menu and the floating panel.
struct SessionActions: View {
    let session: Session
    var body: some View {
        Button("Reveal folder in Finder") {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: session.cwd)
        }
        Button("Copy folder path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(session.cwd, forType: .string)
        }
    }
}

func openSession(_ session: Session) {
    if let url = session.claudeURL {
        NSWorkspace.shared.open(url)
    } else if session.entrypoint == "claude-desktop" {
        openClaude()
    } else {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    }
}

enum LoginItem {
    static var isEnabled: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("ClaudeTasksBar: login item change failed: \(error)")
            }
        }
    }
}

func openClaude() {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}
